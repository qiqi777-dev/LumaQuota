use crate::models::{ProviderConfig, ProviderKind, ProviderQuotaSnapshot, QuotaWindowData};
use chrono::{DateTime, Duration as ChronoDuration, Utc};
use reqwest::Client;
use serde_json::Value;
use std::fs::{self, File};
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};
use tokio::process::Command;

#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x08000000;

fn now_ms() -> i64 {
    Utc::now().timestamp_millis()
}

fn clamp_pct(v: f64) -> f64 {
    if !v.is_finite() {
        0.0
    } else {
        v.clamp(0.0, 100.0)
    }
}

fn clean_token(raw: &str) -> String {
    let trimmed = raw.trim().trim_matches('"').trim_matches('\'').trim();
    if trimmed.len() >= 7 && trimmed[..7].eq_ignore_ascii_case("bearer ") {
        trimmed[7..].trim().to_string()
    } else {
        trimmed.to_string()
    }
}

fn json_number(val: Option<&Value>) -> Option<f64> {
    let v = val?;
    if v.is_boolean() {
        return None;
    }
    if let Some(n) = v.as_f64() {
        return Some(n);
    }
    if let Some(s) = v.as_str() {
        return s.trim().trim_end_matches('%').parse::<f64>().ok();
    }
    None
}

fn decode_base64url(input: &str) -> Option<Vec<u8>> {
    let mut vals = Vec::with_capacity(input.len());
    for b in input.bytes() {
        let v = match b {
            b'A'..=b'Z' => b - b'A',
            b'a'..=b'z' => b - b'a' + 26,
            b'0'..=b'9' => b - b'0' + 52,
            b'-' | b'+' => 62,
            b'_' | b'/' => 63,
            b'=' => continue,
            _ => return None,
        };
        vals.push(v);
    }
    let mut out = Vec::with_capacity((vals.len() * 3) / 4);
    let mut i = 0;
    while i + 1 < vals.len() {
        let b0 = vals[i];
        let b1 = vals[i + 1];
        out.push((b0 << 2) | (b1 >> 4));
        if i + 2 < vals.len() {
            let b2 = vals[i + 2];
            out.push((b1 << 4) | (b2 >> 2));
            if i + 3 < vals.len() {
                let b3 = vals[i + 3];
                out.push((b2 << 6) | b3);
            }
        }
        i += 4;
    }
    Some(out)
}

fn decode_jwt_payload(jwt: &str) -> Option<Value> {
    let part = jwt.split('.').nth(1)?;
    let bytes = decode_base64url(part)?;
    serde_json::from_slice(&bytes).ok()
}

fn make_snapshot(
    cfg: &ProviderConfig,
    status: &str,
    status_message: Option<String>,
    five_hour: Option<QuotaWindowData>,
    weekly: Option<QuotaWindowData>,
    extra_note: Option<String>,
    plan_name: Option<String>,
    account_label: Option<String>,
    is_rate_limited: bool,
) -> ProviderQuotaSnapshot {
    let alias = cfg.account_alias.trim();
    let fallback_email = {
        let acc = cfg.account_id.trim();
        if acc.contains('@') {
            Some(acc.to_string())
        } else {
            None
        }
    };
    ProviderQuotaSnapshot {
        id: cfg.id.clone(),
        kind: cfg.kind.clone(),
        name: cfg.name.clone(),
        short_code: cfg.short_code.clone(),
        glyph: cfg.glyph.clone(),
        theme_color: cfg.theme_color.clone(),
        status: status.to_string(),
        status_message,
        five_hour,
        weekly,
        extra_note,
        plan_name,
        account_label: account_label.or(fallback_email),
        account_alias: if alias.is_empty() {
            None
        } else {
            Some(alias.to_string())
        },
        fetched_at_ms: now_ms(),
        is_rate_limited,
        is_stale: false,
    }
}

pub async fn fetch_provider(client: &Client, cfg: &ProviderConfig) -> ProviderQuotaSnapshot {
    match cfg.kind {
        ProviderKind::Antigravity => fetch_antigravity(cfg).await,
        ProviderKind::Claude => fetch_claude(client, cfg).await,
        ProviderKind::Codex => fetch_codex(client, cfg).await,
        ProviderKind::OpencodeGo => fetch_opencode_go(client, cfg).await,
        ProviderKind::Custom => fetch_custom_command(cfg).await,
    }
}

async fn run_command_with_timeout(
    program: &str,
    args: &[&str],
    timeout_secs: u64,
) -> Result<(i32, String, String), String> {
    let mut cmd = Command::new(program);
    cmd.args(args)
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped())
        .stdin(std::process::Stdio::null())
        .kill_on_drop(true);

    #[cfg(windows)]
    {
        cmd.creation_flags(CREATE_NO_WINDOW);
    }

    let child = cmd
        .spawn()
        .map_err(|e| format!("启动进程失败: {}", e))?;

    match tokio::time::timeout(Duration::from_secs(timeout_secs), child.wait_with_output()).await {
        Ok(Ok(out)) => {
            let code = out.status.code().unwrap_or(-1);
            let stdout = String::from_utf8_lossy(&out.stdout).to_string();
            let stderr = String::from_utf8_lossy(&out.stderr).to_string();
            Ok((code, stdout, stderr))
        }
        Ok(Err(e)) => Err(format!("读取输出失败: {}", e)),
        Err(_) => Err(format!("命令执行超时（{}s）", timeout_secs)),
    }
}

