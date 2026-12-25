#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod models;
mod providers;

use models::{
    load_cached_records, load_settings, normalize_dir_path, save_cached_records, save_settings,
    CachedQuotaRecord, LumaQuotaSettings, ProviderConfig, ProviderKind, ProviderQuotaSnapshot,
};
use reqwest::Client;
use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tauri::menu::{Menu, MenuItem, PredefinedMenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{
    AppHandle, Emitter, LogicalPosition, LogicalSize, Manager, State, WebviewUrl,
    WebviewWindowBuilder,
};
use tokio::sync::Mutex;

#[cfg(windows)]
use std::os::windows::process::CommandExt;

#[cfg(windows)]
const CREATE_NEW_CONSOLE: u32 = 0x00000010;

struct AppState {
    client: Client,
    settings: Mutex<LumaQuotaSettings>,
    snapshots: Mutex<HashMap<String, ProviderQuotaSnapshot>>,
    cached_records: Mutex<HashMap<String, CachedQuotaRecord>>,
    last_fetch_at: Mutex<HashMap<String, Instant>>,
    backoff_until: Mutex<HashMap<String, Instant>>,
    in_flight: Mutex<HashSet<String>>,
    generation: Mutex<HashMap<String, u64>>,
}

#[derive(serde::Serialize, Clone)]
#[serde(rename_all = "camelCase")]
struct FullStatePayload {
    settings: LumaQuotaSettings,
    snapshots: HashMap<String, ProviderQuotaSnapshot>,
    cached_ids: Vec<String>,
    configured_token_ids: Vec<String>,
}

async fn build_payload(state: &AppState) -> FullStatePayload {
    let mut settings = state.settings.lock().await.clone();
    let mut configured_token_ids = Vec::new();
    // Redact plaintext secrets before broadcasting to webviews (widget never needs tokens!)
    for p in &mut settings.providers {
        if !p.manual_token.trim().is_empty() {
            configured_token_ids.push(p.id.clone());
            p.manual_token.clear();
        }
    }
    let snapshots = state.snapshots.lock().await.clone();
    let cached_ids = state.cached_records.lock().await.keys().cloned().collect();
    FullStatePayload {
        settings,
        snapshots,
        cached_ids,
        configured_token_ids,
    }
}

async fn emit_state(app: &AppHandle, state: &AppState) {
    let payload = build_payload(state).await;
    let _ = app.emit("lumaquota://state", payload);
}

#[tauri::command]
async fn get_state(state: State<'_, Arc<AppState>>) -> Result<FullStatePayload, String> {
    Ok(build_payload(&state).await)
}

#[tauri::command]
async fn save_app_settings(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    mut settings: LumaQuotaSettings,
    token_updates: Option<HashMap<String, String>>,
) -> Result<FullStatePayload, String> {
    settings.max_concentric_rings = settings.max_concentric_rings.clamp(1, 4);
    for p in &mut settings.providers {
        p.config_dir = normalize_dir_path(&p.config_dir);
    }

    let (old_cap, old_tokens, old_enabled_map) = {
        let old = state.settings.lock().await;
        let tokens: HashMap<String, String> = old
            .providers
            .iter()
            .map(|p| (p.id.clone(), p.manual_token.clone()))
            .collect();
        let enabled: HashMap<String, bool> = old
            .providers
            .iter()
            .map(|p| (p.id.clone(), p.is_enabled))
            .collect();
        (old.max_concentric_rings, tokens, enabled)
    };

    // Preserve stored secret tokens unless explicitly updated/cleared via `token_updates` or non-empty field
    for p in &mut settings.providers {
        if let Some(ref updates) = token_updates {
            if let Some(new_tok) = updates.get(&p.id) {
                p.manual_token = new_tok.trim().to_string();
                continue;
            }
        }
        if p.manual_token.trim().is_empty() {
            if let Some(existing_tok) = old_tokens.get(&p.id) {
                p.manual_token = existing_tok.clone();
            }
        }
    }

    // Reconcile ring pin state invariants (CRITICAL #1):
    // 1. Disabled providers release `show_in_rings` so re-enabling never hijacks an occupied ring!
    for p in &mut settings.providers {
        if !p.is_enabled {
            p.show_in_rings = false;
        }
    }
    // 2. When `max_concentric_rings` shrinks (or overflow pinned accounts exist), unpin overflow items cleanly.
    {
        let snaps = state.snapshots.lock().await;
        let cached = state.cached_records.lock().await;
        let next_cap = settings.max_concentric_rings;
        let cap_decreased = next_cap < old_cap;
        let kept_ids = compute_visible_ring_ids(&settings, &snaps, &cached);
        if cap_decreased || kept_ids.len() >= next_cap {
            for p in &mut settings.providers {
                if p.is_enabled && p.show_in_rings && !kept_ids.contains(&p.id) {
                    let is_hidden_unconf = settings.hide_unconfigured_rings
                        && matches!(
                            snaps.get(&p.id).map(|s| s.status.as_str()),
                            Some("notConfigured") | Some("idle")
                        )
                        && !cached.contains_key(&p.id);
                    if cap_decreased || !is_hidden_unconf {
                        p.show_in_rings = false;
                    }
                }
            }
        }
    }

    let valid_ids: HashSet<String> = settings.providers.iter().map(|p| p.id.clone()).collect();
    let disabled_or_removed: HashSet<String> = old_enabled_map
        .keys()
        .filter(|id| {
            !settings
                .providers
                .iter()
                .any(|p| &p.id == *id && p.is_enabled)
        })
        .cloned()
        .collect();
    let newly_enabled_ids: HashSet<String> = settings
        .providers
        .iter()
        .filter(|p| p.is_enabled && old_enabled_map.get(&p.id) == Some(&false))
        .map(|p| p.id.clone())
        .collect();

    let always_on_top = settings.always_on_top;

    // Bump generation & release `in_flight` for any disabled/removed provider so stale fetches never resurrect or leak in-flight slots!
    {
        let mut gens = state.generation.lock().await;
        for id in &disabled_or_removed {
            let entry = gens.entry(id.clone()).or_insert(0);
            *entry = entry.wrapping_add(1);
        }
        gens.retain(|id, _| valid_ids.contains(id));
    }
    {
        state
            .in_flight
            .lock()
            .await
            .retain(|id| valid_ids.contains(id) && !disabled_or_removed.contains(id));
    }

    save_settings(&settings);
    {
        let mut snaps = state.snapshots.lock().await;
        snaps.retain(|id, _| valid_ids.contains(id));
        for cfg in &settings.providers {
            if let Some(snap) = snaps.get_mut(&cfg.id) {
                snap.name = cfg.name.clone();
                snap.short_code = cfg.short_code.clone();
                snap.glyph = cfg.glyph.clone();
                snap.theme_color = cfg.theme_color.clone();
                let alias = cfg.account_alias.trim();
                snap.account_alias = if alias.is_empty() {
                    None
                } else {
                    Some(alias.to_string())
                };
            }
        }
    }
    {
        let mut cached = state.cached_records.lock().await;
        let before = cached.len();
        cached.retain(|id, _| valid_ids.contains(id));
        if cached.len() != before {
            save_cached_records(&cached);
        }
    }
    {
        state.last_fetch_at.lock().await.retain(|id, _| valid_ids.contains(id));
        state.backoff_until.lock().await.retain(|id, _| valid_ids.contains(id));
    }
    *state.settings.lock().await = settings;

    if let Some(win) = app.get_webview_window("widget") {
        let _ = win.set_always_on_top(always_on_top);
    }

    emit_state(&app, &state).await;

    if !newly_enabled_ids.is_empty() {
        let app_clone = app.clone();
        let state_clone = state.inner().clone();
        tauri::async_runtime::spawn(async move {
            run_refresh(&app_clone, &state_clone, Some(newly_enabled_ids), true).await;
        });
    }

    Ok(build_payload(&state).await)
}

#[tauri::command]
async fn refresh_all(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    force: bool,
) -> Result<FullStatePayload, String> {
    run_refresh(&app, &state, None, force).await;
    Ok(build_payload(&state).await)
}

#[tauri::command]
async fn refresh_provider(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    id: String,
) -> Result<FullStatePayload, String> {
    let mut set = HashSet::new();
    set.insert(id);
    run_refresh(&app, &state, Some(set), true).await;
    Ok(build_payload(&state).await)
}

#[tauri::command]
async fn refresh_unpinned_stale(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
) -> Result<FullStatePayload, String> {
    let stale_ids: HashSet<String> = {
        let settings = state.settings.lock().await;
        let snaps = state.snapshots.lock().await;
        let cached = state.cached_records.lock().await;
        let last = state.last_fetch_at.lock().await;
        let backoff = state.backoff_until.lock().await;
        let in_flight = state.in_flight.lock().await;
        let visible_ids = compute_visible_ring_ids(&settings, &snaps, &cached);
        let now = Instant::now();
        settings
            .providers
            .iter()
            .filter(|c| c.is_enabled && !visible_ids.contains(&c.id))
            .filter(|c| !in_flight.contains(&c.id))
            .filter(|c| backoff.get(&c.id).map(|u| now >= *u).unwrap_or(true))
            .filter(|c| {
                last.get(&c.id)
                    .map(|t| now.duration_since(*t) >= Duration::from_secs(60))
                    .unwrap_or(true)
            })
            .map(|c| c.id.clone())
            .collect()
    };

    if !stale_ids.is_empty() {
        run_refresh(&app, &state, Some(stale_ids), true).await;
    }
    Ok(build_payload(&state).await)
}

#[tauri::command]
async fn open_terminal_login(kind: String, config_dir: String) -> Result<String, String> {
    // Strip any ASCII control characters / newlines for safety
    let clean_raw: String = config_dir
        .chars()
        .filter(|c| !c.is_control())
        .collect();
    let norm_dir = normalize_dir_path(&clean_raw);

    if !norm_dir.is_empty() {
        let dir_path = PathBuf::from(&norm_dir);
        let _ = fs::create_dir_all(&dir_path);
        if kind == "codex" {
            let toml_path = dir_path.join("config.toml");
            if !toml_path.exists() {
                let _ = fs::write(&toml_path, "cli_auth_credentials_store = \"file\"\n");
            }
        }
    }

    // Zero command-string interpolation: pass isolated directory exclusively via Command::env(...)!
    let (env_key, literal_cmd): (Option<&str>, &str) = match kind.as_str() {
        "claude" => (Some("CLAUDE_CONFIG_DIR"), "claude login"),
        "codex" => (Some("CODEX_HOME"), "codex login"),
        "antigravity" => (None, "agy login"),
        _ => return Err("该平台不支持终端登录".into()),
    };

    #[cfg(windows)]
    {
        let mut cmd = std::process::Command::new("powershell.exe");
        cmd.args(["-NoExit", "-Command", literal_cmd])
            .creation_flags(CREATE_NEW_CONSOLE);
        if let Some(key) = env_key {
            if !norm_dir.is_empty() {
                cmd.env(key, &norm_dir);
            }
        }
        cmd.spawn().map_err(|e| format!("启动终端失败: {}", e))?;
    }

    let summary = match (env_key, norm_dir.is_empty()) {
        (Some(k), false) => format!("{}={} → {}", k, norm_dir, literal_cmd),
        _ => literal_cmd.to_string(),
    };
    Ok(summary)
}

#[tauri::command]
async fn set_widget_bounds(
    app: AppHandle,
    x: f64,
    y: f64,
    width: f64,
    height: f64,
) -> Result<(), String> {
    if let Some(win) = app.get_webview_window("widget") {
        let target_w = width.max(16.0);
        let target_h = height.max(48.0);
        let scale = win.scale_factor().unwrap_or(1.0);
        let cur_x = win
            .outer_position()
            .map(|p| p.x as f64 / scale)
            .unwrap_or(x);
        // Move before growing when sliding left, shrink before moving when sliding right (minimizes right-anchor jitter!)
        if x < cur_x {
            let _ = win.set_position(LogicalPosition::new(x, y));
            let _ = win.set_size(LogicalSize::new(target_w, target_h));
        } else {
            let _ = win.set_size(LogicalSize::new(target_w, target_h));
            let _ = win.set_position(LogicalPosition::new(x, y));
        }
    }
    Ok(())
}

#[tauri::command]
async fn open_settings_window(app: AppHandle) -> Result<(), String> {
    open_or_focus_settings(&app);
    Ok(())
}

#[tauri::command]
async fn trigger_test_alert(app: AppHandle) -> Result<(), String> {
    let _ = app.emit("lumaquota://test-alert", ());
    Ok(())
}

#[tauri::command]
async fn snap_preset(app: AppHandle, preset: String) -> Result<(), String> {
    let _ = app.emit("lumaquota://snap-preset", preset);
    Ok(())
}

#[tauri::command]
async fn quit_app(app: AppHandle) -> Result<(), String> {
    app.exit(0);
    Ok(())
}

fn open_or_focus_settings(app: &AppHandle) {
    if let Some(existing) = app.get_webview_window("settings") {
        let _ = existing.show();
        let _ = existing.set_focus();
        return;
    }

    let _ = WebviewWindowBuilder::new(app, "settings", WebviewUrl::App("settings.html".into()))
        .title("LumaQuota 偏好设置")
        .inner_size(640.0, 580.0)
        .min_inner_size(560.0, 440.0)
        .resizable(true)
        .center()
        .build();
}

fn compute_visible_ring_ids(
    settings: &LumaQuotaSettings,
    snaps: &HashMap<String, ProviderQuotaSnapshot>,
    cached: &HashMap<String, CachedQuotaRecord>,
) -> HashSet<String> {
    let cap = settings.max_concentric_rings.clamp(1, 4);
    let pinned: Vec<&ProviderConfig> = settings
        .providers
        .iter()
        .filter(|p| p.is_enabled && p.show_in_rings)
        .collect();

    if settings.hide_unconfigured_rings {
        let active: Vec<&ProviderConfig> = pinned
            .iter()
            .copied()
            .filter(|p| match snaps.get(&p.id).map(|s| s.status.as_str()) {
                Some("notConfigured") | Some("idle") => cached.contains_key(&p.id),
                _ => true,
            })
            .collect();
        if !active.is_empty() {
            return active.into_iter().take(cap).map(|p| p.id.clone()).collect();
        }
    }

    pinned.into_iter().take(cap).map(|p| p.id.clone()).collect()
}

async fn apply_multi_account_agy(
    state: &Arc<AppState>,
    live_snap: ProviderQuotaSnapshot,
    agy_configs: Vec<ProviderConfig>,
) {
    let now = Instant::now();

    // Non-ready outcomes: update last_fetch_at for ALL enabled AGY configs and preserve caches cleanly!
    if live_snap.status != "ready" {
        let fallback_msg = if live_snap.status == "notConfigured" {
            "当前 agy 未登录 · 显示上次缓存".to_string()
        } else {
            let short_err: String = live_snap
                .status_message
                .clone()
                .unwrap_or_default()
                .chars()
                .take(36)
                .collect();
            format!("上次缓存 · {}", short_err)
        };

        let mut snaps = state.snapshots.lock().await;
        let cached = state.cached_records.lock().await;
        let mut last_map = state.last_fetch_at.lock().await;
        for cfg in agy_configs {
            last_map.insert(cfg.id.clone(), now);
            if let Some(rec) = cached.get(&cfg.id) {
                snaps.insert(cfg.id.clone(), rec.to_stale_snapshot(&cfg, fallback_msg.clone()));
            } else {
                let alias = cfg.account_alias.trim();
                let bound = cfg.account_id.trim();
                snaps.insert(
                    cfg.id.clone(),
                    ProviderQuotaSnapshot {
                        id: cfg.id.clone(),
                        kind: cfg.kind.clone(),
                        name: cfg.name.clone(),
                        short_code: cfg.short_code.clone(),
                        glyph: cfg.glyph.clone(),
                        theme_color: cfg.theme_color.clone(),
                        status: live_snap.status.clone(),
                        status_message: live_snap.status_message.clone(),
                        five_hour: None,
                        weekly: None,
                        extra_note: None,
                        plan_name: None,
                        account_label: (!bound.is_empty()).then(|| bound.to_string()),
                        account_alias: (!alias.is_empty()).then(|| alias.to_string()),
                        fetched_at_ms: chrono::Utc::now().timestamp_millis(),
                        is_rate_limited: live_snap.is_rate_limited,
                        is_stale: false,
                    },
                );
            }
        }
        return;
    }

    let live_email = live_snap
        .account_label
        .clone()
        .unwrap_or_default()
        .trim()
        .to_string();

    let mut matched_id: Option<String> = None;
    let mut newly_bound_id: Option<String> = None;

    if !live_email.is_empty() {
        matched_id = agy_configs
            .iter()
            .find(|c| c.account_id.trim().eq_ignore_ascii_case(&live_email))
            .map(|c| c.id.clone());

        if matched_id.is_none() {
            if let Some(unbound) = agy_configs.iter().find(|c| c.account_id.trim().is_empty()) {
                matched_id = Some(unbound.id.clone());
                newly_bound_id = Some(unbound.id.clone());
            }
        }
    } else {
        // Missing email: ONLY attribute to an unbound AGY config — never overwrite a bound account's cache!
        matched_id = agy_configs
            .iter()
            .find(|c| c.account_id.trim().is_empty())
            .map(|c| c.id.clone());
    }

    if let Some(bind_id) = newly_bound_id {
        let mut settings = state.settings.lock().await;
        if let Some(p) = settings.providers.iter_mut().find(|p| p.id == bind_id) {
            p.account_id = live_email.clone();
            save_settings(&settings);
        }
    }

    let mut snaps = state.snapshots.lock().await;
    let mut cached = state.cached_records.lock().await;
    let mut last_map = state.last_fetch_at.lock().await;
    let mut cache_dirty = false;

    for cfg in agy_configs {
        last_map.insert(cfg.id.clone(), now);
        let alias = cfg.account_alias.trim();
        let alias_opt = if alias.is_empty() {
            None
        } else {
            Some(alias.to_string())
        };

        if matched_id.as_deref() == Some(cfg.id.as_str()) {
            let mut routed = live_snap.clone();
            routed.id = cfg.id.clone();
            routed.name = cfg.name.clone();
            routed.short_code = cfg.short_code.clone();
            routed.glyph = cfg.glyph.clone();
            routed.theme_color = cfg.theme_color.clone();
            routed.account_alias = alias_opt;
            routed.is_stale = false;
            cached.insert(cfg.id.clone(), CachedQuotaRecord::from_snapshot(&routed));
            snaps.insert(cfg.id.clone(), routed);
            cache_dirty = true;
        } else {
            let switch_msg = if live_email.is_empty() {
                "agy 未返回当前邮箱 · 保留缓存".to_string()
            } else {
                format!("已切走（当前 {}）· 显示上次缓存", live_email)
            };
            if let Some(rec) = cached.get(&cfg.id) {
                snaps.insert(cfg.id.clone(), rec.to_stale_snapshot(&cfg, switch_msg));
            } else if let Some(prev) = snaps.get(&cfg.id).filter(|p| p.status == "ready").cloned() {
                let rec = CachedQuotaRecord::from_snapshot(&prev);
                let stale = rec.to_stale_snapshot(&cfg, switch_msg);
                cached.insert(cfg.id.clone(), rec);
                snaps.insert(cfg.id.clone(), stale);
                cache_dirty = true;
            } else {
                let bound = cfg.account_id.trim();
                let hint = if bound.is_empty() {
                    "请点击“终端登录”登录此账号后自动归档".to_string()
                } else {
                    format!(
                        "当前 agy 登录为 {}，切回 {} 自动同步",
                        if live_email.is_empty() {
                            "未识别邮箱"
                        } else {
                            &live_email
                        },
                        bound
                    )
                };
                snaps.insert(
                    cfg.id.clone(),
                    ProviderQuotaSnapshot {
                        id: cfg.id.clone(),
                        kind: cfg.kind.clone(),
                        name: cfg.name.clone(),
                        short_code: cfg.short_code.clone(),
                        glyph: cfg.glyph.clone(),
                        theme_color: cfg.theme_color.clone(),
                        status: "notConfigured".into(),
                        status_message: Some(hint),
                        five_hour: None,
                        weekly: None,
                        extra_note: None,
                        plan_name: None,
                        account_label: (!bound.is_empty()).then(|| bound.to_string()),
                        account_alias: alias_opt,
                        fetched_at_ms: chrono::Utc::now().timestamp_millis(),
                        is_rate_limited: false,
                        is_stale: false,
                    },
                );
            }
        }
    }

    if cache_dirty {
        save_cached_records(&cached);
    }
}

async fn run_refresh(
    app: &AppHandle,
    state: &Arc<AppState>,
    target_ids: Option<HashSet<String>>,
    ignore_interval: bool,
) {
    let scheduled: Vec<(ProviderConfig, u64)> = {
        let settings = state.settings.lock().await;
        let snaps = state.snapshots.lock().await;
        let cached = state.cached_records.lock().await;
        let last = state.last_fetch_at.lock().await;
        let backoff = state.backoff_until.lock().await;
        let mut in_flight = state.in_flight.lock().await;
        let mut gens = state.generation.lock().await;
        let visible_ids = compute_visible_ring_ids(&settings, &snaps, &cached);
        let now = Instant::now();

        let mut seen_agy = false;
        let mut out = Vec::new();
        for c in settings.providers.iter().filter(|c| c.is_enabled) {
            if let Some(ref targets) = target_ids {
                if !targets.contains(&c.id) {
                    continue;
                }
            }
            if !ignore_interval {
                if in_flight.contains(&c.id) {
                    continue;
                }
                if backoff.get(&c.id).map(|u| now < *u).unwrap_or(false) {
                    continue;
                }
                let is_pinned = visible_ids.contains(&c.id);
                let interval_secs = if is_pinned {
                    c.refresh_seconds.max(15)
                } else {
                    (c.refresh_seconds.saturating_mul(3)).max(300)
                };
                if let Some(prev_at) = last.get(&c.id) {
                    if now.duration_since(*prev_at) < Duration::from_secs(interval_secs) {
                        continue;
                    }
                }
            }
            // Deduplicate Antigravity CLI executions across multi-account batches
            if c.kind == ProviderKind::Antigravity {
                if seen_agy {
                    continue;
                }
                seen_agy = true;
            }
            in_flight.insert(c.id.clone());
            let g = gens.entry(c.id.clone()).or_insert(0);
            *g = g.wrapping_add(1);
            out.push((c.clone(), *g));
        }
        out
    };

    if scheduled.is_empty() {
        return;
    }

    // Stagger same-kind requests gently (280ms) to prevent burst 429 on multi-account platforms
    let mut kind_counts: HashMap<ProviderKind, u64> = HashMap::new();
    let mut handles = Vec::new();
    for (cfg, gen) in scheduled {
        let ord = *kind_counts.get(&cfg.kind).unwrap_or(&0);
        kind_counts.insert(cfg.kind.clone(), ord + 1);
        let delay_ms = ord * 280;
        let client = state.client.clone();
        handles.push(tokio::spawn(async move {
            if delay_ms > 0 {
                tokio::time::sleep(Duration::from_millis(delay_ms)).await;
            }
            let snap = providers::fetch_provider(&client, &cfg).await;
            (cfg.id, gen, snap)
        }));
    }

    for h in handles {
        if let Ok((id, gen, mut snap)) = h.await {
            let current_gen = *state.generation.lock().await.get(&id).unwrap_or(&0);
            if current_gen == gen {
                state.in_flight.lock().await.remove(&id);
            }

            // Re-verify generation AND current enabled config so deleted/disabled providers are NEVER resurrected!
            let latest_cfg = {
                let settings = state.settings.lock().await;
                settings
                    .providers
                    .iter()
                    .find(|p| p.id == id && p.is_enabled)
                    .cloned()
            };
            let Some(latest_cfg) = latest_cfg else {
                continue;
            };
            if current_gen != gen {
                continue;
            }

            // Apply latest config appearance (alias/name/color/glyph) in case user edited while fetch was in flight
            snap.name = latest_cfg.name.clone();
            snap.short_code = latest_cfg.short_code.clone();
            snap.glyph = latest_cfg.glyph.clone();
            snap.theme_color = latest_cfg.theme_color.clone();
            let trimmed_alias = latest_cfg.account_alias.trim();
            snap.account_alias = (!trimmed_alias.is_empty()).then(|| trimmed_alias.to_string());

            state.last_fetch_at.lock().await.insert(id.clone(), Instant::now());

            if snap.is_rate_limited {
                state
                    .backoff_until
                    .lock()
                    .await
                    .insert(id.clone(), Instant::now() + Duration::from_secs(300));
            } else {
                state.backoff_until.lock().await.remove(&id);
            }

            if latest_cfg.kind == ProviderKind::Antigravity {
                let agy_configs: Vec<ProviderConfig> = state
                    .settings
                    .lock()
                    .await
                    .providers
                    .iter()
                    .filter(|p| p.kind == ProviderKind::Antigravity && p.is_enabled)
                    .cloned()
                    .collect();
                if agy_configs.len() >= 2 {
                    apply_multi_account_agy(state, snap, agy_configs).await;
                    continue;
                }
            }

            let mut map = state.snapshots.lock().await;
            if snap.status == "error" {
                if let Some(prev) = map.get(&id) {
                    if prev.status == "ready" {
                        let mut preserved = prev.clone();
                        preserved.name = latest_cfg.name.clone();
                        preserved.short_code = latest_cfg.short_code.clone();
                        preserved.glyph = latest_cfg.glyph.clone();
                        preserved.theme_color = latest_cfg.theme_color.clone();
                        preserved.account_alias = snap.account_alias.clone();
                        preserved.is_stale = true;
                        preserved.is_rate_limited = snap.is_rate_limited;
                        preserved.extra_note = snap
                            .status_message
                            .map(|m| format!("上次缓存 · {}", m.chars().take(36).collect::<String>()));
                        map.insert(id, preserved);
                        continue;
                    }
                }
            }
            if snap.status == "ready" {
                let mut cached = state.cached_records.lock().await;
                cached.insert(id.clone(), CachedQuotaRecord::from_snapshot(&snap));
                save_cached_records(&cached);
            }
            map.insert(id, snap);
        }
    }

    emit_state(app, state).await;
}

fn setup_tray(app: &AppHandle) -> tauri::Result<()> {
    let toggle = MenuItem::with_id(app, "toggle", "显示 / 隐藏悬浮球", true, None::<&str>)?;
    let dock_right = MenuItem::with_id(app, "dock_right", "贴靠屏幕右边缘", true, None::<&str>)?;
    let dock_left = MenuItem::with_id(app, "dock_left", "贴靠屏幕左边缘", true, None::<&str>)?;
    let refresh = MenuItem::with_id(app, "refresh", "立即刷新全部平台", true, None::<&str>)?;
    let settings = MenuItem::with_id(app, "settings", "偏好设置…", true, None::<&str>)?;
    let quit = MenuItem::with_id(app, "quit", "退出 LumaQuota", true, None::<&str>)?;

    let sep1 = PredefinedMenuItem::separator(app)?;
    let sep2 = PredefinedMenuItem::separator(app)?;

    let menu = Menu::with_items(
        app,
        &[
            &toggle,
            &dock_right,
            &dock_left,
            &sep1,
            &refresh,
            &settings,
            &sep2,
            &quit,
        ],
    )?;

    let icon = app
        .default_window_icon()
        .cloned()
        .expect("default window icon missing");

    TrayIconBuilder::with_id("lumaquota-tray")
        .icon(icon)
        .tooltip("LumaQuota — 多平台 AI 额度悬浮监控")
        .menu(&menu)
        .show_menu_on_left_click(false)
        .on_menu_event(|app, event| match event.id.as_ref() {
            "toggle" => {
                if let Some(win) = app.get_webview_window("widget") {
                    if win.is_visible().unwrap_or(false) {
                        let _ = win.hide();
                    } else {
                        let _ = win.show();
                    }
                }
            }
            "dock_right" => {
                let _ = app.emit("lumaquota://snap-preset", "dockRightEdge");
            }
            "dock_left" => {
                let _ = app.emit("lumaquota://snap-preset", "dockLeftEdge");
            }
            "refresh" => {
                let app_clone = app.clone();
                tauri::async_runtime::spawn(async move {
                    let st = app_clone.state::<Arc<AppState>>();
                    run_refresh(&app_clone, &st, None, true).await;
                });
            }
            "settings" => open_or_focus_settings(app),
            "quit" => app.exit(0),
            _ => {}
        })
        .on_tray_icon_event(|tray, event| {
            if let TrayIconEvent::Click {
                button: MouseButton::Left,
                button_state: MouseButtonState::Up,
                ..
            } = event
            {
                let app = tray.app_handle();
                if let Some(win) = app.get_webview_window("widget") {
                    if win.is_visible().unwrap_or(false) {
                        let _ = win.hide();
                    } else {
                        let _ = win.show();
                    }
                }
            }
        })
        .build(app)?;

    Ok(())
}

fn main() {
    let client = Client::builder()
        .timeout(Duration::from_secs(15))
        .build()
        .expect("failed to construct HTTP client");

    let initial_settings = load_settings();
    let initial_cached = load_cached_records();
    let mut initial_snapshots: HashMap<String, ProviderQuotaSnapshot> = HashMap::new();
    let agy_count = initial_settings
        .providers
        .iter()
        .filter(|p| p.kind == ProviderKind::Antigravity)
        .count();
    if agy_count >= 2 {
        for cfg in initial_settings
            .providers
            .iter()
            .filter(|p| p.kind == ProviderKind::Antigravity && p.is_enabled)
        {
            if let Some(rec) = initial_cached.get(&cfg.id) {
                initial_snapshots.insert(
                    cfg.id.clone(),
                    rec.to_stale_snapshot(cfg, "正在验证当前登录账号…".into()),
                );
            }
        }
    }

    let state = Arc::new(AppState {
        client,
        settings: Mutex::new(initial_settings),
        snapshots: Mutex::new(initial_snapshots),
        cached_records: Mutex::new(initial_cached),
        last_fetch_at: Mutex::new(HashMap::new()),
        backoff_until: Mutex::new(HashMap::new()),
        in_flight: Mutex::new(HashSet::new()),
        generation: Mutex::new(HashMap::new()),
    });

    tauri::Builder::default()
        .manage(state.clone())
        .setup(move |app| {
            setup_tray(app.handle())?;

            let app_handle = app.handle().clone();
            let bg_state = state.clone();
            tauri::async_runtime::spawn(async move {
                run_refresh(&app_handle, &bg_state, None, true).await;
                let mut interval = tokio::time::interval(Duration::from_secs(15));
                loop {
                    interval.tick().await;
                    run_refresh(&app_handle, &bg_state, None, false).await;
                }
            });

            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            get_state,
            save_app_settings,
            refresh_all,
            refresh_provider,
            refresh_unpinned_stale,
            open_terminal_login,
            set_widget_bounds,
            open_settings_window,
            trigger_test_alert,
            snap_preset,
            quit_app
        ])
        .run(tauri::generate_context!())
        .expect("error while running LumaQuota");
}
