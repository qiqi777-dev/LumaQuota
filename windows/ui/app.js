(() => {
  const tauri = window.__TAURI__;
  const invoke = tauri?.core?.invoke;
  const listen = tauri?.event?.listen;

  // Fixed generous transparent canvas (1:1 with macOS FloatingQuotaController — zero resize clipping or right-anchor jitter!)
  const CANVAS_W = 480;
  const CANVAS_H = 620;
  const SHADOW_MARGIN = 34;
  const EDGE_SNAP_THRESHOLD = 16;
  const EDGE_GAP = 6;

  // Harmonious 4-variant brand color families (variant 0 = classic brand color; 1..3 = sibling accounts of same platform)
  const THEME_VARIANTS = {
    auroraCyan: [
      { c1: "#28e8b5", c2: "#1fd6e0", c3: "#3db8fa", wk: "#1fd6e0", rgb: "40, 232, 181", light: false },
      { c1: "#4dc7ff", c2: "#61a3ff", c3: "#3ddbf5", wk: "#61a3ff", rgb: "77, 199, 255", light: false },
      { c1: "#1aa8ad", c2: "#38e6c2", c3: "#24f094", wk: "#38e6c2", rgb: "26, 168, 173", light: false },
      { c1: "#8fedff", c2: "#57d6fa", c3: "#70f5e0", wk: "#57d6fa", rgb: "143, 237, 255", light: false },
    ],
    terracottaOrange: [
      { c1: "#ff994d", c2: "#fa7329", c3: "#ff8a3d", wk: "#fa7329", rgb: "255, 153, 77", light: false },
      { c1: "#ffc257", c2: "#ff9433", c3: "#ffb347", wk: "#ff9433", rgb: "255, 194, 87", light: false },
      { c1: "#ff8a5c", c2: "#f5574d", c3: "#ff7861", wk: "#f5574d", rgb: "255, 138, 92", light: false },
      { c1: "#ffad85", c2: "#fa8561", c3: "#ffc28f", wk: "#fa8561", rgb: "255, 173, 133", light: false },
    ],
    pearlWhite: [
      { c1: "#fcffff", c2: "#d6e6fa", c3: "#f5faff", wk: "#d6e6fa", rgb: "226, 237, 248", light: true },
      { c1: "#c7e8ff", c2: "#9eccfa", c3: "#d6f0ff", wk: "#9eccfa", rgb: "199, 232, 255", light: true },
      { c1: "#fcedcc", c2: "#ebd9b8", c3: "#fff2d6", wk: "#ebd9b8", rgb: "252, 237, 204", light: true },
      { c1: "#e0dbff", c2: "#c2c7f5", c3: "#ebe6ff", wk: "#c2c7f5", rgb: "224, 219, 255", light: true },
    ],
    electricIndigo: [
      { c1: "#ad8fff", c2: "#7a8fff", c3: "#6bb3ff", wk: "#7a8fff", rgb: "173, 143, 255", light: false },
      { c1: "#d18fff", c2: "#ad70fa", c3: "#db9eff", wk: "#ad70fa", rgb: "209, 143, 255", light: false },
      { c1: "#85c2ff", c2: "#528afa", c3: "#66adff", wk: "#528afa", rgb: "133, 194, 255", light: false },
      { c1: "#c2b3ff", c2: "#8fa3ff", c3: "#b3ccff", wk: "#8fa3ff", rgb: "194, 179, 255", light: false },
    ],
    emeraldGreen: [
      { c1: "#29eb9e", c2: "#14c78f", c3: "#29eb9e", wk: "#14c78f", rgb: "41, 235, 158", light: false },
      { c1: "#61f585", c2: "#2ed670", c3: "#61f585", wk: "#2ed670", rgb: "97, 245, 133", light: false },
      { c1: "#14bdb8", c2: "#1fe0c7", c3: "#14bdb8", wk: "#1fe0c7", rgb: "20, 189, 184", light: false },
      { c1: "#8af5c2", c2: "#3ddba8", c3: "#8af5c2", wk: "#3ddba8", rgb: "138, 245, 194", light: false },
    ],
    rosePink: [
      { c1: "#ff6b9e", c2: "#f5427a", c3: "#ff6b9e", wk: "#f5427a", rgb: "255, 107, 158", light: false },
      { c1: "#ff8fc2", c2: "#f061a8", c3: "#ff8fc2", wk: "#f061a8", rgb: "255, 143, 194", light: false },
      { c1: "#eb3d5c", c2: "#ff6b75", c3: "#eb3d5c", wk: "#ff6b75", rgb: "235, 61, 92", light: false },
      { c1: "#eb7adb", c2: "#cc52bd", c3: "#eb7adb", wk: "#cc52bd", rgb: "235, 122, 219", light: false },
    ],
    amberGold: [
      { c1: "#ffd64d", c2: "#faa81f", c3: "#ffd64d", wk: "#faa81f", rgb: "255, 214, 77", light: false },
      { c1: "#ffeb75", c2: "#f5c733", c3: "#ffeb75", wk: "#f5c733", rgb: "255, 235, 117", light: false },
      { c1: "#f5851f", c2: "#ffb33d", c3: "#f5851f", wk: "#ffb33d", rgb: "245, 133, 31", light: false },
      { c1: "#ffdb94", c2: "#f5b357", c3: "#ffdb94", wk: "#f5b357", rgb: "255, 219, 148", light: false },
    ],
  };

  // Refined jewel-contrast palettes for Frosted Light glass (清雅云白) so pearlWhite & cyan pop cleanly!
  const LIGHT_THEME_VARIANTS = {
    auroraCyan: [
      { c1: "#10b998", c2: "#0ea5bd", c3: "#248ee0", wk: "#0ea5bd", rgb: "16, 185, 152", light: false },
      { c1: "#2596eb", c2: "#4178eb", c3: "#1eb5d8", wk: "#4178eb", rgb: "37, 150, 235", light: false },
      { c1: "#109499", c2: "#1bbd9c", c3: "#14b86a", wk: "#1bbd9c", rgb: "16, 148, 153", light: false },
      { c1: "#2caad4", c2: "#1895c7", c3: "#25b8a4", wk: "#1895c7", rgb: "44, 170, 212", light: false },
    ],
    terracottaOrange: [
      { c1: "#ec7227", c2: "#de5918", c3: "#f07c34", wk: "#de5918", rgb: "236, 114, 39", light: false },
      { c1: "#e89b1e", c2: "#e07619", c3: "#eb8f28", wk: "#e07619", rgb: "232, 155, 30", light: false },
      { c1: "#e5613e", c2: "#d94138", c3: "#eb5946", wk: "#d94138", rgb: "229, 97, 62", light: false },
      { c1: "#e88456", c2: "#de6744", c3: "#eb9460", wk: "#de6744", rgb: "232, 132, 86", light: false },
    ],
    pearlWhite: [
      { c1: "#556680", c2: "#7587a3", c3: "#475569", wk: "#64748b", rgb: "85, 102, 128", light: false },
      { c1: "#4f7ba8", c2: "#6b96c4", c3: "#416c99", wk: "#5b86b5", rgb: "79, 123, 168", light: false },
      { c1: "#85765c", c2: "#a19175", c3: "#75674f", wk: "#8f8066", rgb: "133, 118, 92", light: false },
      { c1: "#6d67a6", c2: "#8883bf", c3: "#5c5694", wk: "#7a75b3", rgb: "109, 103, 166", light: false },
    ],
    electricIndigo: [
      { c1: "#7459eb", c2: "#5a66eb", c3: "#4888eb", wk: "#5a66eb", rgb: "116, 89, 235", light: false },
      { c1: "#9b59e6", c2: "#7d49e0", c3: "#a86aeb", wk: "#7d49e0", rgb: "155, 89, 230", light: false },
      { c1: "#4a84e8", c2: "#3569e0", c3: "#3d8ee6", wk: "#3569e0", rgb: "74, 132, 232", light: false },
      { c1: "#8572e6", c2: "#6574e6", c3: "#7a95eb", wk: "#6574e6", rgb: "133, 114, 230", light: false },
    ],
    emeraldGreen: [
      { c1: "#12b578", c2: "#0d9c6e", c3: "#12b578", wk: "#0d9c6e", rgb: "18, 181, 120", light: false },
      { c1: "#29bf56", c2: "#1ca64e", c3: "#29bf56", wk: "#1ca64e", rgb: "41, 191, 86", light: false },
      { c1: "#0f9994", c2: "#15b5a0", c3: "#0f9994", wk: "#15b5a0", rgb: "15, 153, 148", light: false },
      { c1: "#24b584", c2: "#199c74", c3: "#24b584", wk: "#199c74", rgb: "36, 181, 132", light: false },
    ],
    rosePink: [
      { c1: "#e6477e", c2: "#d62d64", c3: "#e6477e", wk: "#d62d64", rgb: "230, 71, 126", light: false },
      { c1: "#e6609b", c2: "#d63e85", c3: "#e6609b", wk: "#d63e85", rgb: "230, 96, 155", light: false },
      { c1: "#d62b4b", c2: "#e64b56", c3: "#d62b4b", wk: "#e64b56", rgb: "214, 43, 75", light: false },
      { c1: "#c752b8", c2: "#ab389e", c3: "#c752b8", wk: "#ab389e", rgb: "199, 82, 184", light: false },
    ],
    amberGold: [
      { c1: "#e09d0e", c2: "#cf7d0a", c3: "#e09d0e", wk: "#cf7d0a", rgb: "224, 157, 14", light: false },
      { c1: "#d6a915", c2: "#c79410", c3: "#d6a915", wk: "#c79410", rgb: "214, 169, 21", light: false },
      { c1: "#db6d12", c2: "#e08716", c3: "#db6d12", wk: "#e08716", rgb: "219, 109, 18", light: false },
      { c1: "#d69b3a", c2: "#c78328", c3: "#d69b3a", wk: "#c78328", rgb: "214, 155, 58", light: false },
    ],
  };

  const lightSchemeMedia = window.matchMedia ? window.matchMedia("(prefers-color-scheme: light)") : null;

  const state = {
    settings: null,
    snapshots: {},
    cachedIds: new Set(),
    mode: "orb", // "sliver" | "orb" | "expanded"
    hoverTarget: null,
    activeDrawer: null,
    lastDrawerMode: "",
    isHoverOrb: false,
    isHoverDrawer: false,
    isContextMenuOpen: false,
    isSortingExpanded: false,
    slotHint: null,
    slotHintTimer: null,
    unackAlertKeys: new Set(),
    ackAlertKeys: new Set(),
    previewAlertIds: new Set(),
    peekTimer: null,
    retractTimer: null,
    drawerTimer: null,
    ackTimer: null,
    dragging: false,
    boundsQueue: Promise.resolve(),
    lastOrbKey: "",
    lastSliverKey: "",
    lastCenterKey: "",
    lastHitKey: "",
    measuredExpandedH: 240,
    monitor: {
      x: 0,
      y: 0,
      width: screen.availWidth || 1920,
      height: screen.availHeight || 1040,
      fullX: 0,
      fullY: 0,
      fullWidth: screen.width || 1920,
      fullHeight: screen.height || 1080,
      scaleFactor: window.devicePixelRatio || 1,
    },
    mouseRafPending: false,
    lastMouseEvent: null,
  };

  const stageEl = document.getElementById("stage");
  const wrapEl = document.getElementById("shell-hover-wrap");
  const bridgeLeftEl = document.getElementById("bridge-left");
  const bridgeRightEl = document.getElementById("bridge-right");
  const shellEl = document.getElementById("shell");
  const drawerEl = document.getElementById("drawer");
  const sliverEl = document.getElementById("sliver-layer");
  const orbEl = document.getElementById("orb-layer");
  const expandedEl = document.getElementById("expanded-layer");

  // Pixel-snapped 1:1 SVG vector icons (Apple SF Symbols proportions — razor-sharp at 96/144/192 DPI!)
  const ICON_SVG = {
    refresh: `<svg width="14" height="14" viewBox="0 0 14 14" fill="none" stroke="currentColor" stroke-width="1.45" stroke-linecap="round" stroke-linejoin="round"><path d="M11.6 7a4.6 4.6 0 1 1-1.2-3.1"/><polyline points="11.6 2.1 11.6 4.9 8.8 4.9"/></svg>`,
    refreshSm: `<svg width="11" height="11" viewBox="0 0 14 14" fill="none" stroke="currentColor" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round"><path d="M11.6 7a4.6 4.6 0 1 1-1.2-3.1"/><polyline points="11.6 2.1 11.6 4.9 8.8 4.9"/></svg>`,
    settings: `<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.95" stroke-linecap="round" stroke-linejoin="round"><path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/></svg>`,
    orb: `<svg width="14" height="14" viewBox="0 0 14 14" fill="none" stroke="currentColor" stroke-width="1.4"><circle cx="7" cy="7" r="5.1"/><circle cx="7" cy="7" r="2.1"/></svg>`,
    ringPin: `<svg width="12" height="12" viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.35"><circle cx="6" cy="6" r="4.4"/><circle cx="6" cy="6" r="1.75"/></svg>`,
    ringUnpin: `<svg width="12" height="12" viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.35"><circle cx="6" cy="6" r="4.4"/></svg>`,
    sort: `<svg width="14" height="14" viewBox="0 0 14 14" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"><path d="M4.7 3v8M2.7 5l2-2 2 2M9.3 11V3M7.3 9l2 2 2-2"/></svg>`,
    expand: `<svg width="10" height="10" viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><polyline points="7.2 2 10 2 10 4.8"/><polyline points="4.8 10 2 10 2 7.2"/><line x1="10" y1="2" x2="6.8" y2="5.2"/><line x1="2" y1="10" x2="5.2" y2="6.8"/></svg>`,
    up: `<svg width="10" height="10" viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><polyline points="3 7.5 6 4.5 9 7.5"/></svg>`,
    down: `<svg width="10" height="10" viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><polyline points="3 4.5 6 7.5 9 4.5"/></svg>`,
  };

  function escHtml(str) {
    return String(str ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function effectiveUIScale() {
    const mode = state.settings?.uiScaleMode || "auto";
    if (mode === "standard") return 1.0;
    if (mode === "comfortable") return 1.12;
    if (mode === "large") return 1.25;
    // Auto resolution & DPI adaptation (1:1 with macOS QuotaStore.recommendedAutoScale)
    const w = state.monitor.width || 1920;
    const h = state.monitor.height || 1040;
    const scale = state.monitor.scaleFactor || window.devicePixelRatio || 1;
    if (w >= 3200 && h >= 1700) return 1.18;
    if (w >= 2400 && h >= 1300) return 1.10;
    if (scale <= 1.15 && h >= 860) return 1.06;
    return 1.0;
  }

  function snapPixel(val, scale) {
    const s = Math.max(1, scale || state.monitor.scaleFactor || 1);
    return Math.round(val * s) / s;
  }

  function ringCap() {
    return Math.max(1, Math.min(4, state.settings?.maxConcentricRings || 4));
  }

  function formatReset(iso) {
    if (!iso) return "";
    const ms = Date.parse(iso) - Date.now();
    if (!Number.isFinite(ms)) return "";
    if (ms <= 0) return "即将重置";
    const mins = Math.floor(ms / 60000);
    const d = Math.floor(mins / 1440);
    const h = Math.floor((mins % 1440) / 60);
    const m = mins % 60;
    if (d >= 1) return `${d}d${h}h`;
    if (h >= 1) return `${h}h${m}m`;
    if (m >= 1) return `${m}m`;
    return "<1m";
  }

  function formatUpdatedAgo(cards) {
    let latest = 0;
    for (const c of cards) {
      if (c.fetchedAtMs && c.fetchedAtMs > latest) latest = c.fetchedAtMs;
    }
    if (!latest) return "等待同步";
    const secs = Math.max(0, Math.floor((Date.now() - latest) / 1000));
    if (secs < 10) return "刚刚更新";
    if (secs < 60) return `${secs}秒前`;
    return `${Math.floor(secs / 60)}分钟前`;
  }

  function shortStatusLabel(status) {
    switch (status) {
      case "idle": return "待机";
      case "loading": return "同步中";
      case "ready": return "正常";
      case "notConfigured": return "未登录";
      case "error": return "异常";
      default: return "--";
    }
  }

  function displayName(snap) {
    const alias = (snap.accountAlias || "").trim();
    return alias ? `${snap.name} · ${alias}` : snap.name;
  }

  function displayAccountHint(snap) {
    const alias = (snap.accountAlias || "").trim().toLowerCase();
    const label = (snap.accountLabel || "").trim();
    if (label && label.toLowerCase() !== alias) return label;
    return "";
  }

  function snapshotForConfig(p) {
    return state.snapshots[p.id] || {
      id: p.id, kind: p.kind, name: p.name, shortCode: p.shortCode,
      glyph: p.glyph, themeColor: p.themeColor, status: "loading",
      statusMessage: "同步中…", fiveHour: null, weekly: null,
      extraNote: null, planName: null, accountLabel: p.accountId?.includes("@") ? p.accountId : null,
      accountAlias: p.accountAlias || null, fetchedAtMs: Date.now(), isStale: false
    };
  }

  function activeCards() {
    if (!state.settings) return [];
    return state.settings.providers.filter((p) => p.isEnabled).map(snapshotForConfig);
  }

  function visibleRings() {
    if (!state.settings) return [];
    const cap = ringCap();
    const list = state.settings.providers
      .filter((p) => p.isEnabled && p.showInRings)
      .map(snapshotForConfig);
    if (state.settings.hideUnconfiguredRings) {
      const filtered = list.filter((s) =>
        (s.status !== "notConfigured" && s.status !== "idle") || state.cachedIds.has(s.id)
      );
      if (filtered.length > 0) return filtered.slice(0, cap);
    }
    return list.slice(0, cap);
  }

  function sameKindOrdinal(snap, list) {
    const siblings = list.filter((x) => x.kind === snap.kind);
    if (siblings.length < 2) return null;
    const idx = siblings.findIndex((x) => x.id === snap.id);
    return idx >= 0 ? idx + 1 : null;
  }

  function compactRingCode(snap, list) {
    const ord = sameKindOrdinal(snap, list);
    if (!ord) return snap.shortCode;
    const alias = (snap.accountAlias || "").trim();
    if (alias) {
      const ch = [...alias][0];
      if (/^[\x00-\x7F]$/.test(ch)) {
        return `${snap.shortCode}·${alias.slice(0, 2).toUpperCase()}`;
      }
      return `${snap.shortCode}${ch}`;
    }
    return `${snap.shortCode}·${ord}`;
  }

  function effectiveGlassTheme() {
    const mode = state.settings?.glassTheme || "auto";
    if (mode === "frostedLight") return "light";
    if (mode === "softMist") return "mist";
    if (mode === "obsidianDark") return "dark";
    return lightSchemeMedia?.matches ? "light" : "mist";
  }

  function isLightGlass() {
    return effectiveGlassTheme() === "light";
  }

  function resolvedPalette(snap) {
    const table = isLightGlass() ? LIGHT_THEME_VARIANTS : THEME_VARIANTS;
    const baseVariants = table[snap.themeColor] || table.auroraCyan;
    const rings = visibleRings();
    const inRings = rings.some((r) => r.id === snap.id);
    const pool = inRings ? rings : activeCards();
    const sameGroup = pool.filter((x) => x.kind === snap.kind && x.themeColor === snap.themeColor);
    const variantIdx = sameGroup.length >= 2
      ? Math.max(0, sameGroup.findIndex((x) => x.id === snap.id)) % 4
      : 0;
    return { ...baseVariants[variantIdx], styleVariant: variantIdx };
  }

  function orbDiameter(ringCount) {
    const c = Math.max(1, Math.min(4, ringCount));
    const base = c === 1 ? 88 : c === 2 ? 94 : c === 3 ? 104 : 114;
    // Always even integer so cx = diameter / 2 lands on an exact physical pixel!
    return Math.round((base * effectiveUIScale()) / 2) * 2;
  }

  function sliverHeight(ringCount) {
    const c = Math.max(1, Math.min(4, ringCount));
    const base = c === 1 ? 56 : c === 2 ? 64 : c === 3 ? 70 : 76;
    return Math.round(base * effectiveUIScale());
  }

  function isLowDpiMonitor() {
    const scale = state.monitor.scaleFactor || window.devicePixelRatio || 1;
    return scale <= 1.25;
  }

  function applyTypographyVars() {
    const uiS = effectiveUIScale();
    const low = isLowDpiMonitor();
    const root = document.documentElement.style;
    root.setProperty("--ui-scale", String(uiS));
    // Exact integer px font sizes with 12px CJK legibility floor on 1x (96 DPI) Windows screens!
    root.setProperty("--fs-exp-title", `${Math.round(Math.max(low ? 15 : 14, 14 * uiS))}px`);
    root.setProperty("--fs-exp-sub", `${Math.round(Math.max(low ? 12 : 10, 10.5 * uiS))}px`);
    root.setProperty("--fs-card-name", `${Math.round(Math.max(low ? 13 : 12, 12.5 * uiS))}px`);
    root.setProperty("--fs-bar-label", `${Math.round(Math.max(low ? 12 : 10, 10.5 * uiS))}px`);
    root.setProperty("--fs-bar-pct", `${Math.round(Math.max(low ? 12 : 11, 11.5 * uiS))}px`);
    root.setProperty("--fs-bar-reset", `${Math.round(Math.max(low ? 12 : 10, 10.5 * uiS))}px`);
    root.setProperty("--fs-meta", `${Math.round(Math.max(low ? 12 : 10, 10.5 * uiS))}px`);
    root.setProperty("--fs-badge", `${Math.round(Math.max(low ? 11 : 10, 10 * uiS))}px`);
    root.setProperty("--fs-drawer-title", `${Math.round(Math.max(low ? 13 : 12, 12 * uiS))}px`);
    root.setProperty("--fs-drawer-big", `${Math.round(Math.max(18, 17.5 * uiS))}px`);
    root.setProperty("--fs-drawer-sub", `${Math.round(Math.max(low ? 12 : 11, 11 * uiS))}px`);
    root.setProperty("--fs-drawer-row", `${Math.round(Math.max(low ? 12 : 10, 10.5 * uiS))}px`);
  }

  function expandedCardWidth() {
    const base = isLowDpiMonitor() ? 332 : 316;
    return Math.round(base * Math.min(1.18, effectiveUIScale()));
  }

  function maxExpandedCardHeight() {
    const monH = state.monitor.height || 1040;
    return Math.max(220, Math.min(540, Math.floor(monH - 48)));
  }

  function currentEdgeGap() {
    const s = state.settings;
    if (!s || !s.edgeAutoHideEnabled || s.dockedEdge === "none" || state.mode === "sliver") {
      return { left: 0, right: 0 };
    }
    return {
      left: s.dockedEdge === "left" ? EDGE_GAP : 0,
      right: s.dockedEdge === "right" ? EDGE_GAP : 0,
    };
  }

  function currentShellSize() {
    const rings = visibleRings();
    const d = orbDiameter(rings.length);
    if (state.mode === "sliver") {
      return { w: 14, h: sliverHeight(rings.length) };
    }
    if (state.mode === "expanded") {
      return { w: expandedCardWidth(), h: Math.max(120, Math.min(maxExpandedCardHeight(), state.measuredExpandedH)) };
    }
    return { w: d, h: d };
  }

  function computeDrawerMetrics(rings, diameter) {
    const uiS = Math.min(1.18, effectiveUIScale());
    const low = isLowDpiMonitor();
    const hasLongCode = rings.some((r) => compactRingCode(r, rings).length > 3);
    const isOverview = state.activeDrawer?.type === "center";
    const baseOverviewW = low ? (hasLongCode ? 196 : 186) : (hasLongCode ? 174 : 164);
    const baseSingleW = low ? 176 : 158;
    const visW = Math.round((isOverview ? baseOverviewW : baseSingleW) * uiS);
    const tuck = 22;
    const totalW = visW + tuck;
    const h = Math.min(
      Math.max(Math.round((low ? 84 : 74) * uiS), diameter - 4),
      Math.round((isOverview ? (38 + Math.max(2, rings.length) * (low ? 20 : 18.5)) : (low ? 92 : 88)) * uiS)
    );
    return { visW, tuck, totalW, h };
  }

  function alertFlags(snap) {
    const s = state.settings;
    if (!s || !s.quotaAlertEnabled || snap.status !== "ready") return { fh: false, wk: false };
    const fh = s.fiveHourAlertThreshold > 0 && snap.fiveHour && snap.fiveHour.remainingPercent <= s.fiveHourAlertThreshold;
    const wk = s.weeklyAlertThreshold > 0 && snap.weekly && snap.weekly.remainingPercent <= s.weeklyAlertThreshold;
    return { fh: !!fh, wk: !!wk };
  }

  function isFlashing(id) {
    if (state.previewAlertIds.has(id)) return true;
    for (const k of state.unackAlertKeys) {
      if (k.startsWith(id + ":")) return true;
    }
    return false;
  }

  function hasAnyAlert() {
    return state.unackAlertKeys.size > 0 || state.previewAlertIds.size > 0;
  }

  // Strictly monitor ONLY the currently displayed <=4 ring accounts!
  function evaluateAlerts(resetAck = false) {
    if (resetAck) state.ackAlertKeys.clear();
    if (!state.settings?.quotaAlertEnabled) {
      state.unackAlertKeys.clear();
      state.ackAlertKeys.clear();
      state.previewAlertIds.clear();
      return;
    }
    const monitored = visibleRings();
    const monitoredSet = new Set(monitored.map((c) => c.id));
    for (const id of [...state.previewAlertIds]) {
      if (!monitoredSet.has(id)) state.previewAlertIds.delete(id);
    }
    const low = new Set();
    for (const snap of monitored) {
      const f = alertFlags(snap);
      if (f.fh) low.add(`${snap.id}:5h`);
      if (f.wk) low.add(`${snap.id}:wk`);
    }
    for (const k of [...state.ackAlertKeys]) {
      if (!low.has(k)) state.ackAlertKeys.delete(k);
    }
    state.unackAlertKeys = new Set([...low].filter((k) => !state.ackAlertKeys.has(k)));
  }

  function acknowledgeAll() {
    if (!hasAnyAlert()) return;
    for (const k of state.unackAlertKeys) state.ackAlertKeys.add(k);
    state.unackAlertKeys.clear();
    state.previewAlertIds.clear();
    render();
  }

  function acknowledgeProvider(id) {
    let changed = state.previewAlertIds.delete(id);
    for (const k of [...state.unackAlertKeys]) {
      if (k.startsWith(id + ":")) {
        state.unackAlertKeys.delete(k);
        state.ackAlertKeys.add(k);
        changed = true;
      }
    }
    if (changed) render();
  }

  function showSlotHint(msg) {
    state.slotHint = msg;
    clearTimeout(state.slotHintTimer);
    state.slotHintTimer = setTimeout(() => {
      state.slotHint = null;
      if (state.mode === "expanded") renderExpanded();
    }, 2600);
    renderExpanded();
  }

  async function toggleRingPin(id) {
    if (!state.settings || !invoke) return;
    const next = structuredClone(state.settings);
    const target = next.providers.find((p) => p.id === id);
    if (!target) return;

    const visibleIds = new Set(visibleRings().map((r) => r.id));
    const isShownOnRing = target.isEnabled && target.showInRings && visibleIds.has(id);

    if (isShownOnRing) {
      target.showInRings = false;
      state.slotHint = null;
      state.settings = next;
      await invoke("save_app_settings", { settings: next });
      return;
    }

    if (target.isEnabled && target.showInRings && !isShownOnRing) {
      showSlotHint("该账号尚未登录（已自动隐藏空环），请先登录或关闭自动隐藏");
      return;
    }

    const cap = ringCap();
    if (visibleIds.size >= cap) {
      showSlotHint(`已满 ${cap} 环，请先取消一个已展示的环`);
      return;
    }

    const hiddenUnconf = next.providers.filter((p) => p.isEnabled && p.showInRings && !visibleIds.has(p.id));
    let pinnedCount = next.providers.filter((p) => p.isEnabled && p.showInRings).length;
    let toRelease = Math.max(0, pinnedCount - (cap - 1));
    for (const h of hiddenUnconf) {
      if (toRelease <= 0) break;
      h.showInRings = false;
      toRelease -= 1;
    }
    target.isEnabled = true;
    target.showInRings = true;
    state.slotHint = null;
    state.settings = next;
    await invoke("save_app_settings", { settings: next });
  }

  async function moveInDisplayGroup(id, dir, pinnedGroup) {
    if (!state.settings || !invoke) return;
    const rings = visibleRings();
    const ringSet = new Set(rings.map((r) => r.id));
    const groupIds = pinnedGroup
      ? rings.map((r) => r.id)
      : activeCards().filter((c) => !ringSet.has(c.id)).map((c) => c.id);
    const pos = groupIds.indexOf(id);
    const targetPos = pos + dir;
    if (pos < 0 || targetPos < 0 || targetPos >= groupIds.length) return;
    const neighborId = groupIds[targetPos];

    const next = structuredClone(state.settings);
    const i = next.providers.findIndex((p) => p.id === id);
    const j = next.providers.findIndex((p) => p.id === neighborId);
    if (i < 0 || j < 0) return;
    [next.providers[i], next.providers[j]] = [next.providers[j], next.providers[i]];
    state.settings = next;
    await invoke("save_app_settings", { settings: next });
  }

  // MARK: - Analytical Click-Through Hit Regions (Synced to Native Win32 Cursor Loop)

  function syncHitRegions() {
    if (!invoke || !state.settings) return;
    const s = state.settings;
    const rings = visibleRings();
    const { w, h } = currentShellSize();
    const gap = currentEdgeGap();

    const innerMinX = SHADOW_MARGIN;
    const innerMaxX = CANVAS_W - SHADOW_MARGIN;
    const innerMinY = SHADOW_MARGIN;
    const innerMaxY = CANVAS_H - SHADOW_MARGIN;

    const totalWrapW = w + gap.left + gap.right;
    const wrapLeft = s.anchorRight ? (innerMaxX - totalWrapW) : innerMinX;
    const shellLeft = wrapLeft + gap.left;
    const shellTop = s.anchorTop ? innerMinY : (innerMaxY - h);

    const regions = [];

    if (state.mode === "orb") {
      const r = w / 2;
      regions.push({
        kind: "circle",
        cx: shellLeft + r,
        cy: shellTop + r,
        r: r + 3,
      });
      if (gap.right > 0) {
        regions.push({ kind: "rect", x: shellLeft + w - 2, y: shellTop, w: gap.right + 4, h });
      }
      if (gap.left > 0) {
        regions.push({ kind: "rect", x: wrapLeft - 2, y: shellTop, w: gap.left + 4, h });
      }
      if (state.activeDrawer && rings.length >= 2 && !state.dragging) {
        const dm = computeDrawerMetrics(rings, w);
        const drawerTop = shellTop + Math.round((h - dm.h) / 2);
        const dockRight = s.anchorRight !== false;
        const drawerLeft = dockRight
          ? (shellLeft - dm.visW)
          : (shellLeft + w - dm.tuck);
        regions.push({
          kind: "rect",
          x: drawerLeft - 2,
          y: drawerTop - 2,
          w: dm.totalW + 4,
          h: dm.h + 4,
        });
      }
    } else if (state.mode === "sliver") {
      regions.push({
        kind: "rect",
        x: shellLeft - 3,
        y: shellTop - 3,
        w: w + 6,
        h: h + 6,
      });
    } else {
      regions.push({
        kind: "rect",
        x: shellLeft - 2,
        y: shellTop - 2,
        w: w + 4,
        h: h + 4,
      });
      if (gap.right > 0) {
        regions.push({ kind: "rect", x: shellLeft + w - 2, y: shellTop, w: gap.right + 4, h });
      }
      if (gap.left > 0) {
        regions.push({ kind: "rect", x: wrapLeft - 2, y: shellTop, w: gap.left + 4, h });
      }
    }

    const key = JSON.stringify(regions);
    if (key === state.lastHitKey) return;
    state.lastHitKey = key;
    invoke("set_hit_regions", { regions }).catch(() => {});
  }

  // MARK: - Fixed-Canvas Pixel-Snapped Window Positioning (Zero Resize Clipping!)

  function syncWindowBounds(overrideMonitor = null) {
    state.boundsQueue = state.boundsQueue
      .then(() => syncWindowBoundsImpl(overrideMonitor))
      .catch(() => {});
    return state.boundsQueue;
  }

  async function syncWindowBoundsImpl(overrideMonitor = null) {
    if (!invoke || !state.settings || state.dragging) return;

    const s = state.settings;
    let mon = overrideMonitor;
    if (!mon) {
      try {
        mon = await invoke("get_monitor_info", {
          pointX: typeof s.anchorX === "number" ? s.anchorX : null,
          pointY: typeof s.anchorY === "number" ? s.anchorY : null,
        });
      } catch (_) {
        mon = state.monitor;
      }
    }
    if (mon) {
      state.monitor = mon;
    }
    const scale = state.monitor.scaleFactor || window.devicePixelRatio || 1;
    const monX = state.monitor.x;
    const monY = state.monitor.y;
    const monW = state.monitor.width;
    const monH = state.monitor.height;

    const uiS = effectiveUIScale();
    document.documentElement.style.setProperty("--ui-scale", String(uiS));

    const rings = visibleRings();
    const d = orbDiameter(rings.length);

    let ax = typeof s.anchorX === "number" ? s.anchorX : (monX + monW - 24);
    let ay = typeof s.anchorY === "number" ? s.anchorY : (monY + 120);

    // Validate & clamp anchor onto nearest connected display's taskbar-excluded work area
    if (s.edgeAutoHideEnabled && s.dockedEdge === "right") {
      ax = monX + monW;
    } else if (s.edgeAutoHideEnabled && s.dockedEdge === "left") {
      ax = monX;
    } else {
      const minAx = s.anchorRight ? (monX + d + 6) : (monX + 6);
      const maxAx = s.anchorRight ? (monX + monW - 6) : (monX + monW - d - 6);
      ax = Math.max(minAx, Math.min(maxAx, ax));
    }
    const minAy = s.anchorTop ? (monY + 6) : (monY + d + 6);
    const maxAy = s.anchorTop ? (monY + monH - d - 6) : (monY + monH - 6);
    ay = Math.max(minAy, Math.min(maxAy, ay));

    let originX = s.anchorRight ? (ax - (CANVAS_W - SHADOW_MARGIN)) : (ax - SHADOW_MARGIN);
    let originY = s.anchorTop ? (ay - SHADOW_MARGIN) : (ay - (CANVAS_H - SHADOW_MARGIN));

    // Temporary minimum nudge ONLY when expanded card overflows monitor work area (never mutates persisted anchor!)
    if (state.mode === "expanded") {
      const { w: cardW, h: cardH } = currentShellSize();
      const gap = currentEdgeGap();
      const innerMinX = originX + SHADOW_MARGIN;
      const innerMaxX = originX + CANVAS_W - SHADOW_MARGIN;
      const innerMinY = originY + SHADOW_MARGIN;
      const innerMaxY = originY + CANVAS_H - SHADOW_MARGIN;

      const cardMinX = s.anchorRight ? (innerMaxX - gap.right - cardW) : (innerMinX + gap.left);
      const cardMaxX = cardMinX + cardW;
      const cardMinY = s.anchorTop ? innerMinY : (innerMaxY - cardH);
      const cardMaxY = cardMinY + cardH;

      const safeMinX = monX + 4;
      const safeMaxX = monX + monW - 4;
      const safeMinY = monY + 4;
      const safeMaxY = monY + monH - 4;

      if (cardMinX < safeMinX) originX += (safeMinX - cardMinX);
      else if (cardMaxX > safeMaxX) originX += (safeMaxX - cardMaxX);

      if (cardMinY < safeMinY) originY += (safeMinY - cardMinY);
      else if (cardMaxY > safeMaxY) originY += (safeMaxY - cardMaxY);
    }

    await invoke("set_widget_bounds", {
      x: snapPixel(originX, scale),
      y: snapPixel(originY, scale),
      width: CANVAS_W,
      height: CANVAS_H,
      scaleHint: scale,
    });
    syncHitRegions();
  }

  // MARK: - Persistent-DOM 120Hz+ SVG Concentric Rings Renderer (Zero innerHTML Thrash & Zero 0% Dot!)

  function renderOrb(rings, diameter) {
    const count = rings.length;
    const uiS = effectiveUIScale();
    const focusedId = state.activeDrawer?.type === "ring" ? state.activeDrawer.id : null;

    if (count === 0) {
      state.lastOrbKey = "empty";
      state.lastCenterKey = "";
      orbEl.innerHTML = `<div class="orb-center"><div style="font-size:16px;opacity:.78">+</div><div style="font-size:11px;opacity:.75">配置平台</div></div>`;
      return;
    }

    const specs = count === 1
      ? { lw: 6.2 * uiS, gap: 0, inset: 8.0 * uiS }
      : count === 2
      ? { lw: 6.4 * uiS, gap: 3.2 * uiS, inset: 7.5 * uiS }
      : count === 3
      ? { lw: 6.2 * uiS, gap: 2.8 * uiS, inset: 7.5 * uiS }
      : { lw: 6.0 * uiS, gap: 2.6 * uiS, inset: 7.5 * uiS };

    const cx = diameter / 2;
    const cy = diameter / 2;
    const outerR = cx - specs.inset - specs.lw / 2;

    const themeKey = effectiveGlassTheme();
    const trackStroke = themeKey === "light" ? "rgba(15,23,42,0.11)" : "rgba(255,255,255,0.13)";
    const structureKey = `${themeKey}|${diameter}|${rings.map((r) => `${r.id}:${r.themeColor}:${r.status === "ready" ? 1 : 0}:${resolvedPalette(r).styleVariant}`).join(",")}`;
    const ringMetrics = rings.map((snap, idx) => ({
      id: snap.id,
      r: Math.max(12 * uiS, outerR - idx * (specs.lw + specs.gap)),
      lw: specs.lw,
      gap: specs.gap
    }));

    if (state.lastOrbKey !== structureKey) {
      state.lastOrbKey = structureKey;
      state.lastCenterKey = "";
      let defs = "";
      let ringPaths = "";

      rings.forEach((snap, idx) => {
        const { r } = ringMetrics[idx];
        const pal = resolvedPalette(snap);
        const isReady = snap.status === "ready";

        defs += `
          <linearGradient id="g-${idx}" x1="0%" y1="0%" x2="100%" y2="100%">
            <stop offset="0%" stop-color="${pal.c1}"/>
            <stop offset="55%" stop-color="${pal.c2}"/>
            <stop offset="100%" stop-color="${pal.c3}"/>
          </linearGradient>`;

        const sheenColor = pal.light ? "rgba(38,58,92,0.32)" : "rgba(255,255,255,0.28)";
        // Start arcs with opacity="0" so unready or 0% rings NEVER leave a stray 12-o'clock round linecap dot!
        ringPaths += `
          <g class="ring-group" data-ring-id="${escHtml(snap.id)}">
            <circle cx="${cx}" cy="${cy}" r="${r.toFixed(2)}" fill="none" stroke="${trackStroke}" stroke-width="${specs.lw.toFixed(2)}" ${isReady ? "" : 'stroke-dasharray="3 4"'}/>
            <circle class="ring-arc ring-wk" cx="${cx}" cy="${cy}" r="${r.toFixed(2)}" fill="none" stroke="${pal.wk}" stroke-opacity="${themeKey === "light" ? "0.30" : "0.34"}" stroke-width="${specs.lw.toFixed(2)}" stroke-linecap="round" stroke-dasharray="0 9999" opacity="0" transform="rotate(-90 ${cx} ${cy})"/>
            <circle class="ring-arc ring-fh" cx="${cx}" cy="${cy}" r="${r.toFixed(2)}" fill="none" stroke="url(#g-${idx})" stroke-width="${specs.lw.toFixed(2)}" stroke-linecap="round" stroke-dasharray="0 9999" opacity="0" transform="rotate(-90 ${cx} ${cy})"/>
            ${pal.styleVariant >= 1 ? `<circle class="ring-arc ring-sheen" cx="${cx}" cy="${cy}" r="${r.toFixed(2)}" fill="none" stroke="${sheenColor}" stroke-width="${(pal.styleVariant === 3 ? 1.15 : 0.95).toFixed(2)}" stroke-linecap="round" stroke-dasharray="0 9999" opacity="0" transform="rotate(-90 ${cx} ${cy})"/>` : ""}
            ${pal.styleVariant >= 2 ? `<circle class="ring-tip" cx="${cx}" cy="${cy}" r="${(specs.lw * 0.19).toFixed(2)}" fill="${pal.light ? "#263854" : "#ffffff"}" opacity="0"/>` : ""}
            <circle class="ring-pip" cx="${cx}" cy="${cy}" r="${(specs.lw * 0.24).toFixed(2)}" fill="${pal.light ? "#1e2736" : "#ffffff"}" opacity="0"/>
          </g>`;
      });

      const centerHtml = count === 1
        ? `<div class="orb-center"><div class="orb-brand"></div><div class="orb-pct"></div><div class="orb-wk"></div></div>`
        : `<div class="orb-center"><div class="jewel-dot"></div></div>`;

      orbEl.innerHTML = `<svg class="orb-svg" width="${diameter}" height="${diameter}" viewBox="0 0 ${diameter} ${diameter}"><defs>${defs}</defs>${ringPaths}</svg>${centerHtml}`;
    }

    // Smooth in-place GPU attribute updates (strictly hide <= 0.5% arcs to avoid stray round cap dots!)
    rings.forEach((snap, idx) => {
      const g = orbEl.querySelector(`.ring-group[data-ring-id="${CSS.escape(snap.id)}"]`);
      if (!g) return;
      const { r } = ringMetrics[idx];
      const circ = 2 * Math.PI * r;
      const pal = resolvedPalette(snap);
      const isReady = snap.status === "ready";
      const fhFrac = isReady ? Math.max(0, Math.min(1, ((snap.fiveHour?.remainingPercent ?? snap.weekly?.remainingPercent ?? 0) / 100))) : 0;
      const hasSepWk = isReady && snap.fiveHour && snap.weekly;
      const wkFrac = hasSepWk ? Math.max(0, Math.min(1, snap.weekly.remainingPercent / 100)) : 0;
      const flashing = isFlashing(snap.id);
      const showWk = hasSepWk && wkFrac > 0.005;
      const showFh = fhFrac > 0.005;

      g.classList.toggle("hovered", focusedId === snap.id);
      g.classList.toggle("dimmed", !!focusedId && focusedId !== snap.id && !flashing);
      g.classList.toggle("alert-breathing", flashing);

      const wkEl = g.querySelector(".ring-wk");
      if (wkEl) {
        wkEl.setAttribute("stroke-dasharray", showWk ? `${(circ * wkFrac).toFixed(2)} ${circ.toFixed(2)}` : `0 ${circ.toFixed(2)}`);
        wkEl.setAttribute("stroke-opacity", focusedId === snap.id ? "0.44" : "0.34");
        wkEl.setAttribute("opacity", showWk ? "1" : "0");
      }

      const fhEl = g.querySelector(".ring-fh");
      if (fhEl) {
        fhEl.setAttribute("stroke-dasharray", showFh ? `${(circ * fhFrac).toFixed(2)} ${circ.toFixed(2)}` : `0 ${circ.toFixed(2)}`);
        fhEl.setAttribute("opacity", showFh ? "1" : "0");
        const glowHex = isLightGlass() ? "44" : "88";
        fhEl.style.filter = showFh
          ? `drop-shadow(0 0 ${flashing ? 5.0 : (focusedId === snap.id ? 4.5 : 3.2)}px ${flashing ? "#ff4257" : pal.c1}${glowHex})`
          : "none";
      }

      const sheenEl = g.querySelector(".ring-sheen");
      if (sheenEl) {
        sheenEl.setAttribute("stroke-dasharray", showFh ? `${(circ * fhFrac).toFixed(2)} ${circ.toFixed(2)}` : `0 ${circ.toFixed(2)}`);
        sheenEl.setAttribute("opacity", showFh ? "1" : "0");
      }

      const tipEl = g.querySelector(".ring-tip");
      if (tipEl) {
        if (fhFrac > 0.04 && fhFrac < 0.985) {
          const rad = (fhFrac * 360 - 90) * Math.PI / 180;
          tipEl.setAttribute("cx", (cx + Math.cos(rad) * r).toFixed(2));
          tipEl.setAttribute("cy", (cy + Math.sin(rad) * r).toFixed(2));
          tipEl.setAttribute("opacity", "0.92");
        } else {
          tipEl.setAttribute("opacity", "0");
        }
      }

      const pipEl = g.querySelector(".ring-pip");
      if (pipEl) {
        if (hasSepWk && wkFrac > 0.03 && wkFrac <= fhFrac) {
          const rad = (wkFrac * 360 - 90) * Math.PI / 180;
          pipEl.setAttribute("cx", (cx + Math.cos(rad) * r).toFixed(2));
          pipEl.setAttribute("cy", (cy + Math.sin(rad) * r).toFixed(2));
          pipEl.setAttribute("opacity", "0.95");
        } else {
          pipEl.setAttribute("opacity", "0");
        }
      }
    });

    if (count === 1) {
      const only = rings[0];
      const pal = resolvedPalette(only);
      const fl = alertFlags(only);
      const flash = isFlashing(only.id);
      const fhVal = Math.round(only.fiveHour?.remainingPercent ?? only.weekly?.remainingPercent ?? 0);
      const wkVal = only.weekly ? Math.round(only.weekly.remainingPercent) : null;
      const brandEl = orbEl.querySelector(".orb-brand");
      const pctEl = orbEl.querySelector(".orb-pct");
      const wkLabelEl = orbEl.querySelector(".orb-wk");
      if (brandEl) {
        brandEl.textContent = compactRingCode(only, rings);
        brandEl.style.color = pal.c1;
      }
      if (pctEl) {
        if (only.status === "ready") {
          pctEl.textContent = `${fhVal}%`;
          pctEl.style.fontSize = "";
          pctEl.style.color = (fl.fh || (flash && !fl.wk)) ? "var(--alert-text)" : "var(--fg-primary)";
        } else {
          pctEl.textContent = shortStatusLabel(only.status);
          pctEl.style.fontSize = "11px";
          pctEl.style.color = "var(--fg-secondary)";
        }
      }
      if (wkLabelEl) {
        if (only.status === "ready" && wkVal !== null && only.fiveHour) {
          wkLabelEl.textContent = `周${wkVal}%`;
          wkLabelEl.style.color = fl.wk ? "var(--alert-text)" : pal.wk;
          wkLabelEl.style.display = "";
        } else if (only.status === "ready" && only.fiveHour) {
          wkLabelEl.textContent = only.fiveHour.label;
          wkLabelEl.style.color = "var(--fg-secondary)";
          wkLabelEl.style.display = "";
        } else {
          wkLabelEl.style.display = "none";
        }
      }
    } else {
      const centerEl = orbEl.querySelector(".orb-center");
      if (centerEl) {
        renderMultiRingCenter(centerEl, rings, ringMetrics, specs, focusedId);
      }
    }

    orbEl._metrics = { cx, cy, ringMetrics, innerR: ringMetrics[ringMetrics.length - 1].r - specs.lw / 2, diameter };
  }

  function renderMultiRingCenter(centerEl, rings, ringMetrics, specs, focusedId) {
    const innerR = Math.max(11, ringMetrics[ringMetrics.length - 1].r - specs.lw / 2);
    const hole = innerR * 2;
    const spacious = hole >= 42;
    const mode = state.settings?.orbCenterDisplayMode || "lowestQuota";
    const isCenterHover = state.activeDrawer?.type === "center";
    const hoveredSnap = focusedId ? rings.find((r) => r.id === focusedId) : null;

    let html = "";
    if (isCenterHover) {
      const sz = Math.min(24, Math.round(innerR * 1.45));
      html = `<div style="width:${sz}px;height:${sz}px;border-radius:50%;background:var(--center-hover-bg);display:flex;align-items:center;justify-content:center;font-size:10px;color:var(--fg-primary)">⊞</div>`;
    } else {
      const ready = rings.filter((r) => r.status === "ready");
      const lowest = ready.reduce((best, r) => {
        const p = r.fiveHour?.remainingPercent ?? r.weekly?.remainingPercent ?? 100;
        const bp = best ? (best.fiveHour?.remainingPercent ?? best.weekly?.remainingPercent ?? 100) : 101;
        return p < bp ? r : best;
      }, null) || rings[0];

      const buildQuotaHtml = (target) => {
        const pal = resolvedPalette(target);
        const fl = alertFlags(target);
        const flash = isFlashing(target.id);
        const val = target.status === "ready" ? `${Math.round(target.fiveHour?.remainingPercent ?? target.weekly?.remainingPercent ?? 0)}%` : "--";
        const code = compactRingCode(target, rings);
        const rst = formatReset(target.fiveHour?.resetIso || target.weekly?.resetIso);
        const sub = hoveredSnap ? (rst || "当前") : (rst || "最低");
        const glowRgb = flash ? "255, 66, 87" : pal.rgb;
        const glowAlpha = isLightGlass() ? (hoveredSnap ? 0.12 : 0.06) : (hoveredSnap ? 0.18 : 0.09);
        const pctSize = spacious ? "13px" : (hole >= 36 ? "11px" : "10px");
        const holePx = Math.round(hole);
        return `<div class="orb-center-multi" style="width:${holePx}px;height:${holePx}px;background:radial-gradient(circle, rgba(${glowRgb},${glowAlpha}) 0%, transparent 72%)">
          ${hole >= 35 ? `<div class="orb-center-code" style="color:${pal.c1}">${escHtml(code)}</div>` : ""}
          <div class="orb-center-val ${flash ? "breathing" : ""}" style="font-size:${pctSize};color:${flash || fl.fh || fl.wk ? "var(--alert-text)" : "var(--fg-primary)"}">${val}</div>
          ${spacious ? `<div class="orb-center-sub">${escHtml(sub)}</div>` : ""}
        </div>`;
      };

      if (mode === "minimalDot") {
        const alertAny = hasAnyAlert();
        const belowAny = rings.some((r) => { const f = alertFlags(r); return f.fh || f.wk; });
        const hovPal = hoveredSnap ? resolvedPalette(hoveredSnap) : null;
        html = `<div class="jewel-dot ${alertAny || belowAny ? "alert" : ""} ${alertAny ? "breathing" : ""}" style="${!alertAny && !belowAny && hovPal ? `background:${hovPal.c1};width:5px;height:5px;box-shadow:0 0 6px ${hovPal.c1}` : ""}"></div>`;
      } else if (mode === "brandBadge") {
        const holePx = Math.round(hole);
        if (hoveredSnap) {
          const pal = resolvedPalette(hoveredSnap);
          html = `<div class="orb-center-multi" style="width:${holePx}px;height:${holePx}px;background:radial-gradient(circle, rgba(${pal.rgb},0.26) 0%, transparent 72%);font-size:${spacious ? "15px" : "12px"};font-weight:700;color:${pal.c1};text-shadow:0 0 8px ${pal.c1}">${escHtml(hoveredSnap.glyph || "✦")}</div>`;
        } else if (hasAnyAlert()) {
          html = `<div class="orb-center-multi" style="width:${holePx}px;height:${holePx}px;background:radial-gradient(circle, rgba(255,66,87,0.28) 0%, transparent 72%)"><span class="orb-center-val breathing" style="font-size:${spacious ? "12px" : "10px"};color:#ff4c5f">▲</span></div>`;
        } else {
          const gemSz = spacious ? 4.8 : 3.8;
          const orbitR = spacious ? 7.2 : 5.2;
          const ringSz = Math.min(hole * 0.64, 28);
          const primaryRgb = rings[0] ? resolvedPalette(rings[0]).rgb : "40, 232, 181";
          const items = rings.slice(0, 4);
          const gems = items.map((r, i) => {
            const angle = (i / Math.max(1, items.length)) * 2 * Math.PI - Math.PI / 2;
            const ox = Math.cos(angle) * orbitR;
            const oy = Math.sin(angle) * orbitR;
            const pal = resolvedPalette(r);
            return `<span class="orb-constellation-gem" style="width:${gemSz}px;height:${gemSz}px;background:${pal.c1};box-shadow:0 0 5px ${pal.c1};transform:translate(${ox.toFixed(2)}px,${oy.toFixed(2)}px)"></span>`;
          }).join("");
          html = `<div class="orb-constellation" style="width:${hole.toFixed(1)}px;height:${hole.toFixed(1)}px;background:radial-gradient(circle, rgba(${primaryRgb},0.15) 0%, transparent 72%)">
            <span class="orb-constellation-ring" style="width:${ringSz.toFixed(1)}px;height:${ringSz.toFixed(1)}px"></span>
            ${gems}
            <span class="orb-constellation-core"></span>
          </div>`;
        }
      } else if (mode === "clock") {
        const alertSnap = rings.find((r) => isFlashing(r.id));
        if (hoveredSnap) {
          html = buildQuotaHtml(hoveredSnap);
        } else if (alertSnap) {
          html = buildQuotaHtml(alertSnap);
        } else {
          const now = new Date();
          const hhmm = `${String(now.getHours()).padStart(2, "0")}:${String(now.getMinutes()).padStart(2, "0")}`;
          const dots = spacious ? `<div class="orb-center-dots">${rings.slice(0, 4).map((r) => `<span style="background:${resolvedPalette(r).c1};opacity:${r.status === "ready" ? 0.92 : 0.35};box-shadow:0 0 3px ${resolvedPalette(r).c1}"></span>`).join("")}</div>` : "";
          const dial = Math.round(Math.max(20, hole - 4));
          html = `<div class="orb-clock-ring" style="width:${dial}px;height:${dial}px"><div class="orb-center-val" style="font-size:${spacious ? "12px" : "10px"};color:var(--fg-primary)">${hhmm}</div>${dots}</div>`;
        }
      } else if (mode === "soonestReset") {
        const pool = hoveredSnap ? [hoveredSnap] : ready;
        let best = null;
        for (const r of pool) {
          for (const w of [r.fiveHour, r.weekly]) {
            if (!w?.resetIso) continue;
            const ms = Date.parse(w.resetIso);
            if (Number.isFinite(ms) && ms > Date.now() && (!best || ms < best.ms)) {
              best = { snap: r, ms, text: formatReset(w.resetIso) };
            }
          }
        }
        if (best && best.text) {
          const pal = resolvedPalette(best.snap);
          const flash = isFlashing(best.snap.id);
          const pct = Math.round(best.snap.fiveHour?.remainingPercent ?? best.snap.weekly?.remainingPercent ?? 0);
          const holePx = Math.round(hole);
          html = `<div class="orb-center-multi" style="width:${holePx}px;height:${holePx}px;background:radial-gradient(circle, rgba(${flash ? "255,66,87" : pal.rgb},0.12) 0%, transparent 72%)">
            ${spacious ? `<div class="orb-center-code" style="color:${pal.c1}">↻ ${escHtml(compactRingCode(best.snap, rings))}</div>` : ""}
            <div class="orb-center-val" style="font-size:${spacious ? "11px" : "10px"};color:${flash ? "var(--alert-text)" : "var(--fg-primary)"}">${escHtml(best.text)}</div>
            ${spacious ? `<div class="orb-center-sub">${pct}%</div>` : ""}
          </div>`;
        } else {
          html = buildQuotaHtml(hoveredSnap || lowest);
        }
      } else {
        html = buildQuotaHtml(hoveredSnap || lowest);
      }
    }

    if (state.lastCenterKey !== html) {
      state.lastCenterKey = html;
      centerEl.innerHTML = html;
    }
  }

  function renderSliver(rings) {
    const sH = sliverHeight(rings.length);
    const count = Math.max(1, rings.length);
    const segH = Math.max(10, (sH - 14 - 4 * (count - 1)) / count);
    if (rings.length === 0) {
      state.lastSliverKey = "empty";
      sliverEl.innerHTML = `<div class="sliver-seg" style="height:${segH}px"></div>`;
      return;
    }

    const key = `${sH}|${rings.map((r) => r.id).join(",")}`;
    if (state.lastSliverKey !== key) {
      state.lastSliverKey = key;
      sliverEl.innerHTML = rings.map((snap) => `
        <div class="sliver-seg" data-sliver-id="${escHtml(snap.id)}" style="height:${segH.toFixed(1)}px">
          <div class="sliver-fill-wk" style="height:0%"></div>
          <div class="sliver-fill-fh" style="height:16%"></div>
        </div>`).join("");
    }

    rings.forEach((snap) => {
      const seg = sliverEl.querySelector(`.sliver-seg[data-sliver-id="${CSS.escape(snap.id)}"]`);
      if (!seg) return;
      const pal = resolvedPalette(snap);
      const fl = isFlashing(snap.id);
      const col = fl ? "#ff4257" : pal.c1;
      const fh = snap.status === "ready" ? Math.max(8, snap.fiveHour?.remainingPercent ?? snap.weekly?.remainingPercent ?? 16) : 16;
      const wk = snap.status === "ready" && snap.fiveHour && snap.weekly ? Math.max(8, snap.weekly.remainingPercent) : 0;

      seg.classList.toggle("alert-breathing", fl);
      const wkBar = seg.querySelector(".sliver-fill-wk");
      const fhBar = seg.querySelector(".sliver-fill-fh");
      if (wkBar) {
        wkBar.style.height = `${wk}%`;
        wkBar.style.background = col;
      }
      if (fhBar) {
        fhBar.style.height = `${fh}%`;
        fhBar.style.background = col;
        fhBar.style.boxShadow = `0 0 ${fl ? 7 : 5}px ${col}`;
      }
    });
  }

  function renderDrawer(rings, diameter) {
    const open = state.mode === "orb" && rings.length >= 2 && state.activeDrawer && !state.dragging;
    const dockRight = state.settings?.anchorRight !== false;
    const gap = currentEdgeGap();
    const uiS = effectiveUIScale();

    drawerEl.classList.toggle("slide-left", dockRight);
    drawerEl.classList.toggle("slide-right", !dockRight);

    if (!open) {
      drawerEl.classList.add("hidden");
      drawerEl.setAttribute("aria-hidden", "true");
      state.lastDrawerMode = "";
      syncHitRegions();
      return;
    }

    const dm = computeDrawerMetrics(rings, diameter);
    drawerEl.style.width = `${dm.totalW}px`;
    drawerEl.style.height = `${dm.h}px`;
    drawerEl.style.top = `${Math.round((diameter - dm.h) / 2)}px`;

    if (dockRight) {
      drawerEl.style.right = `${diameter - dm.tuck + gap.right}px`;
      drawerEl.style.left = "auto";
      drawerEl.style.paddingRight = `${dm.tuck + 10}px`;
      drawerEl.style.paddingLeft = "12px";
    } else {
      drawerEl.style.left = `${diameter - dm.tuck + gap.left}px`;
      drawerEl.style.right = "auto";
      drawerEl.style.paddingLeft = `${dm.tuck + 10}px`;
      drawerEl.style.paddingRight = "12px";
    }

    drawerEl.classList.remove("hidden");
    drawerEl.setAttribute("aria-hidden", "false");

    if (state.activeDrawer.type === "ring") {
      const snap = rings.find((r) => r.id === state.activeDrawer.id) || rings[0];
      const pal = resolvedPalette(snap);
      document.documentElement.style.setProperty("--drawer-accent-rgb", pal.rgb);
      const fh = snap.fiveHour;
      const wk = snap.weekly;
      const mainWin = fh || wk;
      const modeChanged = state.lastDrawerMode !== "ring";
      state.lastDrawerMode = "ring";

      // Persistent DOM when sweeping ring -> ring so mini progress bars glide elastically & text swaps with zero smear!
      const existingSingle = !modeChanged && snap.status === "ready" && mainWin
        ? drawerEl.querySelector(".drawer-single-ready")
        : null;
      if (existingSingle) {
        const dotEl = existingSingle.querySelector(".drawer-dot");
        const titleEl = existingSingle.querySelector(".drawer-title");
        const bigEl = existingSingle.querySelector(".drawer-big");
        const tagEl = existingSingle.querySelector(".drawer-tag");
        const rMainEl = existingSingle.querySelector(".drawer-reset-main");
        const fhBarEl = existingSingle.querySelector(".drawer-mini-fh");
        const wkBarEl = existingSingle.querySelector(".drawer-mini-wk");
        const subRowEl = existingSingle.querySelector(".drawer-sub");
        if (dotEl) { dotEl.style.background = pal.c1; dotEl.style.boxShadow = `0 0 6px ${pal.c1}`; }
        if (titleEl) titleEl.textContent = displayName(snap);
        if (bigEl) bigEl.textContent = `${Math.round(mainWin.remainingPercent)}%`;
        if (tagEl) { tagEl.textContent = mainWin.label; tagEl.style.color = pal.c1; }
        if (rMainEl) rMainEl.textContent = formatReset(mainWin.resetIso);
        if (fhBarEl) {
          const pct = Math.round(mainWin.remainingPercent);
          fhBarEl.style.width = pct > 0 ? `${Math.max(2, pct)}%` : "0%";
          fhBarEl.style.background = pal.c1;
        }
        if (wkBarEl) {
          const pct = fh && wk ? Math.round(wk.remainingPercent) : 0;
          wkBarEl.style.width = pct > 0 ? `${Math.max(2, pct)}%` : "0%";
          wkBarEl.style.background = pal.wk;
        }
        if (subRowEl) {
          if (fh && wk) {
            subRowEl.style.display = "flex";
            const wkPctEl = subRowEl.querySelector(".drawer-wk-pct");
            const rWkEl = subRowEl.querySelector(".drawer-reset-wk");
            if (wkPctEl) { wkPctEl.textContent = `${Math.round(wk.remainingPercent)}%`; wkPctEl.style.color = pal.wk; }
            if (rWkEl) rWkEl.textContent = formatReset(wk.resetIso);
          } else {
            subRowEl.style.display = "none";
          }
        }
        syncHitRegions();
        return;
      }

      const popCls = modeChanged ? "drawer-mode-pop" : "";
      if (snap.status === "ready" && mainWin) {
        const fhPct = Math.round(mainWin.remainingPercent);
        const wkPct = fh && wk ? Math.round(wk.remainingPercent) : 0;
        drawerEl.innerHTML = `<div class="drawer-single-ready ${popCls}">
          <div class="drawer-header">
            <span class="drawer-dot" style="background:${pal.c1};box-shadow:0 0 6px ${pal.c1}"></span>
            <span class="drawer-title">${escHtml(displayName(snap))}</span>
            <button class="drawer-btn" data-drawer-act="expand" title="展开全部详情">${ICON_SVG.expand}</button>
          </div>
          <div class="drawer-main">
            <span class="drawer-big">${fhPct}%</span>
            <span class="drawer-tag" style="color:${pal.c1}">${escHtml(mainWin.label)}</span>
            <span class="drawer-reset drawer-reset-main">${escHtml(formatReset(mainWin.resetIso))}</span>
          </div>
          <div class="drawer-mini-track" style="margin:3px 0 2px">
            <div class="drawer-mini-wk" style="width:${wkPct > 0 ? Math.max(2, wkPct) : 0}%;background:${pal.wk}"></div>
            <div class="drawer-mini-fh" style="width:${fhPct > 0 ? Math.max(2, fhPct) : 0}%;background:${pal.c1}"></div>
          </div>
          <div class="drawer-sub" style="display:${fh && wk ? "flex" : "none"}">
            <span style="color:var(--fg-secondary)">周额度</span>
            <span class="drawer-wk-pct" style="font-weight:700;color:${pal.wk}">${wk ? Math.round(wk.remainingPercent) + "%" : ""}</span>
            <span class="drawer-reset drawer-reset-wk">${wk ? escHtml(formatReset(wk.resetIso)) : ""}</span>
          </div>
        </div>`;
      } else {
        drawerEl.innerHTML = `<div class="${popCls}">
          <div class="drawer-header">
            <span class="drawer-dot" style="background:${pal.c1};box-shadow:0 0 6px ${pal.c1}"></span>
            <span class="drawer-title">${escHtml(displayName(snap))}</span>
            <button class="drawer-btn" data-drawer-act="expand" title="展开全部详情">${ICON_SVG.expand}</button>
          </div>
          <div style="font-size:var(--fs-drawer-sub);color:var(--fg-secondary)">${escHtml(snap.statusMessage || "同步中…")}</div>
        </div>`;
      }
    } else {
      const modeChanged = state.lastDrawerMode !== "center";
      state.lastDrawerMode = "center";
      document.documentElement.style.setProperty("--drawer-accent-rgb", "40, 232, 181");
      const hasLongCode = rings.some((r) => compactRingCode(r, rings).length > 3);
      const codeW = Math.round((hasLongCode ? 42 : 30) * Math.min(1.18, uiS));
      drawerEl.innerHTML = `<div class="${modeChanged ? "drawer-mode-pop" : ""}">
        <div class="drawer-header" style="margin-bottom:3px">
          <span class="drawer-title" style="font-size:var(--fs-drawer-sub);color:var(--fg-secondary)">全部概览</span>
          <button class="drawer-btn" data-drawer-act="refresh" title="刷新全部">${ICON_SVG.refreshSm}</button>
          <button class="drawer-btn" data-drawer-act="expand" title="展开详情卡片">${ICON_SVG.expand}</button>
        </div>
        ${rings.map((snap) => {
          const pal = resolvedPalette(snap);
          const code = compactRingCode(snap, rings);
          const fhP = snap.status === "ready" ? Math.round(snap.fiveHour?.remainingPercent ?? snap.weekly?.remainingPercent ?? 0) : 0;
          const wkP = snap.status === "ready" && snap.fiveHour && snap.weekly ? Math.round(snap.weekly.remainingPercent) : null;
          const p5 = snap.status === "ready" ? fhP + "%" : "--";
          const pw = snap.status === "ready" && snap.weekly ? `周${Math.round(snap.weekly.remainingPercent)}%` : "";
          return `<div class="drawer-overview-row">
            <span class="drawer-dot" style="width:5px;height:5px;background:${pal.c1}"></span>
            <span style="width:${codeW}px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${escHtml(code)}</span>
            ${snap.status === "ready" ? `<span class="drawer-mini-track">${wkP !== null && wkP > 0 ? `<span class="drawer-mini-wk" style="width:${Math.max(2, wkP)}%;background:${pal.wk}"></span>` : ""}${fhP > 0 ? `<span class="drawer-mini-fh" style="width:${Math.max(2, fhP)}%;background:${pal.c1}"></span>` : ""}</span>` : `<span style="flex:1"></span>`}
            <span style="font-weight:700;min-width:${Math.round(32 * Math.min(1.18, uiS))}px;text-align:right">${p5}</span>
            <span style="width:${Math.round(42 * Math.min(1.18, uiS))}px;text-align:right;font-size:var(--fs-drawer-row);color:var(--fg-secondary)">${pw}</span>
          </div>`;
        }).join("")}
      </div>`;
    }

    drawerEl.querySelectorAll("[data-drawer-act]").forEach((btn) => {
      btn.addEventListener("click", (e) => {
        e.stopPropagation();
        if (btn.dataset.drawerAct === "expand") toggleExpand();
        else if (btn.dataset.drawerAct === "refresh") invoke?.("refresh_all", { force: true });
      });
    });

    syncHitRegions();
  }

  function renderMiniDualRingSvg(snap, pal, badgeNum) {
    const uiS = Math.min(1.16, effectiveUIScale());
    const size = Math.round((38 * uiS) / 2) * 2;
    const lw = 4.0;
    const r = (size - lw) / 2;
    const cx = size / 2;
    const cy = size / 2;
    const circ = 2 * Math.PI * r;
    const isReady = snap.status === "ready";
    const fhFrac = isReady ? Math.max(0, Math.min(1, ((snap.fiveHour?.remainingPercent ?? snap.weekly?.remainingPercent ?? 0) / 100))) : 0;
    const hasSepWk = isReady && snap.fiveHour && snap.weekly;
    const wkFrac = hasSepWk ? Math.max(0, Math.min(1, snap.weekly.remainingPercent / 100)) : 0;
    const showWk = hasSepWk && wkFrac > 0.01;
    const showFh = fhFrac > 0.01;
    const pip = hasSepWk && wkFrac > 0.03 && wkFrac <= fhFrac;
    let pipSvg = "";
    if (pip) {
      const rad = (wkFrac * 360 - 90) * Math.PI / 180;
      pipSvg = `<circle cx="${(cx + Math.cos(rad) * r).toFixed(2)}" cy="${(cy + Math.sin(rad) * r).toFixed(2)}" r="1.2" fill="${pal.light ? "#1e2736" : "#fff"}"/>`;
    }
    const trackCol = isLightGlass() ? "rgba(15,23,42,0.11)" : "rgba(255,255,255,0.13)";
    return `
      <div class="mini-ring-wrap" style="width:${size}px;height:${size}px">
        <svg width="${size}" height="${size}" viewBox="0 0 ${size} ${size}">
          <circle cx="${cx}" cy="${cy}" r="${r.toFixed(2)}" fill="none" stroke="${trackCol}" stroke-width="${lw}" ${isReady ? "" : 'stroke-dasharray="2.5 3"'}/>
          ${showWk ? `<circle cx="${cx}" cy="${cy}" r="${r.toFixed(2)}" fill="none" stroke="${pal.wk}" stroke-opacity="0.38" stroke-width="${lw}" stroke-linecap="round" stroke-dasharray="${(circ * wkFrac).toFixed(2)} ${circ.toFixed(2)}" transform="rotate(-90 ${cx} ${cy})"/>` : ""}
          ${showFh ? `<circle cx="${cx}" cy="${cy}" r="${r.toFixed(2)}" fill="none" stroke="${pal.c1}" stroke-width="${lw}" stroke-linecap="round" stroke-dasharray="${(circ * fhFrac).toFixed(2)} ${circ.toFixed(2)}" transform="rotate(-90 ${cx} ${cy})"/>` : ""}
          ${pipSvg}
        </svg>
        <span class="mini-ring-glyph" style="font-size:${Math.round(size * 0.35)}px;color:${pal.c1}">${escHtml(snap.glyph || "✦")}</span>
        ${badgeNum ? `<span class="mini-ring-badge" style="border:1px solid ${pal.c1}cc">${badgeNum}</span>` : ""}
      </div>`;
  }

  function renderCardRowHtml(snap, allCards, ringIndex, slotsFull, idxInGroup, groupLen, pinnedGroup) {
    const pal = resolvedPalette(snap);
    const fl = alertFlags(snap);
    const low = fl.fh || fl.wk;
    const isPinned = ringIndex !== null;
    const isMonitoredAlert = isPinned && low;
    const fh = snap.fiveHour;
    const wk = snap.weekly;
    const ord = sameKindOrdinal(snap, allCards);
    const hintEmail = displayAccountHint(snap);
    const subParts = [hintEmail, snap.extraNote].filter(Boolean).join(" · ");

    let bodyHtml = "";
    if (snap.status === "ready") {
      bodyHtml = `
        ${fh ? `<div class="bar-row"><span class="bar-label">${escHtml(fh.label)}</span><div class="bar-track"><div class="bar-fill" style="width:${Math.round(fh.remainingPercent) > 0 ? Math.max(2, Math.round(fh.remainingPercent)) : 0}%;background:linear-gradient(90deg,${pal.c1},${pal.c2})"></div></div><span class="bar-pct">${Math.round(fh.remainingPercent)}%</span><span class="bar-reset">${escHtml(formatReset(fh.resetIso))}</span></div>` : ""}
        ${wk ? `<div class="bar-row"><span class="bar-label">${escHtml(wk.label)}</span><div class="bar-track"><div class="bar-fill" style="width:${Math.round(wk.remainingPercent) > 0 ? Math.max(2, Math.round(wk.remainingPercent)) : 0}%;background:${pal.wk};opacity:.52"></div></div><span class="bar-pct" style="opacity:.88">${Math.round(wk.remainingPercent)}%</span><span class="bar-reset">${escHtml(formatReset(wk.resetIso))}</span></div>` : ""}
        ${subParts ? `<div class="card-note ${snap.isStale ? "stale" : ""}">${escHtml(subParts)}</div>` : ""}`;
    } else if (snap.status === "notConfigured") {
      bodyHtml = `<div class="card-note-row">
        <div class="card-note">${escHtml(snap.statusMessage || "未配置")}</div>
        <button class="cfg-link" data-open-cfg="1" style="color:${pal.c1}">配置</button>
      </div>`;
    } else {
      bodyHtml = `<div class="card-note" style="color:${snap.status === "error" ? "var(--alert-text)" : "var(--fg-secondary)"}">${escHtml(snap.statusMessage || "同步中…")}</div>`;
    }

    return `
      <div class="card-row ${isPinned ? "" : "unpinned"} ${isMonitoredAlert ? "low-alert" : ""}">
        ${renderMiniDualRingSvg(snap, pal, ord)}
        <div class="card-info">
          <div class="card-top">
            <span class="card-name">${escHtml(displayName(snap))}</span>
            ${snap.planName ? `<span class="badge" style="color:${pal.c1};background:${pal.c1}26">${escHtml(snap.planName)}</span>` : ""}
            ${isMonitoredAlert ? `<span class="badge badge-alert">低额度</span>` : (!isPinned && low ? `<span class="badge badge-muted">低余量</span>` : "")}
            ${state.isSortingExpanded ? `
              <span class="sort-btns">
                <button class="sort-btn" data-move-id="${escHtml(snap.id)}" data-move-dir="-1" data-move-pin="${pinnedGroup ? 1 : 0}" ${idxInGroup === 0 ? "disabled" : ""}>${ICON_SVG.up}</button>
                <button class="sort-btn" data-move-id="${escHtml(snap.id)}" data-move-dir="1" data-move-pin="${pinnedGroup ? 1 : 0}" ${idxInGroup === groupLen - 1 ? "disabled" : ""}>${ICON_SVG.down}</button>
              </span>` : ""}
            <button class="pin-pill ${!isPinned && slotsFull ? "locked" : ""}" data-pin-id="${escHtml(snap.id)}" style="${isPinned ? `color:${pal.c1};background:${pal.c1}26;border-color:${pal.c1}66` : ""}" title="${isPinned ? "点击取消此环展示（其余圆环自动收缩）" : (slotsFull ? "圆环已满，请先取消上方一个环再补充" : "点击添加到同心圆并开启预警")}">
              ${isPinned ? `${ICON_SVG.ringPin}<span>${ringIndex + 1}</span>` : `${ICON_SVG.ringUnpin}<span>上环</span>`}
            </button>
          </div>
          ${bodyHtml}
        </div>
      </div>`;
  }

  function renderExpanded() {
    const prevScrollEl = expandedEl.querySelector(".exp-cards");
    const savedScrollTop = prevScrollEl ? prevScrollEl.scrollTop : 0;

    const cards = activeCards();
    const pinned = visibleRings();
    const pinnedIds = new Set(pinned.map((r) => r.id));
    const unpinned = cards.filter((c) => !pinnedIds.has(c.id));
    const slotsFull = pinned.length >= ringCap();
    const hasSplit = unpinned.length > 0;
    const s = state.settings || {};

    expandedEl.style.width = `${expandedCardWidth()}px`;
    expandedEl.innerHTML = `
      <div class="exp-header">
        <div class="exp-title-area" id="exp-collapse-hit">
          <div class="exp-logo">
            <svg width="20" height="20" viewBox="0 0 20 20">
              <defs><linearGradient id="logo-g" x1="0%" y1="0%" x2="100%" y2="100%"><stop offset="0%" stop-color="#28e8b5"/><stop offset="100%" stop-color="#ff994d"/></linearGradient></defs>
              <circle cx="10" cy="10" r="8" fill="none" stroke="url(#logo-g)" stroke-width="2.1"/>
              <circle cx="10" cy="10" r="4.3" fill="none" stroke="#ad8fff" stroke-width="1.7"/>
            </svg>
          </div>
          <div style="min-width:0">
            <div class="exp-title">LumaQuota</div>
            <div class="exp-subtitle">实色 = 5h · 半透明 = 周额度</div>
          </div>
        </div>
        <div class="exp-actions">
          ${cards.length >= 2 ? `<button class="icon-btn ${state.isSortingExpanded ? "active" : ""}" id="btn-sort" title="${state.isSortingExpanded ? "完成排序" : "调整圆环与账号顺序"}">${ICON_SVG.sort}</button>` : ""}
          <button class="icon-btn" id="btn-refresh" title="刷新全部">${ICON_SVG.refresh}</button>
          <button class="icon-btn" id="btn-settings" title="偏好设置">${ICON_SVG.settings}</button>
          <button class="icon-btn" id="btn-collapse" title="收起为同心圆 (Esc)">${ICON_SVG.orb}</button>
        </div>
      </div>
      <div class="exp-cards">
        <div class="exp-cards-inner">
        ${cards.length === 0 ? `<div style="padding:18px;text-align:center;font-size:var(--fs-meta);color:var(--fg-secondary)">尚未启用任何订阅平台，<button class="cfg-link" data-open-cfg="1" style="color:#28e8b5">打开偏好设置启用</button></div>` : `
          ${hasSplit && pinned.length > 0 ? `<div class="section-divider">圆环展示中 ${pinned.length}/${ringCap()} · 预警监控</div>` : ""}
          ${pinned.map((snap, i) => renderCardRowHtml(snap, cards, i, slotsFull, i, pinned.length, true)).join("")}
          ${hasSplit ? `<div class="section-divider">更多账号 · 不触发预警</div>` : ""}
          ${unpinned.map((snap, i) => renderCardRowHtml(snap, cards, null, slotsFull, i, unpinned.length, false)).join("")}
        `}
        </div>
      </div>
      <div class="exp-footer ${state.slotHint ? "hint" : ""}">
        ${state.slotHint
          ? `<span>⚠ ${escHtml(state.slotHint)}</span>`
          : `<span>${s.edgeAutoHideEnabled && s.dockedEdge !== "none" ? "已贴边 · 收起自动隐身" : "拖到屏幕左/右边缘可自动隐身"}</span><span>${escHtml(formatUpdatedAgo(cards))}</span>`}
      </div>
    `;

    // Measure exact unstretched intrinsic height of header + inner cards + footer (zero extra blank gap!)
    const headerH = expandedEl.querySelector(".exp-header")?.offsetHeight || 52;
    const footerH = expandedEl.querySelector(".exp-footer")?.offsetHeight || 34;
    const cardsEl = expandedEl.querySelector(".exp-cards");
    const cardsInnerEl = expandedEl.querySelector(".exp-cards-inner");
    const cardsNaturalH = cardsInnerEl ? (cardsInnerEl.offsetHeight + 22) : 100;
    const maxH = maxExpandedCardHeight();
    const nextH = Math.max(128, Math.min(maxH, Math.ceil(headerH + cardsNaturalH + footerH + 2)));
    const heightChanged = Math.abs(nextH - state.measuredExpandedH) > 1;
    state.measuredExpandedH = nextH;

    if (state.mode === "expanded") {
      shellEl.style.height = `${nextH}px`;
      if (heightChanged) {
        syncWindowBounds();
      } else {
        syncHitRegions();
      }
    }

    if (cardsEl && savedScrollTop > 0) {
      cardsEl.scrollTop = savedScrollTop;
    }

    document.getElementById("exp-collapse-hit")?.addEventListener("click", () => toggleExpand());
    document.getElementById("btn-sort")?.addEventListener("click", (e) => {
      e.stopPropagation();
      state.isSortingExpanded = !state.isSortingExpanded;
      renderExpanded();
    });
    document.getElementById("btn-collapse")?.addEventListener("click", (e) => { e.stopPropagation(); toggleExpand(); });
    document.getElementById("btn-refresh")?.addEventListener("click", (e) => { e.stopPropagation(); invoke?.("refresh_all", { force: true }); });
    document.getElementById("btn-settings")?.addEventListener("click", (e) => { e.stopPropagation(); invoke?.("open_settings_window"); });
    expandedEl.querySelectorAll("[data-open-cfg]").forEach((btn) => {
      btn.addEventListener("click", (e) => {
        e.stopPropagation();
        invoke?.("open_settings_window");
      });
    });
    expandedEl.querySelectorAll("[data-pin-id]").forEach((btn) => {
      btn.addEventListener("click", (e) => {
        e.stopPropagation();
        toggleRingPin(btn.dataset.pinId);
      });
    });
    expandedEl.querySelectorAll("[data-move-id]").forEach((btn) => {
      btn.addEventListener("click", (e) => {
        e.stopPropagation();
        moveInDisplayGroup(btn.dataset.moveId, Number(btn.dataset.moveDir), btn.dataset.movePin === "1");
      });
    });
  }

  function render() {
    if (!state.settings) return;
    const rings = visibleRings();
    const d = orbDiameter(rings.length);
    const sH = sliverHeight(rings.length);
    const uiS = effectiveUIScale();
    const s = state.settings;

    const theme = effectiveGlassTheme();
    document.documentElement.classList.remove("theme-light", "theme-mist", "theme-dark");
    document.documentElement.classList.add(`theme-${theme}`);

    applyTypographyVars();
    const accentRgb = rings[0] ? resolvedPalette(rings[0]).rgb : "40, 232, 181";
    document.documentElement.style.setProperty("--accent-rgb", accentRgb);

    stageEl.className = `stage anchor-${s.anchorTop ? "t" : "b"}${s.anchorRight ? "r" : "l"}`;

    const gap = currentEdgeGap();
    bridgeLeftEl.classList.toggle("hidden", gap.left === 0);
    bridgeRightEl.classList.toggle("hidden", gap.right === 0);

    // Keep directional slide class initialized even while hidden so the VERY FIRST hover animates smoothly!
    const dockRight = s.anchorRight !== false;
    drawerEl.classList.toggle("slide-left", dockRight);
    drawerEl.classList.toggle("slide-right", !dockRight);

    if (state.mode === "expanded") {
      renderExpanded();
    }

    let w = d, h = d, r = d / 2;
    if (state.mode === "sliver") {
      w = 14; h = sH; r = 7;
    } else if (state.mode === "expanded") {
      w = expandedCardWidth();
      h = Math.max(128, Math.min(maxExpandedCardHeight(), state.measuredExpandedH));
      r = 20;
    }

    shellEl.style.width = `${w}px`;
    shellEl.style.height = `${h}px`;
    shellEl.style.borderRadius = `${r}px`;

    const alerting = hasAnyAlert() && state.mode !== "expanded";
    shellEl.className = `shell mode-${state.mode} ${rings.length === 1 && state.mode === "orb" ? "single-hover" : ""} ${alerting ? "alert-breathing" : ""}`;

    sliverEl.className = `layer sliver-layer ${state.mode === "sliver" ? "" : "inactive"}`;
    orbEl.className = `layer orb-layer ${state.mode === "orb" ? "" : (state.mode === "expanded" ? "expanding" : "tucking")}`;
    expandedEl.className = `layer expanded-layer ${state.mode === "expanded" ? "" : "inactive"}`;

    renderSliver(rings);
    renderOrb(rings, d);
    renderDrawer(rings, d);
    syncHitRegions();
  }

  async function setMode(nextMode) {
    if (state.mode === nextMode) return;
    state.mode = nextMode;
    if (nextMode !== "orb") {
      state.activeDrawer = null;
      state.isHoverDrawer = false;
    }
    if (nextMode !== "expanded") {
      state.isSortingExpanded = false;
      state.slotHint = null;
    } else {
      acknowledgeAll();
      invoke?.("refresh_unpinned_stale").catch(() => {});
    }
    render();
    await syncWindowBounds();
  }

  function toggleExpand() {
    if (state.mode === "expanded") {
      const retract = state.settings?.edgeAutoHideEnabled && state.settings?.dockedEdge !== "none" && !state.isHoverOrb;
      setMode(retract ? "sliver" : "orb");
    } else {
      setMode("expanded");
    }
  }

  // MARK: - Native 125Hz Win32 Dragging, rAF-Coalesced Radial Hover Hit-Test & Edge Auto-Peek

  let downPt = null;
  shellEl.addEventListener("pointerdown", (e) => {
    if (e.button !== 0 || e.target.closest("button")) return;
    downPt = { x: e.clientX, y: e.clientY };
  });

  window.addEventListener("pointermove", async (e) => {
    if (!downPt || state.dragging) return;
    if (Math.hypot(e.clientX - downPt.x, e.clientY - downPt.y) >= 4) {
      downPt = null;
      state.dragging = true;
      state.activeDrawer = null;
      clearTimeout(state.peekTimer);
      clearTimeout(state.retractTimer);
      clearTimeout(state.drawerTimer);
      if (state.mode === "sliver") {
        state.mode = "orb";
      }
      render();
      try {
        const started = await invoke?.("begin_widget_drag");
        if (!started) {
          state.dragging = false;
          syncHitRegions();
        }
      } catch (_) {
        state.dragging = false;
        syncHitRegions();
      }
    }
  });

  window.addEventListener("pointerup", () => {
    if (downPt && !state.dragging && state.mode !== "expanded") {
      toggleExpand();
    }
    downPt = null;
  });

  async function handleNativeDragEnded(payload) {
    state.dragging = false;
    if (!state.settings || !invoke || !payload) {
      syncHitRegions();
      return;
    }

    const mon = payload.monitor || state.monitor;
    state.monitor = mon;
    const { w: shellW, h: shellH } = currentShellSize();
    const gap = currentEdgeGap();

    const innerMinX = payload.winX + SHADOW_MARGIN;
    const innerMaxX = payload.winX + payload.winW - SHADOW_MARGIN;
    const innerMinY = payload.winY + SHADOW_MARGIN;
    const innerMaxY = payload.winY + payload.winH - SHADOW_MARGIN;

    const s = state.settings;
    const shellMinX = s.anchorRight ? (innerMaxX - gap.right - shellW) : (innerMinX + gap.left);
    const shellMaxX = shellMinX + shellW;
    const shellMinY = s.anchorTop ? innerMinY : (innerMaxY - shellH);
    const shellMaxY = shellMinY + shellH;
    const cx = (shellMinX + shellMaxX) / 2;
    const cy = (shellMinY + shellMaxY) / 2;

    const next = { ...s };
    if (next.edgeAutoHideEnabled && shellMinX <= mon.x + EDGE_SNAP_THRESHOLD) {
      next.dockedEdge = "left";
      next.anchorRight = false;
      next.anchorX = mon.x;
    } else if (next.edgeAutoHideEnabled && shellMaxX >= mon.x + mon.width - EDGE_SNAP_THRESHOLD) {
      next.dockedEdge = "right";
      next.anchorRight = true;
      next.anchorX = mon.x + mon.width;
    } else {
      next.dockedEdge = "none";
      next.anchorRight = cx >= mon.x + mon.width / 2;
      const clampedMinX = Math.max(mon.x + 6, Math.min(mon.x + mon.width - shellW - 6, shellMinX));
      next.anchorX = next.anchorRight ? (clampedMinX + shellW) : clampedMinX;
    }

    next.anchorTop = cy < mon.y + mon.height / 2;
    const clampedMinY = Math.max(mon.y + 6, Math.min(mon.y + mon.height - shellH - 6, shellMinY));
    next.anchorY = next.anchorTop ? clampedMinY : (clampedMinY + shellH);

    state.settings = next;
    render();
    await syncWindowBounds(mon);
    await invoke("save_app_settings", { settings: next });
    if (state.mode !== "expanded") {
      scheduleEdgeRetract();
    }
  }

  wrapEl.addEventListener("mouseenter", () => {
    state.isHoverOrb = true;
    clearTimeout(state.retractTimer);
    clearTimeout(state.drawerTimer);
    if (state.mode === "sliver") {
      clearTimeout(state.peekTimer);
      state.peekTimer = setTimeout(() => {
        if (state.isHoverOrb && state.mode === "sliver") setMode("orb");
      }, 40);
    } else if (state.mode === "orb" && visibleRings().length === 1 && hasAnyAlert()) {
      clearTimeout(state.ackTimer);
      state.ackTimer = setTimeout(() => acknowledgeAll(), 240);
    }
  });

  wrapEl.addEventListener("mouseleave", () => {
    state.isHoverOrb = false;
    clearTimeout(state.peekTimer);
    clearTimeout(state.ackTimer);
    state.hoverTarget = null;
    scheduleDrawerClose();
    scheduleEdgeRetract();
  });

  // Coalesce high-frequency 120Hz+/1000Hz mousemove events cleanly per animation frame!
  orbEl.addEventListener("mousemove", (e) => {
    state.lastMouseEvent = e;
    if (state.mouseRafPending) return;
    state.mouseRafPending = true;
    requestAnimationFrame(() => {
      state.mouseRafPending = false;
      const ev = state.lastMouseEvent;
      if (!ev || state.dragging || state.mode !== "orb" || !orbEl._metrics || orbEl._metrics.ringMetrics.length < 2) return;
      const rect = orbEl.getBoundingClientRect();
      const { cx, cy, ringMetrics, innerR, diameter } = orbEl._metrics;
      const dist = Math.hypot(ev.clientX - rect.left - cx, ev.clientY - rect.top - cy);

      let nextTarget = null;
      if (dist < Math.max(11, innerR - 0.5)) {
        nextTarget = { type: "center" };
      } else {
        let best = null, bestDelta = 1e9;
        for (const m of ringMetrics) {
          const delta = Math.abs(dist - m.r);
          if (delta <= (m.lw + Math.max(m.gap, 2.4)) * 0.56 && delta < bestDelta) {
            bestDelta = delta;
            best = m.id;
          }
        }
        if (best) {
          nextTarget = { type: "ring", id: best };
        } else if (dist <= diameter * 0.505 && ringMetrics[0]) {
          // Outer frosted bezel defaults gently to outermost ring (1:1 with macOS ConcentricQuotaRingsView)
          nextTarget = { type: "ring", id: ringMetrics[0].id };
        }
      }

      const prevKey = state.activeDrawer ? `${state.activeDrawer.type}:${state.activeDrawer.id || ""}` : "";
      const nextKey = nextTarget ? `${nextTarget.type}:${nextTarget.id || ""}` : "";
      if (nextTarget && nextKey !== prevKey) {
        clearTimeout(state.drawerTimer);
        state.activeDrawer = nextTarget;
        const rings = visibleRings();
        const d = orbDiameter(rings.length);
        renderOrb(rings, d);
        renderDrawer(rings, d);
        clearTimeout(state.ackTimer);
        state.ackTimer = setTimeout(() => {
          if (nextTarget.type === "ring") acknowledgeProvider(nextTarget.id);
          else acknowledgeAll();
        }, 240);
      }
    });
  });

  drawerEl.addEventListener("mouseenter", () => {
    if (!state.activeDrawer) return;
    state.isHoverDrawer = true;
    clearTimeout(state.drawerTimer);
    clearTimeout(state.retractTimer);
  });

  drawerEl.addEventListener("mouseleave", () => {
    state.isHoverDrawer = false;
    scheduleDrawerClose();
    scheduleEdgeRetract();
  });

  function scheduleDrawerClose() {
    if (state.isContextMenuOpen) return;
    clearTimeout(state.drawerTimer);
    state.drawerTimer = setTimeout(() => {
      if (state.isContextMenuOpen) return;
      if (!state.isHoverDrawer && !state.isHoverOrb && state.activeDrawer) {
        state.activeDrawer = null;
        const rings = visibleRings();
        const d = orbDiameter(rings.length);
        renderDrawer(rings, d);
        renderOrb(rings, d);
      }
    }, 125);
  }

  function scheduleEdgeRetract() {
    if (state.isContextMenuOpen) return;
    clearTimeout(state.retractTimer);
    if (!state.settings?.edgeAutoHideEnabled || state.settings?.dockedEdge === "none" || state.mode !== "orb") return;
    state.retractTimer = setTimeout(() => {
      if (state.isContextMenuOpen) return;
      if (!state.isHoverOrb && !state.isHoverDrawer && !state.dragging && state.mode === "orb") {
        setMode("sliver");
      }
    }, 260);
  }

  // Native Windows Context Menu (never clipped even on 14px sliver!)
  function openNativeContextMenu(e) {
    e.preventDefault();
    if (!invoke) return;
    state.isContextMenuOpen = true;
    clearTimeout(state.retractTimer);
    clearTimeout(state.drawerTimer);
    invoke("show_context_menu", { isExpanded: state.mode === "expanded" }).catch(() => {
      state.isContextMenuOpen = false;
    });
  }

  shellEl.addEventListener("contextmenu", openNativeContextMenu);
  drawerEl.addEventListener("contextmenu", openNativeContextMenu);

  window.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && state.mode === "expanded") toggleExpand();
  });
  window.addEventListener("resize", () => {
    if ((window.devicePixelRatio || 1) !== state.monitor.scaleFactor) {
      syncWindowBounds().then(() => render());
    }
  });

  async function applySnapPreset(preset) {
    if (!state.settings || !invoke) return;
    let mon = state.monitor;
    try {
      mon = await invoke("get_monitor_info", { pointX: null, pointY: null });
      if (mon) state.monitor = mon;
    } catch (_) {}

    const next = { ...state.settings };
    if (preset === "dockRightEdge") {
      next.dockedEdge = "right";
      next.anchorRight = true;
      next.anchorTop = true;
      next.anchorX = mon.x + mon.width;
      next.anchorY = mon.y + 120;
    } else if (preset === "dockLeftEdge") {
      next.dockedEdge = "left";
      next.anchorRight = false;
      next.anchorTop = true;
      next.anchorX = mon.x;
      next.anchorY = mon.y + 120;
    } else {
      next.dockedEdge = "none";
      next.anchorRight = true;
      next.anchorTop = true;
      next.anchorX = mon.x + mon.width - 24;
      next.anchorY = mon.y + 120;
    }
    state.settings = next;
    state.activeDrawer = null;
    state.isHoverDrawer = false;
    await invoke("save_app_settings", { settings: next });
    await setMode(next.edgeAutoHideEnabled && next.dockedEdge !== "none" ? "sliver" : "orb");
  }

  // Boot & Event Subscriptions
  async function boot() {
    if (!invoke) return;
    const payload = await invoke("get_state");
    state.settings = payload.settings;
    state.snapshots = payload.snapshots || {};
    state.cachedIds = new Set(payload.cachedIds || []);
    state.mode = (state.settings.edgeAutoHideEnabled && state.settings.dockedEdge !== "none") ? "sliver" : "orb";
    evaluateAlerts(false);
    await syncWindowBounds();
    render();
    await invoke("show_widget").catch(() => {});

    if (listen) {
      await listen("lumaquota://state", async (ev) => {
        state.settings = ev.payload.settings;
        state.snapshots = ev.payload.snapshots || {};
        state.cachedIds = new Set(ev.payload.cachedIds || []);
        evaluateAlerts(false);
        const rings = visibleRings();
        if (state.mode !== "orb" || rings.length < 2) {
          state.activeDrawer = null;
          state.isHoverDrawer = false;
        }
        if (state.mode === "sliver" && (!state.settings.edgeAutoHideEnabled || state.settings.dockedEdge === "none")) {
          state.mode = "orb";
        }
        render();
        if (!state.dragging) {
          await syncWindowBounds();
        }
      });

      await listen("lumaquota://test-alert", () => {
        const rings = visibleRings();
        if (rings[0]) state.previewAlertIds.add(rings[0].id);
        render();
      });

      await listen("lumaquota://snap-preset", (ev) => applySnapPreset(ev.payload));
      await listen("lumaquota://toggle-expand", () => toggleExpand());
      await listen("lumaquota://drag-ended", (ev) => handleNativeDragEnded(ev.payload));

      await listen("lumaquota://context-menu-closed", () => {
        state.isContextMenuOpen = false;
        scheduleDrawerClose();
        scheduleEdgeRetract();
      });

      // Native Win32 cursor exit backup: prevents stuck hover/drawer/sliver on ultra-fast mouse flicks!
      await listen("lumaquota://cursor-left", () => {
        if (state.dragging || state.isContextMenuOpen) return;
        state.isHoverOrb = false;
        state.isHoverDrawer = false;
        clearTimeout(state.peekTimer);
        clearTimeout(state.ackTimer);
        state.hoverTarget = null;
        scheduleDrawerClose();
        scheduleEdgeRetract();
      });

      // Native Win32 cursor entry backup: ensures 14px screen-edge sliver peeks reliably even on a single-pixel edge bump!
      await listen("lumaquota://cursor-entered", () => {
        if (state.dragging || state.isContextMenuOpen) return;
        if (state.mode === "sliver") {
          state.isHoverOrb = true;
          clearTimeout(state.retractTimer);
          clearTimeout(state.peekTimer);
          state.peekTimer = setTimeout(() => {
            if (state.isHoverOrb && state.mode === "sliver") setMode("orb");
          }, 40);
        }
      });
    }

    // Auto-adapt glass theme when OS switches between Light & Dark mode
    lightSchemeMedia?.addEventListener?.("change", () => {
      if ((state.settings?.glassTheme || "auto") === "auto") {
        state.lastOrbKey = "";
        state.lastCenterKey = "";
        render();
      }
    });

    // Keep live multi-ring clock / soonest-reset / expanded timestamp fresh every 15s
    setInterval(() => {
      if (state.mode === "orb") {
        const m = state.settings?.orbCenterDisplayMode || "lowestQuota";
        if (m === "clock" || m === "soonestReset") {
          const rings = visibleRings();
          if (rings.length >= 2) renderOrb(rings, orbDiameter(rings.length));
        }
      } else if (state.mode === "expanded") {
        renderExpanded();
      }
    }, 15000);
  }

  boot();
})();