fn find_agy_binary() -> Option<String> {
    if let Some(home) = dirs::home_dir() {
        for rel in [
            "AppData/Local/agy/bin/agy.exe",
            "AppData/Local/agy/bin/agy.cmd",
            ".local/bin/agy.exe",
            ".local/bin/agy.cmd",
            ".local/bin/agy",
            "AppData/Local/Programs/Antigravity/agy.exe",
            "AppData/Local/Programs/Antigravity/agy.cmd",
        ] {
            let p = home.join(rel);
            if p.is_file() {
                return Some(p.to_string_lossy().to_string());
            }
        }
    }
    if let Ok(path_var) = std::env::var("PATH") {
        for dir in std::env::split_paths(&path_var) {
            for name in ["agy.exe", "agy.cmd", "agy.bat", "agy"] {
                let cand = dir.join(name);
                if cand.is_file() {
                    return Some(cand.to_string_lossy().to_string());
                }
            }
        }
    }
    Some("agy".to_string())
}

// MARK: - 1. Antigravity (agy usage --json)

async fn fetch_antigravity(cfg: &ProviderConfig) -> ProviderQuotaSnapshot {
    let bin = match find_agy_binary() {
        Some(b) => b,
        None => {
            return make_snapshot(
                cfg,
                "notConfigured",
                Some("未检测到 agy CLI".into()),
                None,
                None,
                None,
                None,
                None,
                false,
            )
        }
    };

    let lower_bin = bin.to_ascii_lowercase();
    let exec_res = if cfg!(windows) && (lower_bin.ends_with(".cmd") || lower_bin.ends_with(".bat")) {
        run_command_with_timeout("cmd.exe", &["/C", &bin, "usage", "--json"], 15).await
    } else {
        run_command_with_timeout(&bin, &["usage", "--json"], 15).await
    };

    let (code, stdout, stderr) = match exec_res {
        Ok(res) => res,
        Err(err) => {
            let lower = err.to_lowercase();
            let status = if lower.contains("not found")
                || lower.contains("os error 2")
                || lower.contains("cannot find")
            {
                "notConfigured"
            } else {
                "error"
            };
            return make_snapshot(cfg, status, Some(err), None, None, None, None, None, false);
        }
    };

    if code == 0 {
        if let Some(snap) = parse_agy_json(&stdout, cfg) {
            return snap;
        }
    }

    let combined = format!("{}\n{}", stdout.trim(), stderr.trim());
    let lower = combined.to_lowercase();
    if lower.contains("please sign in")
        || lower.contains("not signed in")
        || lower.contains("agy login")
        || lower.contains("unauthenticated")
    {
        return make_snapshot(
            cfg,
            "notConfigured",
            Some("尚未登录 agy，请在终端运行 agy login".into()),
            None,
            None,
            None,
            None,
            None,
            false,
        );
    }

    let msg = if combined.trim().is_empty() {
        format!("agy usage 返回异常 ({})", code)
    } else {
        combined.trim().chars().take(120).collect()
    };
    make_snapshot(cfg, "error", Some(msg), None, None, None, None, None, false)
}

fn extract_nested_str(objs: &[Option<&Value>], keys: &[&str]) -> Option<String> {
    for opt in objs {
        let Some(obj) = opt else { continue };
        for k in keys {
            if let Some(v) = obj.get(*k) {
                if let Some(s) = v.as_str() {
                    let t = s.trim();
                    if !t.is_empty() {
                        return Some(t.to_string());
                    }
                } else if let Some(sub) = v.as_object() {
                    for sub_k in ["email", "name", "display_name"] {
                        if let Some(s) = sub.get(sub_k).and_then(|x| x.as_str()) {
                            let t = s.trim();
                            if !t.is_empty() {
                                return Some(t.to_string());
                            }
                        }
                    }
                }
            }
        }
    }
    None
}

fn parse_agy_json(raw: &str, cfg: &ProviderConfig) -> Option<ProviderQuotaSnapshot> {
    let root: Value = serde_json::from_str(raw.trim()).ok()?;
    if let Some(st) = root.get("status").and_then(|v| v.as_str()) {
        if !st.eq_ignore_ascii_case("SUCCESS") {
            return None;
        }
    }
    let command = root.get("command");
    let data = command.and_then(|c| c.get("data")).unwrap_or(&root);

    let groups = data.get("groups")?.as_array()?;
    if groups.is_empty() {
        return None;
    }

    let primary_group = groups
        .iter()
        .find(|g| {
            let n = g
                .get("name")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_lowercase();
            n.contains("gemini") && !n.contains("claude") && !n.contains("gpt")
        })
        .unwrap_or(&groups[0]);

    let buckets = primary_group
        .get("buckets")
        .or_else(|| primary_group.get("limits"))
        .and_then(|v| v.as_array())?;

    let mut five_hour: Option<QuotaWindowData> = None;
    let mut weekly: Option<QuotaWindowData> = None;

    for b in buckets {
        let Some(pct) = extract_agy_pct(b) else {
            continue;
        };
        let descriptor = [
            b.get("window").and_then(|v| v.as_str()),
            b.get("name").and_then(|v| v.as_str()),
            b.get("id").and_then(|v| v.as_str()),
        ]
        .into_iter()
        .flatten()
        .collect::<Vec<_>>()
        .join(" ")
        .to_lowercase();

        let reset_iso = b
            .get("reset_time")
            .or_else(|| b.get("resets_at"))
            .or_else(|| b.get("reset_at"))
            .and_then(|v| v.as_str())
            .filter(|s| !s.is_empty())
            .map(|s| s.to_string());

        if descriptor.contains("5h")
            || descriptor.contains("five")
            || descriptor.contains("5-hour")
            || descriptor.contains("session")
        {
            five_hour = Some(QuotaWindowData {
                label: "5h".into(),
                remaining_percent: pct,
                reset_iso,
            });
        } else if descriptor.contains("week") || descriptor.contains("7d") || descriptor.contains("seven") {
            weekly = Some(QuotaWindowData {
                label: "周".into(),
                remaining_percent: pct,
                reset_iso,
            });
        } else if five_hour.is_none() {
            five_hour = Some(QuotaWindowData {
                label: "5h".into(),
                remaining_percent: pct,
                reset_iso,
            });
        } else if weekly.is_none() {
            weekly = Some(QuotaWindowData {
                label: "周".into(),
                remaining_percent: pct,
                reset_iso,
            });
        }
    }

    if five_hour.is_none() && weekly.is_none() {
        return None;
    }

    let plan_name = extract_nested_str(
        &[Some(data), command, Some(&root)],
        &["plan", "plan_name", "planName", "tier", "tier_name"],
    );
    let account_email = extract_nested_str(
        &[Some(data), command, Some(&root)],
        &["email", "user_email", "account_email", "account", "user"],
    );
    let credits_note = extract_agy_credits(&[Some(data), command, Some(&root)]);

    Some(make_snapshot(
        cfg,
        "ready",
        None,
        five_hour,
        weekly,
        credits_note,
        plan_name,
        account_email,
        false,
    ))
}

