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

fn make_snapshot(
    cfg: &ProviderConfig,
    status: &str,
    status_message: Option<String>,
    five_hour: Option<QuotaWindowData>,
    weekly: Option<QuotaWindowData>,
    extra_note: Option<String>,
    plan_name: Option<String>,
    is_rate_limited: bool,
) -> ProviderQuotaSnapshot {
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
            ".local/bin/agy.exe",
            ".local/bin/agy.cmd",
            ".local/bin/agy",
            "AppData/Local/Programs/Antigravity/agy.exe",
        ] {
            let p = home.join(rel);
            if p.is_file() {
                return Some(p.to_string_lossy().to_string());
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
                false,
            )
        }
    };

    let (code, stdout, stderr) = match run_command_with_timeout(&bin, &["usage", "--json"], 15).await {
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
            return make_snapshot(cfg, status, Some(err), None, None, None, None, false);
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
            false,
        );
    }

    let msg = if combined.trim().is_empty() {
        format!("agy usage 返回异常 ({})", code)
    } else {
        combined.trim().chars().take(120).collect()
    };
    make_snapshot(cfg, "error", Some(msg), None, None, None, None, false)
}

fn parse_agy_json(raw: &str, cfg: &ProviderConfig) -> Option<ProviderQuotaSnapshot> {
    let root: Value = serde_json::from_str(raw.trim()).ok()?;
    if let Some(st) = root.get("status").and_then(|v| v.as_str()) {
        if !st.eq_ignore_ascii_case("SUCCESS") {
            return None;
        }
    }
    let data = root
        .get("command")
        .and_then(|c| c.get("data"))
        .unwrap_or(&root);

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

    let plan_name = data
        .get("plan")
        .or_else(|| data.get("plan_name"))
        .or_else(|| root.get("plan"))
        .and_then(|v| v.as_str())
        .map(|s| s.to_string());

    Some(make_snapshot(
        cfg,
        "ready",
        None,
        five_hour,
        weekly,
        None,
        plan_name,
        false,
    ))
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

async fn fetch_claude(client: &Client, cfg: &ProviderConfig) -> ProviderQuotaSnapshot {
    let token = match resolve_claude_token(&cfg.manual_token) {
        Some(t) => t,
        None => {
            return make_snapshot(
                cfg,
                "notConfigured",
                Some("未检测到 Claude Code 登录凭证，请登录 claude 或填入 Token".into()),
                None,
                None,
                None,
                None,
                false,
            )
        }
    };

    let resp = match client
        .get("https://api.anthropic.com/api/oauth/usage")
        .header("Authorization", format!("Bearer {}", token))
        .header("anthropic-beta", "oauth-2025-04-20")
        .header("User-Agent", "claude-code/2.1.0")
        .header("Accept", "application/json")
        .send()
        .await
    {
        Ok(r) => r,
        Err(e) => {
            return make_snapshot(cfg, "error", Some(e.to_string()), None, None, None, None, false)
        }
    };

    let code = resp.status().as_u16();
    if code == 401 || code == 403 {
        return make_snapshot(
            cfg,
            "notConfigured",
            Some("Claude Token 已过期，请重新登录 Claude Code".into()),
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
            Some("触发 Claude 频率限制（429），已自动退避".into()),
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
            Some(format!("Claude 接口返回 HTTP {}", code)),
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
            return make_snapshot(cfg, "error", Some(e.to_string()), None, None, None, None, false)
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
        Some("Claude".into()),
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

fn resolve_claude_token(manual: &str) -> Option<String> {
    let cleaned = clean_token(manual);
    if !cleaned.is_empty() {
        return Some(cleaned);
    }
    let home = dirs::home_dir()?;
    let path = home.join(".claude").join(".credentials.json");
    let raw = fs::read_to_string(path).ok()?;
    let v: Value = serde_json::from_str(&raw).ok()?;
    v.get("claudeAiOauth")
        .and_then(|o| o.get("accessToken"))
        .or_else(|| v.get("accessToken"))
        .or_else(|| v.get("access_token"))
        .and_then(|t| t.as_str())
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
}

// MARK: - 3. GPT / Codex (chatgpt.com/backend-api/wham/usage + fresh local JSONL fallback)

async fn fetch_codex(client: &Client, cfg: &ProviderConfig) -> ProviderQuotaSnapshot {
    if let Some((token, account_id)) = resolve_codex_auth(&cfg.manual_token) {
        let mut req = client
            .get("https://chatgpt.com/backend-api/wham/usage")
            .header("Authorization", format!("Bearer {}", token))
            .header("Accept", "application/json")
            .header("User-Agent", "codex-cli");
        if let Some(acc) = account_id {
            req = req.header("ChatGPT-Account-Id", acc);
        }

        match req.send().await {
            Ok(resp) => {
                let code = resp.status().as_u16();
                if code == 401 || code == 403 {
                    return make_snapshot(
                        cfg,
                        "notConfigured",
                        Some("Codex Token 已过期，请重新运行 codex login".into()),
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
                        Some("触发 OpenAI 频率限制（429），已自动退避".into()),
                        None,
                        None,
                        None,
                        None,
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
                            return make_snapshot(
                                cfg,
                                "ready",
                                None,
                                primary,
                                secondary,
                                None,
                                plan.or_else(|| Some("Codex".into())),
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
                    false,
                );
            }
            Err(e) => {
                if let Some(local) = parse_codex_local_sessions(cfg) {
                    return local;
                }
                return make_snapshot(cfg, "error", Some(e.to_string()), None, None, None, None, false);
            }
        }
    }

    if let Some(local) = parse_codex_local_sessions(cfg) {
        return local;
    }

    make_snapshot(
        cfg,
        "notConfigured",
        Some("未检测到 Codex 登录凭证（~/.codex/auth.json），可运行 codex login 或填入 Token".into()),
        None,
        None,
        None,
        None,
        false,
    )
}

fn resolve_codex_auth(manual: &str) -> Option<(String, Option<String>)> {
    let cleaned = clean_token(manual);
    if !cleaned.is_empty() {
        return Some((cleaned, None));
    }
    let home = dirs::home_dir()?;
    let raw = fs::read_to_string(home.join(".codex").join("auth.json")).ok()?;
    let v: Value = serde_json::from_str(&raw).ok()?;
    if let Some(tokens) = v.get("tokens") {
        if let Some(tok) = tokens
            .get("access_token")
            .and_then(|s| s.as_str())
            .filter(|s| !s.is_empty())
        {
            let acc = tokens
                .get("account_id")
                .and_then(|s| s.as_str())
                .map(|s| s.to_string());
            return Some((tok.to_string(), acc));
        }
    }
    v.get("access_token")
        .and_then(|s| s.as_str())
        .filter(|s| !s.is_empty())
        .map(|tok| {
            let acc = v
                .get("account_id")
                .and_then(|s| s.as_str())
                .map(|s| s.to_string());
            (tok.to_string(), acc)
        })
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
    let home = dirs::home_dir()?;
    let sessions_dir = home.join(".codex").join("sessions");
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
                    false,
                ));
            }
        }
    }
    None
}

// MARK: - 4. OpenCode Go (opencode.ai/zen/go/v1/usage)

async fn fetch_opencode_go(client: &Client, cfg: &ProviderConfig) -> ProviderQuotaSnapshot {
    let api_key = match resolve_opencode_key(&cfg.manual_token) {
        Some(k) => k,
        None => {
            return make_snapshot(
                cfg,
                "notConfigured",
                Some("未配置 OpenCode Go API Key（oc_sk_...）".into()),
                None,
                None,
                None,
                None,
                false,
            )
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
            return make_snapshot(cfg, "error", Some(e.to_string()), None, None, None, None, false)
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
            false,
        );
    }

    let json: Value = match resp.json().await {
        Ok(v) => v,
        Err(e) => {
            return make_snapshot(cfg, "error", Some(e.to_string()), None, None, None, None, false)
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

fn resolve_opencode_key(manual: &str) -> Option<String> {
    let cleaned = clean_token(manual);
    if !cleaned.is_empty() {
        return Some(cleaned);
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
            return make_snapshot(cfg, "error", Some(e), None, None, None, None, false);
        }
    };

    if code != 0 {
        let msg = if stderr.trim().is_empty() {
            format!("自定义命令退出码 {}", code)
        } else {
            stderr.trim().chars().take(120).collect()
        };
        return make_snapshot(cfg, "error", Some(msg), None, None, None, None, false);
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
        false,
    )
}
