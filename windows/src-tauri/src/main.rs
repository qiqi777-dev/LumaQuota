#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod models;
mod providers;

use models::{load_settings, save_settings, LumaQuotaSettings, ProviderQuotaSnapshot};
use reqwest::Client;
use std::collections::HashMap;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tauri::menu::{Menu, MenuItem, PredefinedMenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Emitter, LogicalPosition, LogicalSize, Manager, State, WebviewUrl, WebviewWindowBuilder};
use tokio::sync::Mutex;

struct AppState {
    client: Client,
    settings: Mutex<LumaQuotaSettings>,
    snapshots: Mutex<HashMap<String, ProviderQuotaSnapshot>>,
    backoff_until: Mutex<HashMap<String, Instant>>,
}

#[derive(serde::Serialize, Clone)]
#[serde(rename_all = "camelCase")]
struct FullStatePayload {
    settings: LumaQuotaSettings,
    snapshots: HashMap<String, ProviderQuotaSnapshot>,
}

async fn emit_state(app: &AppHandle, state: &AppState) {
    let payload = FullStatePayload {
        settings: state.settings.lock().await.clone(),
        snapshots: state.snapshots.lock().await.clone(),
    };
    let _ = app.emit("lumaquota://state", payload);
}

#[tauri::command]
async fn get_state(state: State<'_, Arc<AppState>>) -> Result<FullStatePayload, String> {
    Ok(FullStatePayload {
        settings: state.settings.lock().await.clone(),
        snapshots: state.snapshots.lock().await.clone(),
    })
}

#[tauri::command]
async fn save_app_settings(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    mut settings: LumaQuotaSettings,
) -> Result<FullStatePayload, String> {
    settings.max_concentric_rings = settings.max_concentric_rings.clamp(1, 4);
    save_settings(&settings);
    let always_on_top = settings.always_on_top;
    *state.settings.lock().await = settings;

    if let Some(win) = app.get_webview_window("widget") {
        let _ = win.set_always_on_top(always_on_top);
    }

    emit_state(&app, &state).await;
    Ok(FullStatePayload {
        settings: state.settings.lock().await.clone(),
        snapshots: state.snapshots.lock().await.clone(),
    })
}

#[tauri::command]
async fn refresh_all(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    force: bool,
) -> Result<FullStatePayload, String> {
    run_refresh(&app, &state, None, force).await;
    Ok(FullStatePayload {
        settings: state.settings.lock().await.clone(),
        snapshots: state.snapshots.lock().await.clone(),
    })
}

#[tauri::command]
async fn refresh_provider(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    id: String,
) -> Result<FullStatePayload, String> {
    run_refresh(&app, &state, Some(id), true).await;
    Ok(FullStatePayload {
        settings: state.settings.lock().await.clone(),
        snapshots: state.snapshots.lock().await.clone(),
    })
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
        let _ = win.set_size(LogicalSize::new(width.max(16.0), height.max(48.0)));
        let _ = win.set_position(LogicalPosition::new(x, y));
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
        .inner_size(620.0, 560.0)
        .resizable(false)
        .center()
        .build();
}

async fn run_refresh(
    app: &AppHandle,
    state: &Arc<AppState>,
    only_id: Option<String>,
    force: bool,
) {
    let configs = {
        let settings = state.settings.lock().await;
        let backoff = state.backoff_until.lock().await;
        let now = Instant::now();
        settings
            .providers
            .iter()
            .filter(|c| c.is_enabled)
            .filter(|c| only_id.as_ref().map(|t| t == &c.id).unwrap_or(true))
            .filter(|c| force || backoff.get(&c.id).map(|u| now >= *u).unwrap_or(true))
            .cloned()
            .collect::<Vec<_>>()
    };

    if configs.is_empty() {
        return;
    }

    let mut handles = Vec::new();
    for cfg in configs {
        let client = state.client.clone();
        handles.push(tokio::spawn(async move {
            let snap = providers::fetch_provider(&client, &cfg).await;
            (cfg.id, snap)
        }));
    }

    for h in handles {
        if let Ok((id, snap)) = h.await {
            if snap.is_rate_limited {
                state
                    .backoff_until
                    .lock()
                    .await
                    .insert(id.clone(), Instant::now() + Duration::from_secs(300));
            } else {
                state.backoff_until.lock().await.remove(&id);
            }

            let mut map = state.snapshots.lock().await;
            // Preserve last good ring values on transient error / 429
            if snap.status == "error" {
                if let Some(prev) = map.get(&id) {
                    if prev.status == "ready" {
                        let mut preserved = prev.clone();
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
        &[&toggle, &dock_right, &dock_left, &sep1, &refresh, &settings, &sep2, &quit],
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
    let state = Arc::new(AppState {
        client,
        settings: Mutex::new(initial_settings),
        snapshots: Mutex::new(HashMap::new()),
        backoff_until: Mutex::new(HashMap::new()),
    });

    tauri::Builder::default()
        .manage(state.clone())
        .setup(move |app| {
            setup_tray(app.handle())?;

            let app_handle = app.handle().clone();
            let bg_state = state.clone();
            tauri::async_runtime::spawn(async move {
                run_refresh(&app_handle, &bg_state, None, true).await;
                let mut interval = tokio::time::interval(Duration::from_secs(30));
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
            set_widget_bounds,
            open_settings_window,
            trigger_test_alert,
            snap_preset,
            quit_app
        ])
        .run(tauri::generate_context!())
        .expect("error while running LumaQuota");
}
