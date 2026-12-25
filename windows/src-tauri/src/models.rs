use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs;
use std::path::PathBuf;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum ProviderKind {
    Antigravity,
    Claude,
    Codex,
    OpencodeGo,
    Custom,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum DockedEdge {
    None,
    Left,
    Right,
}

impl Default for DockedEdge {
    fn default() -> Self {
        Self::None
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderConfig {
    pub id: String,
    pub kind: ProviderKind,
    pub name: String,
    pub short_code: String,
    pub glyph: String,
    pub theme_color: String,
    #[serde(default = "default_true")]
    pub is_enabled: bool,
    #[serde(default = "default_true")]
    pub show_in_rings: bool,
    #[serde(default = "default_refresh")]
    pub refresh_seconds: u64,
    #[serde(default)]
    pub manual_token: String,
    #[serde(default)]
    pub custom_command: String,
}

fn default_true() -> bool {
    true
}
fn default_refresh() -> u64 {
    120
}
fn default_max_rings() -> usize {
    4
}
fn default_threshold() -> u32 {
    20
}

impl ProviderConfig {
    pub fn defaults() -> Vec<Self> {
        vec![
            Self {
                id: "antigravity".into(),
                kind: ProviderKind::Antigravity,
                name: "Antigravity".into(),
                short_code: "AGY".into(),
                glyph: "✦".into(),
                theme_color: "auroraCyan".into(),
                is_enabled: true,
                show_in_rings: true,
                refresh_seconds: 30,
                manual_token: String::new(),
                custom_command: String::new(),
            },
            Self {
                id: "claude".into(),
                kind: ProviderKind::Claude,
                name: "Claude".into(),
                short_code: "CLD".into(),
                glyph: "✳".into(),
                theme_color: "terracottaOrange".into(),
                is_enabled: true,
                show_in_rings: true,
                refresh_seconds: 180,
                manual_token: String::new(),
                custom_command: String::new(),
            },
            Self {
                id: "codex".into(),
                kind: ProviderKind::Codex,
                name: "GPT / Codex".into(),
                short_code: "GPT".into(),
                glyph: "G".into(),
                theme_color: "pearlWhite".into(),
                is_enabled: true,
                show_in_rings: true,
                refresh_seconds: 180,
                manual_token: String::new(),
                custom_command: String::new(),
            },
            Self {
                id: "opencode-go".into(),
                kind: ProviderKind::OpencodeGo,
                name: "OpenCode Go".into(),
                short_code: "OCG".into(),
                glyph: "O".into(),
                theme_color: "electricIndigo".into(),
                is_enabled: true,
                show_in_rings: true,
                refresh_seconds: 120,
                manual_token: String::new(),
                custom_command: String::new(),
            },
        ]
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LumaQuotaSettings {
    #[serde(default = "ProviderConfig::defaults")]
    pub providers: Vec<ProviderConfig>,
    #[serde(default = "default_max_rings")]
    pub max_concentric_rings: usize,
    #[serde(default = "default_true")]
    pub edge_auto_hide_enabled: bool,
    #[serde(default = "default_true")]
    pub hide_unconfigured_rings: bool,
    #[serde(default = "default_true")]
    pub always_on_top: bool,
    #[serde(default = "default_true")]
    pub quota_alert_enabled: bool,
    #[serde(default = "default_threshold")]
    pub weekly_alert_threshold: u32,
    #[serde(default = "default_threshold")]
    pub five_hour_alert_threshold: u32,
    #[serde(default)]
    pub anchor_x: Option<f64>,
    #[serde(default)]
    pub anchor_y: Option<f64>,
    #[serde(default = "default_true")]
    pub anchor_right: bool,
    #[serde(default = "default_true")]
    pub anchor_top: bool,
    #[serde(default)]
    pub docked_edge: DockedEdge,
}

impl Default for LumaQuotaSettings {
    fn default() -> Self {
        Self {
            providers: ProviderConfig::defaults(),
            max_concentric_rings: 4,
            edge_auto_hide_enabled: true,
            hide_unconfigured_rings: true,
            always_on_top: true,
            quota_alert_enabled: true,
            weekly_alert_threshold: 20,
            five_hour_alert_threshold: 20,
            anchor_x: None,
            anchor_y: None,
            anchor_right: true,
            anchor_top: true,
            docked_edge: DockedEdge::None,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QuotaWindowData {
    pub label: String,
    pub remaining_percent: f64,
    pub reset_iso: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderQuotaSnapshot {
    pub id: String,
    pub kind: ProviderKind,
    pub name: String,
    pub short_code: String,
    pub glyph: String,
    pub theme_color: String,
    /// "idle" | "loading" | "ready" | "notConfigured" | "error"
    pub status: String,
    pub status_message: Option<String>,
    pub five_hour: Option<QuotaWindowData>,
    pub weekly: Option<QuotaWindowData>,
    pub extra_note: Option<String>,
    pub plan_name: Option<String>,
    pub fetched_at_ms: i64,
    pub is_rate_limited: bool,
    pub is_stale: bool,
}

pub fn app_data_dir() -> PathBuf {
    let base = dirs::config_dir()
        .or_else(dirs::home_dir)
        .unwrap_or_else(|| PathBuf::from("."));
    base.join("LumaQuota")
}

pub fn load_settings() -> LumaQuotaSettings {
    let dir = app_data_dir();
    let settings_path = dir.join("settings.json");
    let creds_path = dir.join("credentials.json");

    let mut settings: LumaQuotaSettings = fs::read_to_string(&settings_path)
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok())
        .unwrap_or_default();

    settings.max_concentric_rings = settings.max_concentric_rings.clamp(1, 4);

    let creds: HashMap<String, String> = fs::read_to_string(&creds_path)
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok())
        .unwrap_or_default();

    for p in &mut settings.providers {
        if let Some(tok) = creds.get(&p.id) {
            p.manual_token = tok.clone();
        }
    }
    settings
}

pub fn save_settings(settings: &LumaQuotaSettings) {
    let dir = app_data_dir();
    let _ = fs::create_dir_all(&dir);

    let mut creds: HashMap<String, String> = HashMap::new();
    let mut sanitized = settings.clone();
    sanitized.max_concentric_rings = sanitized.max_concentric_rings.clamp(1, 4);

    for p in &mut sanitized.providers {
        let tok = p.manual_token.trim().to_string();
        if !tok.is_empty() {
            creds.insert(p.id.clone(), tok);
        }
        p.manual_token.clear();
    }

    if let Ok(json) = serde_json::to_string_pretty(&sanitized) {
        let _ = fs::write(dir.join("settings.json"), json);
    }

    let creds_path = dir.join("credentials.json");
    if creds.is_empty() {
        let _ = fs::remove_file(creds_path);
    } else if let Ok(json) = serde_json::to_string(&creds) {
        let _ = fs::write(creds_path, json);
    }
}