fn extract_agy_credits(objs: &[Option<&Value>]) -> Option<String> {
    for opt in objs {
        let Some(obj) = opt else { continue };
        for k in ["ai_credits", "aiCredits", "credits"] {
            if let Some(v) = obj.get(k) {
                if let Some(sub) = v.as_object() {
                    if let Some(bal) = json_number(
                        sub.get("remaining")
                            .or_else(|| sub.get("balance"))
                            .or_else(|| sub.get("available")),
                    ) {
                        return Some(format!("AI Credits: {}", bal as i64));
                    }
                } else if let Some(num) = json_number(Some(v)) {
                    return Some(format!("AI Credits: {}", num as i64));
                }
            }
        }
    }
    None
}

fn extract_agy_pct(b: &Value) -> Option<f64> {
    for k in ["remaining_fraction", "remainingFraction", "fraction_remaining"] {
        if let Some(f) = json_number(b.get(k)) {
            let pct = if f <= 1.5 { f * 100.0 } else { f };
            return Some(clamp_pct(pct));
        }
    }
    for k in [
        "remaining_percent",
        "remainingPercent",
        "remaining_percentage",
        "remaining_pct",
        "percent_remaining",
    ] {
        if let Some(p) = json_number(b.get(k)) {
            return Some(clamp_pct(p));
        }
    }
    for k in ["used_fraction", "usedFraction"] {
        if let Some(f) = json_number(b.get(k)) {
            let used = if f <= 1.5 { f * 100.0 } else { f };
            return Some(clamp_pct(100.0 - used));
        }
    }
    for k in ["used_percent", "usedPercent", "utilization"] {
        if let Some(u) = json_number(b.get(k)) {
            return Some(clamp_pct(100.0 - u));
        }
    }
    None
}

// MARK: - 2. Claude (api.anthropic.com/api/oauth/usage)

struct ClaudeCreds {
    token: String,
    email: Option<String>,
    plan: Option<String>,
}

async fn fetch_claude(client: &Client, cfg: &ProviderConfig) -> ProviderQuotaSnapshot {
    let creds = match resolve_claude_creds(cfg) {
        Some(c) => c,
        None => {
            let msg = if cfg.uses_isolated_config_dir() {
                "该独立目录尚未登录 Claude，请点击“终端登录此账号”或填入 Token"
            } else {
                "未检测到 Claude Code 登录凭证，请登录 claude 或填入 Token"
            };
            return make_snapshot(
                cfg,
                "notConfigured",
                Some(msg.into()),
                None,
                None,
                None,
                None,
                None,
                false,
            );
        }
    };

    let resp = match client
        .get("https://api.anthropic.com/api/oauth/usage")
        .header("Authorization", format!("Bearer {}", creds.token))
        .header("anthropic-beta", "oauth-2025-04-20")
        .header("User-Agent", "claude-code/2.1.0")
        .header("Accept", "application/json")
        .send()
        .await
    {
        Ok(r) => r,
        Err(e) => {
            return make_snapshot(cfg, "error", Some(e.to_string()), None, None, None, None, creds.email, false)
        }
    };

    let code = resp.status().as_u16();
    if code == 401 || code == 403 {
        return make_snapshot(
            cfg,
            "notConfigured",
            Some("Claude Token 已过期，请重新登录此账号".into()),
            None,
            None,
            None,
            None,
            creds.email,
            false,
        );
    }
    if code == 429 {
        return make_snapshot(
            cfg,
            "error",
            Some("触发 Claude 频率限制（429），已自动退避".into()),
            None,
            None,
            None,
            None,
            creds.email,
            true,
        );
    }
    if !(200..300).contains(&code) {
        return make_snapshot(
            cfg,
            "error",
            Some(format!("Claude 接口返回 HTTP {}", code)),
            None,
            None,
            None,
            None,
            creds.email,
            false,
        );
    }

    let json: Value = match resp.json().await {
        Ok(v) => v,
        Err(e) => {
            return make_snapshot(cfg, "error", Some(e.to_string()), None, None, None, None, creds.email, false)
        }
    };

    let five_hour = parse_claude_window(json.get("five_hour"), "5h");
    let weekly = parse_claude_window(json.get("seven_day"), "周");
    let mut extras = Vec::new();
    if let Some(s) = parse_claude_window(json.get("seven_day_sonnet"), "Sonnet") {
        extras.push(format!("Sonnet 剩余 {}%", s.remaining_percent.round() as i64));
    }
    if let Some(o) = parse_claude_window(json.get("seven_day_opus"), "Opus") {
        extras.push(format!("Opus 剩余 {}%", o.remaining_percent.round() as i64));
    }

    if five_hour.is_none() && weekly.is_none() {
        return make_snapshot(
            cfg,
            "error",
            Some("未解析到 Claude 额度字段".into()),
            None,
            None,
            None,
            None,
            creds.email,
            false,
        );
    }

    make_snapshot(
        cfg,
        "ready",
        None,
        five_hour,
        weekly,
        if extras.is_empty() {
            None
        } else {
            Some(extras.join(" · "))
        },
        creds.plan.or_else(|| Some("Claude".into())),
        creds.email,
        false,
    )
}

fn parse_claude_window(obj: Option<&Value>, label: &str) -> Option<QuotaWindowData> {
    let u = json_number(obj?.get("utilization"))?;
    let reset_iso = obj?
        .get("resets_at")
        .and_then(|v| v.as_str())
        .map(|s| s.to_string());
    Some(QuotaWindowData {
        label: label.into(),
        remaining_percent: clamp_pct(100.0 - u),
        reset_iso,
    })
}

fn parse_claude_creds_json(raw: &str) -> Option<ClaudeCreds> {
    let v: Value = serde_json::from_str(raw).ok()?;
    let oauth = v.get("claudeAiOauth");
    let token = oauth
        .and_then(|o| o.get("accessToken"))
        .or_else(|| v.get("accessToken"))
        .or_else(|| v.get("access_token"))
        .and_then(|t| t.as_str())
        .filter(|s| !s.is_empty())?
        .to_string();
    let email = oauth
        .and_then(|o| o.get("email"))
        .or_else(|| v.get("email"))
        .and_then(|s| s.as_str())
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string());
    let plan = oauth
        .and_then(|o| o.get("subscriptionType"))
        .or_else(|| v.get("subscriptionType"))
        .and_then(|s| s.as_str())
        .filter(|s| !s.is_empty())
        .map(|s| {
            let clean = s.replace('_', " ");
            if clean.to_lowercase().starts_with("claude") {
                clean
            } else {
                format!("Claude {}", clean)
            }
        });
    Some(ClaudeCreds { token, email, plan })
}

fn resolve_claude_creds(cfg: &ProviderConfig) -> Option<ClaudeCreds> {
    let raw_manual = cfg.manual_token.trim();
    if !raw_manual.is_empty() {
        if raw_manual.starts_with('{') {
            if let Some(parsed) = parse_claude_creds_json(raw_manual) {
                return Some(parsed);
            }
        }
        let cleaned = clean_token(raw_manual);
        if !cleaned.is_empty() {
            return Some(ClaudeCreds {
                token: cleaned,
                email: None,
                plan: None,
            });
        }
    }

    let config_dir = if cfg.uses_isolated_config_dir() {
        PathBuf::from(cfg.normalized_config_dir())
    } else {
        dirs::home_dir()?.join(".claude")
    };
    for name in [".credentials.json", "credentials.json"] {
        let path = config_dir.join(name);
        if let Ok(raw) = fs::read_to_string(path) {
            if let Some(parsed) = parse_claude_creds_json(&raw) {
                return Some(parsed);
            }
        }
    }
    None
}

// MARK: - 3. GPT / Codex (chatgpt.com/backend-api/wham/usage + isolated local JSONL fallback)

struct CodexAuth {
    token: String,
    account_id: Option<String>,
    email: Option<String>,
}

fn resolved_codex_home(cfg: &ProviderConfig) -> Option<PathBuf> {
    if cfg.uses_isolated_config_dir() {
        Some(PathBuf::from(cfg.normalized_config_dir()))
    } else {
        dirs::home_dir().map(|h| h.join(".codex"))
    }
}

async fn fetch_codex(client: &Client, cfg: &ProviderConfig) -> ProviderQuotaSnapshot {
    let has_manual = !cfg.manual_token.trim().is_empty();
    let can_fallback_local = !has_manual || cfg.uses_isolated_config_dir();

    if let Some(auth) = resolve_codex_auth(cfg) {
        let mut req = client
            .get("https://chatgpt.com/backend-api/wham/usage")
            .header("Authorization", format!("Bearer {}", auth.token))
            .header("Accept", "application/json")
            .header("User-Agent", "codex-cli");
        if let Some(ref acc) = auth.account_id {
            if !acc.is_empty() {
                req = req.header("ChatGPT-Account-Id", acc);
            }
        }

        match req.send().await {
            Ok(resp) => {
                let code = resp.status().as_u16();
                if code == 401 || code == 403 {
                    return make_snapshot(
                        cfg,
                        "notConfigured",
                        Some("Codex Token 已过期，请重新登录此账号".into()),
                        None,
                        None,
                        None,
                        None,
                        auth.email,
                        false,
                    );
                }
                if code == 429 {
                    return make_snapshot(
                        cfg,
                        "error",
                        Some("触发 OpenAI 频率限制（429），已自动退避".into()),
                        None,
                        None,
                        None,
                        None,
                        auth.email,
                        true,
                    );
                }
                if (200..300).contains(&code) {
                    if let Ok(json) = resp.json::<Value>().await {
                        let rl = json.get("rate_limit").unwrap_or(&json);
                        let primary = parse_codex_window(rl.get("primary_window"), "5h", Utc::now());
                        let secondary =
                            parse_codex_window(rl.get("secondary_window"), "周", Utc::now());
                        if primary.is_some() || secondary.is_some() {
                            let plan = json
                                .get("plan_type")
                                .and_then(|v| v.as_str())
                                .map(|s| format!("ChatGPT {}", s));
                            let email = auth.email.or_else(|| {
                                json.get("email")
                                    .and_then(|v| v.as_str())
                                    .map(|s| s.to_string())
                            });
                            let extra_note = json
                                .get("credits")
                                .and_then(|c| json_number(c.get("balance")))
                                .map(|bal| format!("Credits: ${:.2}", bal));
                            return make_snapshot(
                                cfg,
                                "ready",
                                None,
                                primary,
                                secondary,
                                extra_note,
                                plan.or_else(|| Some("Codex".into())),
                                email,
                                false,
                            );
                        }
                    }
                }
                return make_snapshot(
                    cfg,
                    "error",
                    Some(format!("Codex 接口返回 HTTP {}", code)),
                    None,
                    None,
                    None,
                    None,
                    auth.email,
                    false,
                );
            }
            Err(e) => {
                if can_fallback_local {
                    if let Some(local) = parse_codex_local_sessions(cfg) {
                        return local;
                    }
                }
                return make_snapshot(cfg, "error", Some(e.to_string()), None, None, None, None, auth.email, false);
            }
        }
    }

    if can_fallback_local {
        if let Some(local) = parse_codex_local_sessions(cfg) {
            return local;
        }
    }

    let hint = if cfg.uses_isolated_config_dir() {
        "该独立目录尚未登录 Codex，请点击“终端登录此账号”或填入 Token"
    } else {
        "未检测到 Codex 登录凭证（~/.codex/auth.json），可运行 codex login 或填入 Token"
    };
    make_snapshot(
        cfg,
        "notConfigured",
        Some(hint.into()),
        None,
        None,
        None,
        None,
        None,
        false,
    )
}

fn parse_codex_auth_json(raw: &str, fallback_account_id: Option<String>) -> Option<CodexAuth> {
    let v: Value = serde_json::from_str(raw).ok()?;
    let tokens = v.get("tokens").unwrap_or(&v);
    let token = tokens
        .get("access_token")
        .and_then(|s| s.as_str())
        .filter(|s| !s.is_empty())?
        .to_string();

    let mut account_id = tokens
        .get("account_id")
        .or_else(|| v.get("account_id"))
        .and_then(|s| s.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());

    let mut email = tokens
        .get("email")
        .or_else(|| v.get("email"))
        .and_then(|s| s.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());

    if let Some(id_tok) = tokens
        .get("id_token")
        .or_else(|| v.get("id_token"))
        .and_then(|s| s.as_str())
    {
        if let Some(payload) = decode_jwt_payload(id_tok) {
            if email.is_none() {
                email = payload
                    .get("email")
                    .and_then(|s| s.as_str())
                    .filter(|s| !s.is_empty())
                    .map(|s| s.to_string());
            }
            if account_id.is_none() {
                account_id = payload
                    .get("https://api.openai.com/auth")
                    .and_then(|a| a.get("chatgpt_account_id"))
                    .and_then(|s| s.as_str())
                    .filter(|s| !s.is_empty())
                    .map(|s| s.to_string());
            }
        }
    }

    Some(CodexAuth {
        token,
        account_id: account_id.or(fallback_account_id),
        email,
    })
}

fn resolve_codex_auth(cfg: &ProviderConfig) -> Option<CodexAuth> {
    let explicit_acc = {
        let a = cfg.account_id.trim();
        if a.is_empty() {
            None
        } else {
            Some(a.to_string())
        }
    };

    let raw_manual = cfg.manual_token.trim();
    if !raw_manual.is_empty() {
        if raw_manual.starts_with('{') {
            if let Some(parsed) = parse_codex_auth_json(raw_manual, explicit_acc.clone()) {
                return Some(parsed);
            }
        }
        let cleaned = clean_token(raw_manual);
        if !cleaned.is_empty() {
            return Some(CodexAuth {
                token: cleaned,
                account_id: explicit_acc,
                email: None,
            });
        }
    }

    let codex_home = resolved_codex_home(cfg)?;
    let raw = fs::read_to_string(codex_home.join("auth.json")).ok()?;
    parse_codex_auth_json(&raw, explicit_acc)
}

fn parse_codex_window(
    obj: Option<&Value>,
    label: &str,
    anchor: DateTime<Utc>,
) -> Option<QuotaWindowData> {
    let dict = obj?;
    let used = json_number(dict.get("used_percent"))?;
    let reset_iso = if let Some(epoch) = json_number(dict.get("reset_at").or_else(|| dict.get("resets_at"))) {
        let secs = if epoch > 1_000_000_000_000.0 {
            (epoch / 1000.0) as i64
        } else {
            epoch as i64
        };
        DateTime::from_timestamp(secs, 0).map(|d| d.to_rfc3339())
    } else if let Some(iso) = dict
        .get("reset_at")
        .or_else(|| dict.get("resets_at"))
        .and_then(|v| v.as_str())
    {
        DateTime::parse_from_rfc3339(iso).ok().map(|d| d.to_rfc3339())
    } else if let Some(after) = json_number(dict.get("reset_after_seconds")) {
        Some((anchor + ChronoDuration::seconds(after as i64)).to_rfc3339())
    } else {
        None
    };

    Some(QuotaWindowData {
        label: label.into(),
        remaining_percent: clamp_pct(100.0 - used),
        reset_iso,
    })
}

fn collect_recent_jsonl(dir: &Path, out: &mut Vec<(PathBuf, SystemTime)>, cutoff: SystemTime) {
    let Ok(entries) = fs::read_dir(dir) else { return };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_dir() {
            collect_recent_jsonl(&path, out, cutoff);
        } else if path.extension().and_then(|s| s.to_str()) == Some("jsonl") {
            if let Ok(meta) = entry.metadata() {
                if let Ok(modified) = meta.modified() {
                    if modified >= cutoff {
                        out.push((path, modified));
                    }
                }
            }
        }
    }
}

fn read_tail_utf8_safe(path: &Path, max_bytes: u64) -> Option<String> {
    let mut f = File::open(path).ok()?;
    let len = f.metadata().ok()?.len();
    let start = len.saturating_sub(max_bytes);
    f.seek(SeekFrom::Start(start)).ok()?;
    let mut buf = Vec::new();
    f.read_to_end(&mut buf).ok()?;
    let slice = if start > 0 {
        if let Some(pos) = buf.iter().position(|&b| b == b'\n') {
            &buf[pos + 1..]
        } else {
            &buf[..]
        }
    } else {
        &buf[..]
    };
    Some(String::from_utf8_lossy(slice).to_string())
}

fn parse_codex_local_sessions(cfg: &ProviderConfig) -> Option<ProviderQuotaSnapshot> {
    let codex_home = resolved_codex_home(cfg)?;
    let sessions_dir = codex_home.join("sessions");
    if !sessions_dir.is_dir() {
        return None;
    }
    let cutoff = SystemTime::now().checked_sub(Duration::from_secs(24 * 3600))?;
    let mut files = Vec::new();
    collect_recent_jsonl(&sessions_dir, &mut files, cutoff);
    files.sort_by(|a, b| b.1.cmp(&a.1));

    let now = Utc::now();
    for (path, mod_time) in files.into_iter().take(5) {
        let Some(tail) = read_tail_utf8_safe(&path, 256 * 1024) else {
            continue;
        };
        let mod_dt: DateTime<Utc> = mod_time.into();
        for line in tail.lines().rev() {
            if !line.contains("rate_limits") {
                continue;
            }
            let Ok(obj) = serde_json::from_str::<Value>(line) else {
                continue;
            };
            let payload = obj.get("payload").unwrap_or(&obj);
            let Some(rl) = payload.get("rate_limits") else {
                continue;
            };
            let event_dt = obj
                .get("timestamp")
                .or_else(|| payload.get("timestamp"))
                .and_then(|v| v.as_str())
                .and_then(|s| DateTime::parse_from_rfc3339(s).ok())
                .map(|d| d.with_timezone(&Utc))
                .unwrap_or(mod_dt);

            let mut primary = parse_codex_window(rl.get("primary"), "5h", event_dt);
            let mut secondary = parse_codex_window(rl.get("secondary"), "周", event_dt);

            if let Some(ref p) = primary {
                if let Some(ref iso) = p.reset_iso {
                    if let Ok(d) = DateTime::parse_from_rfc3339(iso) {
                        if d.with_timezone(&Utc) <= now {
                            primary = None;
                        }
                    }
                }
            }
            if let Some(ref s) = secondary {
                if let Some(ref iso) = s.reset_iso {
                    if let Ok(d) = DateTime::parse_from_rfc3339(iso) {
                        if d.with_timezone(&Utc) <= now {
                            secondary = None;
                        }
                    }
                }
            }

            if primary.is_some() || secondary.is_some() {
                return Some(make_snapshot(
                    cfg,
                    "ready",
                    None,
                    primary,
                    secondary,
                    Some("来自本地 Codex 会话遥测".into()),
                    Some("Codex Local".into()),
                    None,
                    false,
                ));
            }
        }
    }
    None
}

// MARK: - 4. OpenCode Go (opencode.ai/zen/go/v1/usage)

async fn fetch_opencode_go(client: &Client, cfg: &ProviderConfig) -> ProviderQuotaSnapshot {
    let api_key = match resolve_opencode_key(cfg) {
        Some(k) => k,
        None => {
            let msg = if cfg.uses_isolated_config_dir() {
                "该独立目录未检测到 OpenCode Go 凭证，可填入 API Key 或执行登录"
            } else {
                "未配置 OpenCode Go API Key（oc_sk_...）"
            };
            return make_snapshot(
                cfg,
                "notConfigured",
                Some(msg.into()),
                None,
                None,
                None,
                None,
                None,
                false,
            );
        }
    };

    let resp = match client
        .get("https://opencode.ai/zen/go/v1/usage")
        .header("Authorization", format!("Bearer {}", api_key))
        .header("Accept", "application/json")
        .send()
        .await
    {
        Ok(r) => r,
        Err(e) => {
            return make_snapshot(cfg, "error", Some(e.to_string()), None, None, None, None, None, false)
        }
    };

    let code = resp.status().as_u16();
    if code == 401 || code == 403 {
        return make_snapshot(
            cfg,
            "notConfigured",
            Some("OpenCode Go API Key 无效或已失效".into()),
            None,
            None,
            None,
            None,
            None,
            false,
        );
    }
    if code == 429 {
        return make_snapshot(
            cfg,
            "error",
            Some("触发 OpenCode 频率限制（429），已自动退避".into()),
            None,
            None,
            None,
            None,
            None,
            true,
        );
    }
    if !(200..300).contains(&code) {
        return make_snapshot(
            cfg,
            "error",
            Some(format!("OpenCode Go 接口返回 HTTP {}", code)),
            None,
            None,
            None,
            None,
            None,
            false,
        );
    }

    let json: Value = match resp.json().await {
        Ok(v) => v,
        Err(e) => {
            return make_snapshot(cfg, "error", Some(e.to_string()), None, None, None, None, None, false)
        }
    };

    let usage = json.get("usage").unwrap_or(&json);
    let rolling = parse_opencode_window(usage.get("rolling"), "5h");
    let weekly = parse_opencode_window(usage.get("weekly"), "周");
    let monthly = parse_opencode_window(usage.get("monthly"), "月");

    if rolling.is_none() && weekly.is_none() && monthly.is_none() {
        return make_snapshot(
            cfg,
            "error",
            Some("未解析到 OpenCode Go 额度字段".into()),
            None,
            None,
            None,
            None,
            None,
            false,
        );
    }

    let (primary, secondary, extra) = if rolling.is_some() || weekly.is_some() {
        let note = monthly.map(|m| format!("月度剩余 {}%", m.remaining_percent.round() as i64));
        (rolling, weekly, note)
    } else {
        (monthly, None, None)
    };

    make_snapshot(
        cfg,
        "ready",
        None,
        primary,
        secondary,
        extra,
        Some("OpenCode Go".into()),
        None,
        false,
    )
}

fn parse_opencode_window(obj: Option<&Value>, label: &str) -> Option<QuotaWindowData> {
    let dict = obj?;
    let rem = if let Some(r) = json_number(dict.get("remainingPercent").or_else(|| dict.get("remaining_percent"))) {
        clamp_pct(r)
    } else if let Some(u) = json_number(
        dict.get("percent")
            .or_else(|| dict.get("usedPercent"))
            .or_else(|| dict.get("used_percent")),
    ) {
        clamp_pct(100.0 - u)
    } else {
        return None;
    };
    let reset_iso = dict
        .get("resetsAt")
        .or_else(|| dict.get("resets_at"))
        .and_then(|v| v.as_str())
        .map(|s| s.to_string());
    Some(QuotaWindowData {
        label: label.into(),
        remaining_percent: rem,
        reset_iso,
    })
}

fn resolve_opencode_key(cfg: &ProviderConfig) -> Option<String> {
    let cleaned = clean_token(&cfg.manual_token);
    if !cleaned.is_empty() {
        return Some(cleaned);
    }

    if cfg.uses_isolated_config_dir() {
        let dir = PathBuf::from(cfg.normalized_config_dir());
        let isolated_candidates = [
            dir.join("opencode").join("auth.json"),
            dir.join("auth.json"),
            dir.join("opencode.json"),
        ];
        for p in isolated_candidates {
            if let Ok(raw) = fs::read_to_string(p) {
                if let Ok(v) = serde_json::from_str::<Value>(&raw) {
                    if let Some(k) = find_opencode_key(&v, false) {
                        return Some(k);
                    }
                }
            }
        }
        return None;
    }

    if let Ok(env_key) = std::env::var("OPENCODE_API_KEY") {
        let trimmed = env_key.trim();
        if !trimmed.is_empty() {
            return Some(trimmed.to_string());
        }
    }

    let mut candidates = Vec::new();
    if let Some(home) = dirs::home_dir() {
        candidates.push(home.join(".local").join("share").join("opencode").join("auth.json"));
        candidates.push(home.join(".config").join("opencode").join("auth.json"));
        candidates.push(home.join(".config").join("opencode").join("opencode.json"));
    }
    if let Some(cfg_dir) = dirs::config_dir() {
        candidates.push(cfg_dir.join("opencode").join("auth.json"));
        candidates.push(cfg_dir.join("opencode").join("opencode.json"));
    }
    if let Some(local_dir) = dirs::data_local_dir() {
        candidates.push(local_dir.join("opencode").join("auth.json"));
        candidates.push(local_dir.join("opencode").join("opencode.json"));
    }

    for p in candidates {
        if let Ok(raw) = fs::read_to_string(p) {
            if let Ok(v) = serde_json::from_str::<Value>(&raw) {
                if let Some(k) = find_opencode_key(&v, false) {
                    return Some(k);
                }
            }
        }
    }
    None
}

fn find_opencode_key(val: &Value, in_scope: bool) -> Option<String> {
    let map = val.as_object()?;
    for branch in ["opencode-go", "opencode", "zen"] {
        if let Some(v) = map.get(branch) {
            if let Some(s) = v.as_str().filter(|s| !s.is_empty()) {
                return Some(s.to_string());
            }
            if let Some(found) = find_opencode_key(v, true) {
                return Some(found);
            }
        }
    }
    for container in ["provider", "providers", "options"] {
        if let Some(v) = map.get(container) {
            if let Some(found) = find_opencode_key(v, in_scope) {
                return Some(found);
            }
        }
    }
    for field in ["apiKey", "api_key", "key", "token"] {
        if let Some(s) = map.get(field).and_then(|v| v.as_str()) {
            let t = s.trim();
            if t.starts_with("oc_") || (in_scope && t.len() >= 12) {
                return Some(t.to_string());
            }
        }
    }
    None
}

// MARK: - 5. Custom PowerShell / Shell Command JSON Provider

async fn fetch_custom_command(cfg: &ProviderConfig) -> ProviderQuotaSnapshot {
    let cmd = cfg.custom_command.trim();
    if cmd.is_empty() {
        return make_snapshot(
            cfg,
            "notConfigured",
            Some("请在设置中填写输出 JSON 的自定义命令".into()),
            None,
            None,
            None,
            None,
            None,
            false,
        );
    }

    #[cfg(windows)]
    let exec = run_command_with_timeout(
        "powershell.exe",
        &["-NoProfile", "-NonInteractive", "-Command", cmd],
        12,
    )
    .await;

    #[cfg(not(windows))]
    let exec = run_command_with_timeout("/bin/sh", &["-c", cmd], 12).await;

    let (code, stdout, stderr) = match exec {
        Ok(res) => res,
        Err(e) => {
            return make_snapshot(cfg, "error", Some(e), None, None, None, None, None, false);
        }
    };

    if code != 0 {
        let msg = if stderr.trim().is_empty() {
            format!("自定义命令退出码 {}", code)
        } else {
            stderr.trim().chars().take(120).collect()
        };
        return make_snapshot(cfg, "error", Some(msg), None, None, None, None, None, false);
    }

    let json: Value = match serde_json::from_str(stdout.trim()) {
        Ok(v) => v,
        Err(_) => {
            return make_snapshot(
                cfg,
                "error",
                Some("自定义命令未返回合法 JSON".into()),
                None,
                None,
                None,
                None,
                None,
                false,
            )
        }
    };

    let fh_pct = json_number(
        json.get("fiveHourRemaining")
            .or_else(|| json.get("5h"))
            .or_else(|| json.get("remaining")),
    )
    .or_else(|| {
        json_number(json.get("fiveHourUsed").or_else(|| json.get("5hUsed")))
            .map(|u| 100.0 - u)
    });

    let wk_pct = json_number(
        json.get("weeklyRemaining")
            .or_else(|| json.get("weekly"))
            .or_else(|| json.get("7d")),
    )
    .or_else(|| {
        json_number(json.get("weeklyUsed").or_else(|| json.get("7dUsed"))).map(|u| 100.0 - u)
    });

    let fh = fh_pct.map(|p| QuotaWindowData {
        label: "5h".into(),
        remaining_percent: clamp_pct(p),
        reset_iso: json
            .get("fiveHourReset")
            .or_else(|| json.get("5hReset"))
            .and_then(|v| v.as_str())
            .map(|s| s.to_string()),
    });
    let wk = wk_pct.map(|p| QuotaWindowData {
        label: "周".into(),
        remaining_percent: clamp_pct(p),
        reset_iso: json
            .get("weeklyReset")
            .or_else(|| json.get("7dReset"))
            .and_then(|v| v.as_str())
            .map(|s| s.to_string()),
    });

    if fh.is_none() && wk.is_none() {
        return make_snapshot(
            cfg,
            "error",
            Some("JSON 需包含 5h 或 weekly 数值字段".into()),
            None,
            None,
            None,
            None,
            None,
            false,
        );
    }

    make_snapshot(
        cfg,
        "ready",
        None,
        fh,
        wk,
        json.get("note").and_then(|v| v.as_str()).map(|s| s.to_string()),
        json.get("plan")
            .or_else(|| json.get("subtitle"))
            .and_then(|v| v.as_str())
            .map(|s| s.to_string()),
        json.get("email")
            .or_else(|| json.get("account"))
            .and_then(|v| v.as_str())
            .map(|s| s.to_string()),
        false,
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::normalize_dir_path;

    fn sample_cfg(kind: ProviderKind) -> ProviderConfig {
        ProviderConfig::defaults()
            .into_iter()
            .find(|p| p.kind == kind)
            .unwrap_or_else(|| ProviderConfig::defaults().remove(0))
    }

    #[test]
    fn agy_parses_uuid_buckets_and_zero_one_integers() {
        let cfg = sample_cfg(ProviderKind::Antigravity);
        let raw = r#"{
            "status": "SUCCESS",
            "command": {
                "data": {
                    "user": { "email": "dev@example.com" },
                    "ai_credits": { "remaining": 420 },
                    "groups": [{
                        "name": "Gemini Models",
                        "buckets": [
                            {"id": "uuid-1", "window": "weekly", "remaining_fraction": 0},
                            {"id": "uuid-2", "window": "5h", "remaining_fraction": 1}
                        ]
                    }]
                }
            }
        }"#;
        let snap = parse_agy_json(raw, &cfg).expect("must parse");
        assert_eq!(snap.status, "ready");
        assert_eq!(snap.five_hour.as_ref().unwrap().remaining_percent, 100.0);
        assert_eq!(snap.weekly.as_ref().unwrap().remaining_percent, 0.0);
        assert_eq!(snap.account_label.as_deref(), Some("dev@example.com"));
        assert_eq!(snap.extra_note.as_deref(), Some("AI Credits: 420"));
    }

    #[test]
    fn json_number_rejects_booleans() {
        assert_eq!(json_number(Some(&serde_json::json!(false))), None);
        assert_eq!(json_number(Some(&serde_json::json!(true))), None);
        assert_eq!(json_number(Some(&serde_json::json!(0))), Some(0.0));
        assert_eq!(json_number(Some(&serde_json::json!(1))), Some(1.0));
    }

    #[test]
    fn codex_jwt_and_window_parsing() {
        let header = "eyJhbGciOiJub25lIn0";
        let payload = "eyJlbWFpbCI6InRlYW1AZXhhbXBsZS5jb20iLCJodHRwczovL2FwaS5vcGVuYWkuY29tL2F1dGgiOnsiY2hhdGdwdF9hY2NvdW50X2lkIjoiYWNjdF85OTkifX0";
        let auth_json = format!(
            r#"{{"tokens":{{"access_token":"tok_1","id_token":"{}.{}.sig"}}}}"#,
            header, payload
        );
        let auth = parse_codex_auth_json(&auth_json, None).expect("must parse");
        assert_eq!(auth.token, "tok_1");
        assert_eq!(auth.email.as_deref(), Some("team@example.com"));
        assert_eq!(auth.account_id.as_deref(), Some("acct_999"));

        let w = parse_codex_window(
            Some(&serde_json::json!({"used_percent": 100, "reset_at": "2026-12-26T05:00:00Z"})),
            "5h",
            Utc::now(),
        )
        .expect("must parse 0% remaining");
        assert_eq!(w.remaining_percent, 0.0);
        assert!(w.reset_iso.is_some());
    }

    #[test]
    fn opencode_key_isolation() {
        let foreign = serde_json::json!({
            "anthropic": { "api_key": "sk-ant-1234567890123456" },
            "api_key": "sk-proj-1234567890123456"
        });
        assert_eq!(find_opencode_key(&foreign, false), None);

        let nested = serde_json::json!({
            "provider": { "opencode": { "options": { "apiKey": "oc_sk_unit_test" } } }
        });
        assert_eq!(
            find_opencode_key(&nested, false).as_deref(),
            Some("oc_sk_unit_test")
        );
    }

    #[test]
    fn normalize_windows_drive_root_preserved() {
        assert_eq!(normalize_dir_path("C:\\"), "C:\\");
        assert_eq!(normalize_dir_path("D:\\profiles\\claude-2\\"), "D:\\profiles\\claude-2");
    }
}
