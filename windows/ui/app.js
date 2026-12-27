(() => {
  const tauri = window.__TAURI__;
  const invoke = tauri?.core?.invoke;
  const listen = tauri?.event?.listen;

  // Must match the logical window size in tauri.conf.json and the stage padding.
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
  const motion = createMotionController();

  const state = {
    settings: null,
    snapshots: {},
    cachedIds: new Set(),
    mode: "orb", // "sliver" | "orb" | "expanded"
    refreshing: false,
    showResetTime: false,
    hoverTimer: null,
    pendingHover: null,
    activeDrawer: null,
    drawerKey: "",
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

  function canAnimate() {
    return motion.enabled && !state.dragging;
  }

  // New markup is inserted when a provider changes. Capture the current
  // on-screen fill, including a partially completed sweep, before replacing it.
  function meterWidths(root) {
    const widths = new Map();
    for (const bar of root.querySelectorAll(".bar-fill")) {
      const track = bar.parentElement.getBoundingClientRect().width;
      if (track > 0) widths.set(bar.dataset.meter, 100 * bar.getBoundingClientRect().width / track);
    }
    return widths;
  }

  function glideMeters(root, previous, delay = 0) {
    if (!canAnimate()) return;
    for (const bar of root.querySelectorAll(".bar-fill")) {
      const from = previous?.get(bar.dataset.meter) || 0;
      if (Math.abs(from - parseFloat(bar.style.width)) > .1) {
        motion.from(bar, { width: from + "%" }, 340, delay);
      }
    }
  }

  // Use one icon grid for the widget, including the small drawer controls.
  function icon(paths, size = 16, weight = 1.7) {
    return `<svg aria-hidden="true" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${weight}" stroke-linecap="round" stroke-linejoin="round">${paths}</svg>`;
  }

  const ICON_SVG = {
    refresh: icon('<path d="M20 10a8 8 0 1 0-.8 6M20 4v6h-6"/>'),
    settings: icon('<path d="m10 3-1 2.2-2 .9-2.3-.5-2 3.6L4.2 11v2l-1.5 1.8 2 3.6 2.3-.5 2 .9 1 2.2h4l1-2.2 2-.9 2.3.5 2-3.6-1.5-1.8v-2l1.5-1.8-2-3.6-2.3.5-2-.9L14 3z"/><circle cx="12" cy="12" r="3.2"/>', 18),
    orb: icon('<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="4.5"/>', 18),
    ringPin: icon('<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="4"/>', 14, 2),
    ringUnpin: icon('<circle cx="12" cy="12" r="9"/><path d="M8 12h8m-4-4v8"/>', 14, 2),
    sort: icon('<path d="M7 20V4L3 8m4-4 4 4m6-4v16l-4-4m4 4 4-4"/>', 14),
    check: icon('<path d="m4 12 5 5L20 6"/>', 14, 2),
    expand: icon('<path d="M15 4h5v5M9 20H4v-5M20 4l-6.5 6.5M4 20l6.5-6.5"/>', 15, 2),
    up: icon('<path d="m5 15 7-7 7 7"/>', 14, 2),
    down: icon('<path d="m5 9 7 7 7-7"/>', 14, 2),
    clock: icon('<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>', 13, 1.9),
    warning: icon('<circle cx="12" cy="12" r="9"/><path d="M12 7.5v5M12 16h.01"/>', 14, 2),
    overview: icon('<rect x="3.5" y="3.5" width="6.5" height="6.5" rx="1.5"/><rect x="14" y="3.5" width="6.5" height="6.5" rx="1.5"/><rect x="3.5" y="14" width="6.5" height="6.5" rx="1.5"/><rect x="14" y="14" width="6.5" height="6.5" rx="1.5"/>', 17),
    add: icon('<path d="M12 4v16M4 12h16"/>', 19),
  };

  const marks = {
    antigravity: icon('<path d="M12 1C13.2 8.6 15.4 10.8 23 12 15.4 13.2 13.2 15.4 12 23 10.8 15.4 8.6 13.2 1 12 8.6 10.8 10.8 8.6 12 1Z" fill="currentColor" stroke="none"/>'),
    claude: icon('<path d="M12 2v20M2 12h20M7 3.3l10 17.4M3.3 7l17.4 10M3.3 17 20.7 7M7 20.7 17 3.3"/>', 16, 2.4),
    codex: icon('<path d="m7 6-5 6 5 6m10-12 5 6-5 6M14 4l-4 16"/>', 16, 2.4),
    opencodeGo: icon('<path d="M4 3h16v18H4zM9 9h6v6H9z"/>', 15, 2.5),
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
    const latest = Math.max(0, ...cards.filter(c => c.status === "ready").map(c => c.fetchedAtMs || 0));
    if (!latest) return "等待同步";
    const minutes = Math.max(0, Math.floor((Date.now() - latest) / 60000));
    if (minutes === 0) return "刚刚更新";
    if (minutes < 60) return `${minutes} 分钟前更新`;
    if (minutes < 1440) return `${Math.floor(minutes / 60)} 小时前更新`;
    return `${Math.floor(minutes / 1440)} 天前更新`;
  }

  function percent(win) {
    return Math.min(100, Math.max(0, Math.round(win.remainingPercent)));
  }

  function resetTime(iso) {
    const d = new Date(iso);
    if (!iso || !Number.isFinite(d.getTime())) return "";
    const time = d.toLocaleTimeString("zh-CN", { hour: "2-digit", minute: "2-digit", hour12: false });
    return d.toDateString() === new Date().toDateString() ? time : `${d.getMonth() + 1}/${d.getDate()} ${time}`;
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

  function applyTypographyVars() {
    const ui = Math.min(1.18, effectiveUIScale());
    const root = document.documentElement.style;
    root.setProperty("--ui-scale", String(ui));
    for (const [token, base] of Object.entries({ title: 16, name: 14, value: 14, meta: 12, small: 11, drawer: 13 })) {
      root.setProperty(`--fs-${token}`, `${Math.round(base * ui)}px`);
    }
  }

  function expandedCardWidth() {
    return Math.min(404, Math.round(344 * effectiveUIScale()));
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

  // Keep the buttons stationary when crossing rings. Extra rows grow away
  // from the nearest screen edge, inside the same transparent hit region.
  function computeDrawerMetrics(rings, diameter) {
    const ui = Math.min(1.18, effectiveUIScale());
    const visW = Math.min(Math.round(224 * ui), CANVAS_W - 2 * SHADOW_MARGIN - diameter - EDGE_GAP);
    const tuck = Math.round(diameter * 0.32);
    const h = Math.max(diameter - 6, Math.round((44 + 21 * Math.max(2, rings.length)) * ui));
    const top = state.settings.anchorTop ? Math.max(0, Math.round((diameter - h) / 2))
      : Math.min(diameter - h, Math.round((diameter - h) / 2));
    return { visW, tuck, totalW: visW + tuck, h, top };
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
    const pinnedCount = next.providers.filter((p) => p.isEnabled && p.showInRings).length;
    let toRelease = Math.max(0, pinnedCount - (cap - 1));
    for (const h of hiddenUnconf) {
      if (toRelease <= 0) break;
      h.showInRings = false;
      toRelease -= 1;
    }
    target.isEnabled = true;
    target.showInRings = true;
    state.slotHint = null;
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
    await invoke("save_app_settings", { settings: next });
  }

  // Click-through regions for the native cursor loop

  // Match the native target throughout a reveal. Measuring the still-growing
  // element here would pick a different ring under a stationary pointer.
  function shellLayout(w, h) {
    const s = state.settings;
    const gap = currentEdgeGap();
    const totalWrapW = w + gap.left + gap.right;
    const wrapLeft = s.anchorRight ? CANVAS_W - SHADOW_MARGIN - totalWrapW : SHADOW_MARGIN;
    const shellLeft = wrapLeft + gap.left;
    const shellTop = s.anchorTop ? SHADOW_MARGIN : CANVAS_H - SHADOW_MARGIN - h;
    return { wrapLeft, shellLeft, shellTop, gap };
  }

  function syncHitRegions() {
    if (!invoke || !state.settings) return;
    const s = state.settings;
    const rings = visibleRings();
    const { w, h } = currentShellSize();
    const { wrapLeft, shellLeft, shellTop, gap } = shellLayout(w, h);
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
        const drawerTop = shellTop + dm.top;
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

  // Fixed-canvas positioning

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
          // A right-edge anchor is the next display's first pixel.
          pointX: typeof s.anchorX === "number" ? s.anchorX + (s.dockedEdge === "right" ? -1 : s.dockedEdge === "left" ? 1 : 0) : null,
          pointY: typeof s.anchorY === "number" ? s.anchorY : null,
        });
      } catch (_) {
        mon = state.monitor;
      }
    }
    if (state.dragging || s !== state.settings) return;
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

  // Keep the SVG structure when only percentages or hover state change.

  function renderOrb(rings, diameter) {
    const count = rings.length;
    const uiS = effectiveUIScale();
    const focusedId = state.activeDrawer?.type === "ring" ? state.activeDrawer.id : null;

    if (count === 0) {
      state.lastOrbKey = "empty";
      state.lastCenterKey = "";
      orbEl._metrics = null;
      orbEl.innerHTML = `<div class="orb-center empty-orb">${ICON_SVG.add}<span>${activeCards().length ? "选择圆环" : "配置平台"}</span></div>`;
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
        const glowHex = isLightGlass() ? "25" : "52";
        fhEl.style.filter = showFh
          ? `drop-shadow(0 0 ${flashing ? 4 : (focusedId === snap.id ? 3 : 1.8)}px ${flashing ? "#ff4257" : pal.c1}${glowHex})`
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
      const main = only.fiveHour || only.weekly;
      const fhVal = main ? percent(main) : null;
      const wkVal = only.weekly ? Math.round(only.weekly.remainingPercent) : null;
      const brandEl = orbEl.querySelector(".orb-brand");
      const pctEl = orbEl.querySelector(".orb-pct");
      const wkLabelEl = orbEl.querySelector(".orb-wk");
      if (brandEl) {
        brandEl.textContent = compactRingCode(only, rings);
        brandEl.style.color = "var(--ink-brand)";
        orbEl.style.setProperty("--brand", pal.c1);
      }
      if (pctEl) {
        if (only.status === "ready" && main) {
          pctEl.textContent = `${fhVal}%`;
          pctEl.style.fontSize = "";
          pctEl.style.color = (fl.fh || (flash && !fl.wk)) ? "var(--alert-text)" : "var(--fg-primary)";
        } else {
          pctEl.textContent = shortStatusLabel(only.status);
          pctEl.style.fontSize = "12px";
          pctEl.style.color = "var(--fg-secondary)";
        }
      }
      if (wkLabelEl) {
        if (only.status === "ready" && wkVal !== null && only.fiveHour) {
          wkLabelEl.textContent = `周 ${wkVal}%`;
          wkLabelEl.style.color = fl.wk ? "var(--alert-text)" : "var(--fg-secondary)";
          wkLabelEl.style.display = "";
        } else if (only.status === "ready" && (only.fiveHour || only.weekly)) {
          wkLabelEl.textContent = only.fiveHour?.label || "周额度";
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
      html = `<div class="center-overview">${ICON_SVG.overview}</div>`;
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
        const win = target.fiveHour || target.weekly;
        const val = target.status === "ready" && win ? `${percent(win)}%` : "—";
        const reset = formatReset(win?.resetIso);
        const showReset = !hoveredSnap && hole >= 48 && reset && reset.length <= 5 && target.status === "ready";
        const code = compactRingCode(target, rings);
        const pctSize = Math.min(17, Math.floor(hole / (val.length > 3 ? 3 : 2.42)));
        const label = code.length > 4 ? target.shortCode : code;
        return `<div class="orb-center-multi" style="--brand:${pal.c1}">
          ${hole >= 35 ? `<div class="orb-center-code">${escHtml(label)}</div>` : ""}
          <div class="orb-center-val ${flash ? "breathing" : ""}" style="font-size:${pctSize}px;color:${flash || fl.fh || (!target.fiveHour && fl.wk) ? "var(--alert-text)" : "var(--fg-primary)"}">${val}</div>
          ${showReset ? `<div class="orb-center-sub">${escHtml(reset)}</div>` : ""}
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
              best = { snap: r, window: w, ms, text: formatReset(w.resetIso) };
            }
          }
        }
        if (best && best.text) {
          const pal = resolvedPalette(best.snap);
          const flash = isFlashing(best.snap.id);
          const pct = percent(best.window);
          const holePx = Math.round(hole);
          html = `<div class="orb-center-multi" style="width:${holePx}px;height:${holePx}px;background:radial-gradient(circle, rgba(${flash ? "255,66,87" : pal.rgb},0.12) 0%, transparent 72%)">
            ${spacious ? `<div class="orb-center-code" style="--brand:${pal.c1}">${escHtml(best.snap.shortCode)}</div>` : ""}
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
      const changing = state.lastCenterKey && state.mode === "orb";
      state.lastCenterKey = html;
      centerEl.innerHTML = html;
      if (changing && canAnimate()) motion.from(centerEl, { opacity: .45, transform: "translateY(3px)" }, 150);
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
      const main = snap.status === "ready" && (snap.fiveHour || snap.weekly);
      const fh = main ? percent(main) : 0;
      const wk = main && snap.fiveHour && snap.weekly ? percent(snap.weekly) : 0;
      seg.classList.toggle("unavailable", !main);
      seg.classList.toggle("empty", !!main && !fh && !wk);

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
        fhBar.style.boxShadow = fh ? `0 0 4px ${col}70` : "none";
      }
    });
  }

  function updateTimes(root) {
    for (const el of root.querySelectorAll("[data-reset]")) {
      const iso = el.dataset.reset;
      const absolute = resetTime(iso);
      const relative = formatReset(iso);
      const clickable = el.tagName === "BUTTON";
      const value = clickable && state.showResetTime && Date.parse(iso) > Date.now() ? absolute : relative;
      const label = el.querySelector("span") || el;
      if (label.textContent !== value) label.textContent = value;
      el.title = relative === "即将重置" ? relative : `${absolute} 重置${clickable ? (state.showResetTime ? " · 点击查看倒计时" : " · 点击查看时间") : ""}`;
      if (clickable) el.setAttribute("aria-label", `${value} 重置，切换时间格式`);
    }
  }

  function progress(win, weekly = false, account = "") {
    if (!win) return "";
    // The overview contains one meter per account. The detail drawer reuses
    // each period across accounts, so a ring sweep starts at its current fill.
    const key = (weekly ? "weekly:" : "primary:") + account;
    return `<span class="bar-track" aria-hidden="true"><span class="bar-fill${weekly ? " weekly" : ""}" data-meter="${escHtml(key)}" style="width:${percent(win)}%"></span></span>`;
  }

  function paletteVars(snap) {
    const p = resolvedPalette(snap);
    return `--brand:${p.c1};--tail:${p.c2};--week:${p.wk}`;
  }

  function drawerOverviewRow(snap, rings) {
    const fh = snap.fiveHour;
    const wk = snap.weekly;
    const code = compactRingCode(snap, rings);
    const flags = alertFlags(snap);
    const data = snap.status === "ready" && (fh || wk);
    return `<div class="drawer-overview-row" style="${paletteVars(snap)}" title="${escHtml(displayName(snap))}${snap.isStale ? " · 上次缓存" : ""}">
      <span class="drawer-dot"></span>
      <span class="drawer-code">${escHtml(code)}</span>
      ${data ? `${progress(fh || wk, !fh, snap.id)}
        <strong class="${flags.fh ? "low" : ""}">${fh ? percent(fh) + "%" : "—"}</strong>
        <span class="drawer-week ${flags.wk ? "low" : ""}">${wk ? "周 " + percent(wk) + "%" : "—"}</span>`
        : `<span class="drawer-status ${snap.status === "error" ? "low" : ""}">${shortStatusLabel(snap.status)}</span>`}
      ${snap.isStale ? `<span class="stale-mark">${ICON_SVG.clock}</span>` : ""}
    </div>`;
  }

  function quotaRow(win, weekly, low, compact) {
    const reset = win.resetIso;
    const label = compact ? win.label : ({ "5h": "5 小时", "周": "周额度", "月": "月额度" }[win.label] || win.label);
    const time = resetTime(reset);
    const timeHtml = compact ? `<span class="bar-reset" data-reset="${escHtml(reset)}"></span>`
      : `<button class="bar-reset" data-reset="${escHtml(reset)}">${ICON_SVG.clock}<span></span></button>`;
    return `<div class="bar-row${low ? " low" : ""}">
      <span class="bar-label">${escHtml(label)}</span>
      ${progress(win, weekly)}
      <strong class="bar-pct">${percent(win)}%</strong>
      ${time ? timeHtml : '<span class="bar-reset missing">—</span>'}
    </div>`;
  }

  function drawerDetail(snap) {
    if (snap.status !== "ready" || (!snap.fiveHour && !snap.weekly)) {
      const msg = escHtml(snap.statusMessage || shortStatusLabel(snap.status));
      return `<div class="drawer-message" title="${msg}">${msg}</div>`;
    }
    const f = alertFlags(snap);
    return (snap.fiveHour ? quotaRow(snap.fiveHour, false, f.fh, true) : "")
      + (snap.weekly ? quotaRow(snap.weekly, true, f.wk, true) : "");
  }

  function renderDrawer(rings, diameter) {
    const open = state.mode === "orb" && rings.length >= 2 && state.activeDrawer && !state.dragging;
    const wasOpen = !drawerEl.classList.contains("hidden");
    drawerEl.classList.toggle("hidden", !open);
    drawerEl.inert = !open;
    drawerEl.setAttribute("aria-hidden", String(!open));
    if (!open) {
      syncHitRegions();
      return;
    }

    const right = state.settings.anchorRight !== false;
    const gap = currentEdgeGap();
    const dm = computeDrawerMetrics(rings, diameter);
    const offset = `${diameter - dm.tuck + (right ? gap.right : gap.left)}px`;
    // Stay anchored to the same corner while the shell grows or shrinks.
    Object.assign(drawerEl.style, {
      width: `${dm.totalW}px`, height: `${dm.h}px`,
      top: state.settings.anchorTop ? `${dm.top}px` : "auto",
      bottom: state.settings.anchorTop ? "auto" : `${diameter - dm.h - dm.top}px`,
      right: right ? offset : "auto", left: right ? "auto" : offset,
      paddingRight: right ? `${dm.tuck + 8}px` : "14px",
      paddingLeft: right ? "14px" : `${dm.tuck + 8}px`,
    });
    // Retain the action nodes through radial transitions and streaming data.
    if (!drawerEl.firstElementChild) {
      drawerEl.innerHTML = `<div class="drawer-header">
        <div class="drawer-title"></div>
        <button class="drawer-btn" data-drawer-act="refresh" title="刷新全部" aria-label="刷新全部">${ICON_SVG.refresh}</button>
        <button class="drawer-btn" data-drawer-act="expand" title="展开详情" aria-label="展开详情">${ICON_SVG.expand}</button>
      </div><div class="drawer-content"></div>`;
    }
    const index = state.activeDrawer.type === "ring" ? rings.findIndex(r => r.id === state.activeDrawer.id) : -1;
    const selected = rings[index];
    const title = drawerEl.querySelector(".drawer-title");
    const content = drawerEl.querySelector(".drawer-content");
    const header = selected
      ? `<span class="drawer-dot" style="${paletteVars(selected)}"></span><span>${escHtml(displayName(selected))}</span>${selected.isStale ? '<small>缓存</small>' : ""}`
      : "额度总览";
    const rows = selected ? drawerDetail(selected) : rings.map(r => drawerOverviewRow(r, rings)).join("");
    const key = index + "|" + header + rows;
    if (key !== state.drawerKey) {
      const priorIndex = Number(content.dataset.ring);
      const switching = wasOpen && priorIndex !== index;
      const previous = wasOpen && canAnimate() ? meterWidths(content) : null;
      state.drawerKey = key;
      content.dataset.ring = String(index);
      title.innerHTML = header;
      title.title = selected ? displayName(selected) : "圆环中的账号";
      content.innerHTML = rows;
      if (switching) {
        const shift = index > priorIndex ? "translateY(5px)" : "translateY(-5px)";
        motion.from(title, { opacity: .35, transform: shift }, 155);
        motion.from(content, { opacity: .38, transform: shift }, 180);
      }
      glideMeters(content, previous, wasOpen ? 0 : 30);
    }
    content.style.cssText = selected ? paletteVars(selected) : "";
    updateTimes(content);
    syncRefreshUI();
    syncHitRegions();
  }

  drawerEl.addEventListener("click", e => {
    const action = e.target.closest("button")?.dataset.drawerAct;
    if (action === "expand") toggleExpand();
    if (action === "refresh") refreshAll();
  });

  function syncRefreshUI() {
    for (const btn of document.querySelectorAll('#btn-refresh, [data-drawer-act="refresh"]')) {
      btn.classList.toggle("refreshing", state.refreshing);
      btn.setAttribute("aria-busy", String(state.refreshing));
      btn.setAttribute("aria-disabled", String(state.refreshing));
      btn.title = state.refreshing ? "正在同步…" : "刷新全部";
    }
    if (state.mode === "expanded") updateFooter();
  }

  async function refreshAll() {
    if (!invoke || state.refreshing) return;
    state.refreshing = true;
    syncRefreshUI();
    try {
      await invoke("refresh_all", { force: true });
    } catch (_) {
      if (state.mode === "expanded") showSlotHint("刷新失败，请重试");
      else drawerEl.querySelector(".drawer-title").textContent = "刷新失败，请重试";
      state.drawerKey = "";
    } finally {
      state.refreshing = false;
      syncRefreshUI();
    }
  }

  function renderMiniDualRingSvg(snap, pal, badgeNum) {
    const uiS = Math.min(1.16, effectiveUIScale());
    const size = Math.round((28 * uiS) / 2) * 2;
    const lw = 2.6;
    const r = (size - lw) / 2;
    const cx = size / 2;
    const cy = size / 2;
    const circ = 2 * Math.PI * r;
    const isReady = snap.status === "ready";
    const fhFrac = isReady ? Math.max(0, Math.min(1, ((snap.fiveHour?.remainingPercent ?? snap.weekly?.remainingPercent ?? 0) / 100))) : 0;
    const hasSepWk = isReady && snap.fiveHour && snap.weekly;
    const wkFrac = hasSepWk ? Math.max(0, Math.min(1, snap.weekly.remainingPercent / 100)) : 0;
    const showWk = hasSepWk && wkFrac > 0.005;
    const showFh = fhFrac > 0.005;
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
        <span class="mini-ring-glyph">${marks[snap.kind] || escHtml(snap.glyph || "✦")}</span>
        ${badgeNum ? `<span class="mini-ring-badge" style="border:1px solid ${pal.c1}cc">${badgeNum}</span>` : ""}
      </div>`;
  }

  function renderCardRowHtml(snap, cards, ringIndex, slotsFull, idx, length) {
    const pinned = ringIndex !== null;
    const name = displayName(snap);
    const id = escHtml(snap.id);
    const label = escHtml(name);
    const flags = alertFlags(snap);
    const alert = flags.fh || flags.wk;
    const ready = snap.status === "ready";
    const error = snap.status === "error";
    const isLoggedOut = snap.status === "notConfigured";
    const pinLabel = pinned ? "取消圆环展示" : slotsFull ? "圆环已满，请先移除一个账号" : "添加到圆环";
    const info = displayAccountHint(snap);
    const note = snap.extraNote || "";
    const caption = snap.isStale ? (note || info) : [info, note].filter(Boolean).join(" · ");
    const plan = snap.planName;
    const showPlan = plan && !state.isSortingExpanded && !alert && !snap.isStale;
    const status = snap.isStale ? "缓存" : alert ? "低额度" : "";
    const ordinal = sameKindOrdinal(snap, cards);
    const action = (dir, disabled) => `<button class="sort-btn" data-move-id="${id}" data-move-dir="${dir}" data-move-pin="${pinned ? 1 : 0}"
      aria-label="${dir < 0 ? "上移" : "下移"} ${label}" ${disabled ? "disabled" : ""}>${dir < 0 ? ICON_SVG.up : ICON_SVG.down}</button>`;
    const msg = escHtml(snap.statusMessage || shortStatusLabel(snap.status));
    return `<article class="card-row${pinned ? "" : " unpinned"}" data-account="${id}" style="${paletteVars(snap)}">
      <div class="card-top">
        ${renderMiniDualRingSvg(snap, resolvedPalette(snap), ordinal)}
        <span class="card-name" title="${label}${plan ? " · " + escHtml(plan) : ""}">${label}</span>
        ${showPlan ? `<span class="badge" title="${escHtml(plan)}">${escHtml(plan)}</span>` : ""}
        ${status ? `<span class="status-label ${snap.isStale ? "stale" : "low"}" title="${escHtml(note || status)}">${status}</span>` : ""}
        <span class="spacer"></span>
        ${state.isSortingExpanded ? `<span class="sort-btns">${action(-1, idx === 0)}${action(1, idx === length - 1)}</span>` : ""}
        <button class="pin-pill ${!pinned && slotsFull ? "locked" : ""}" data-pin-id="${id}" title="${pinLabel}" aria-pressed="${pinned}" aria-label="${pinLabel} · ${label}">
          ${pinned ? `${ICON_SVG.ringPin} ${ringIndex + 1}` : `${ICON_SVG.ringUnpin} 上环`}
        </button>
      </div>
      ${ready ? `<div class="card-meters">
        ${snap.fiveHour ? quotaRow(snap.fiveHour, false, flags.fh, false) : ""}
        ${snap.weekly ? quotaRow(snap.weekly, true, flags.wk, false) : ""}
        </div>
        ${caption ? `<div class="card-note${snap.isStale ? " stale" : ""}" title="${escHtml([info, note].filter(Boolean).join(" · "))}">${escHtml(caption)}</div>` : ""}`
        : `<div class="card-note-row">
          <span class="card-note ${error ? "low" : ""}" title="${msg}">${msg}</span>
          ${isLoggedOut || error ? '<button class="cfg-link" data-open-cfg>配置</button>' : ""}
        </div>`}
    </article>`;
  }

  function updateFooter() {
    const status = expandedEl.querySelector(".sync-status");
    if (!status) return;
    const cards = activeCards();
    const errors = cards.filter(c => c.status === "error" || c.isStale).length;
    const pending = state.refreshing || cards.some(c => c.status === "loading");
    const message = state.slotHint || (pending ? "正在同步…" : errors ? `${errors} 个账号未同步`
      : !cards.length ? "尚未启用账号" : cards.every(c => c.status === "notConfigured") ? "请先登录" : formatUpdatedAgo(cards));
    const warn = !!state.slotHint || (!!errors && !pending);
    status.classList.toggle("stale", warn);
    status.title = message;
    const key = String(warn) + pending + message;
    if (status.dataset.key !== key) {
      status.dataset.key = key;
      status.innerHTML = `${warn ? ICON_SVG.warning : pending ? ICON_SVG.refresh : ICON_SVG.clock}<span>${escHtml(message)}</span>`;
    }
  }

  function renderExpanded() {
    if (!expandedEl.firstElementChild) {
      expandedEl.innerHTML = `<header class="exp-header">
        <div class="exp-title-area" id="exp-collapse-hit" title="拖动面板 · 单击收起">
          <svg class="exp-logo" aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke-linecap="round">
            <defs><linearGradient id="logo-g" x2="1" y2="1"><stop stop-color="#36dbbd"/><stop offset="1" stop-color="#5992ff"/></linearGradient></defs>
            <path d="M12 2a10 10 0 1 0 10 10" stroke="url(#logo-g)" stroke-width="2.8"/>
            <path d="M17.1 12a5.1 5.1 0 1 1-5.1-5.1" stroke="currentColor" stroke-width="2.6"/>
            <circle cx="19.1" cy="4.9" r="2" fill="currentColor"/>
          </svg>
          <span class="exp-title">LumaQuota</span>
        </div>
        <div class="exp-actions">
          <button class="icon-btn" id="btn-refresh" title="刷新全部" aria-label="刷新全部">${ICON_SVG.refresh}</button>
          <button class="icon-btn" id="btn-settings" title="偏好设置" aria-label="偏好设置">${ICON_SVG.settings}</button>
          <button class="icon-btn" id="btn-collapse" title="收起为悬浮球 (Esc)" aria-label="收起为悬浮球">${ICON_SVG.orb}</button>
        </div>
      </header>
      <div class="exp-cards"><div class="exp-cards-inner"></div></div>
      <footer class="exp-footer">
        <span class="sync-status" role="status"></span>
        <button id="btn-sort" class="sort-toggle"></button>
      </footer>`;
    }
    const cards = activeCards();
    const pinned = visibleRings();
    const pinnedIds = new Set(pinned.map(r => r.id));
    const others = cards.filter(c => !pinnedIds.has(c.id));
    const full = pinned.length >= ringCap();
    if (cards.length < 2) state.isSortingExpanded = false;
    const scroll = expandedEl.querySelector(".exp-cards");
    const inner = scroll.firstElementChild;
    const sort = document.getElementById("btn-sort");
    sort.hidden = cards.length < 2 || !!state.slotHint;
    const sorting = state.isSortingExpanded;
    sort.setAttribute("aria-pressed", String(sorting));
    sort.innerHTML = sorting ? `${ICON_SVG.check} 完成排序` : `${ICON_SVG.sort} 调整顺序`;
    expandedEl.style.width = `${expandedCardWidth() - 2}px`;
    expandedEl.classList.toggle("dense", cards.length >= 4);
    const heading = text => `<div class="section-divider">${text}</div>`;
    const rows = cards.length ? [
      others.length && pinned.length ? heading(`圆环展示 · ${pinned.length}/${ringCap()}`) : "",
      ...pinned.map((c, i) => renderCardRowHtml(c, cards, i, full, i, pinned.length)),
      others.length ? heading("未上环 · 不触发提醒") : "",
      ...others.map((c, i) => renderCardRowHtml(c, cards, null, full, i, others.length)),
    ] : [`<div class="empty-card"><strong>还没有启用的账号</strong><button class="cfg-link" data-open-cfg>前往偏好设置</button></div>`];

    // Reconcile by account so unrelated platform updates leave the other rows,
    // keyboard focus, hover timers and the scroll container intact.
    const old = new Map([...inner.children].map(el => [el._markup, el]));
    const opening = expandedEl.classList.contains("inactive");
    const priorRows = new Map();
    if (canAnimate() && (!opening || Number(getComputedStyle(expandedEl).opacity) > 0)) {
      const origin = inner.getBoundingClientRect().top;
      for (const row of inner.querySelectorAll("[data-account]")) {
        priorRows.set(row.dataset.account, {
          top: row.getBoundingClientRect().top - origin,
          meters: meterWidths(row),
          row,
        });
      }
    }
    const keep = new Set();
    const focus = document.activeElement;
    const focusedRow = focus?.closest("[data-account]");
    const focusIndex = focusedRow ? [...focusedRow.querySelectorAll("button")].indexOf(focus) : -1;
    const scrollTop = scroll.scrollTop;
    let next = inner.firstElementChild;
    for (const html of rows.filter(Boolean)) {
      let row = old.get(html);
      if (!row) {
        const template = document.createElement("template");
        template.innerHTML = html;
        row = template.content.firstElementChild;
        row._markup = html;
      }
      keep.add(row);
      if (row !== next) inner.insertBefore(row, next);
      next = row.nextElementSibling;
    }
    for (const row of [...inner.children]) {
      if (!keep.has(row)) row.remove();
    }
    syncRefreshUI();
    updateTimes(inner);

    const headerH = expandedEl.querySelector(".exp-header").offsetHeight;
    const footerH = expandedEl.querySelector(".exp-footer").offsetHeight;
    const nextH = Math.min(maxExpandedCardHeight(), Math.ceil(headerH + inner.getBoundingClientRect().height + footerH + 2));
    const resized = state.measuredExpandedH !== nextH;
    state.measuredExpandedH = nextH;
    // Hold the content at its final size. Only the outer shell is animated,
    // so wrapping and scrollbar layout don't change on every frame.
    expandedEl.style.height = `${nextH - 2}px`;
    // The opening render sets both dimensions and the transition together.
    if (state.mode === "expanded" && !opening) {
      shellEl.style.height = `${nextH}px`;
      if (resized) syncWindowBounds();
      else syncHitRegions();
    }
    scroll.scrollTop = scrollTop;
    if (canAnimate()) {
      const origin = inner.getBoundingClientRect().top;
      for (const row of inner.querySelectorAll("[data-account]")) {
        const prior = priorRows.get(row.dataset.account);
        if (prior?.row === row) continue;
        if (prior) {
          const dy = Math.round(prior.top - (row.getBoundingClientRect().top - origin));
          if (dy) motion.from(row, { transform: `translateY(${dy}px)` }, 240);
        }
        glideMeters(row, prior?.meters, opening && !prior ? 125 : 0);
      }
    }
    if (focusedRow && focusIndex >= 0 && document.activeElement !== focus) {
      const row = [...keep].find(el => el.dataset.account === focusedRow.dataset.account);
      const buttons = row?.querySelectorAll("button");
      const target = buttons?.[focusIndex];
      (target?.disabled ? row?.querySelector("button:enabled") : target)?.focus({ preventScroll: true });
    }
  }

  expandedEl.addEventListener("click", async e => {
    const btn = e.target.closest("button");
    if (!btn) return;
    try {
      if (btn.id === "btn-sort") {
        state.isSortingExpanded = !state.isSortingExpanded;
        renderExpanded();
      } else if (btn.id === "btn-refresh") {
        await refreshAll();
      } else if (btn.id === "btn-collapse") {
        toggleExpand();
      } else if (btn.id === "btn-settings" || btn.hasAttribute("data-open-cfg")) {
        await invoke("open_settings_window");
      } else if (btn.hasAttribute("data-reset")) {
        state.showResetTime = !state.showResetTime;
        expandedEl.classList.toggle("absolute-time", state.showResetTime);
        updateTimes(expandedEl);
        for (const label of expandedEl.querySelectorAll(".bar-reset span")) {
          motion.from(label, { opacity: .3, transform: "translateY(2px)" }, 165);
        }
      } else if (btn.dataset.pinId) {
        await toggleRingPin(btn.dataset.pinId);
      } else if (btn.dataset.moveId) {
        await moveInDisplayGroup(btn.dataset.moveId, Number(btn.dataset.moveDir), btn.dataset.movePin === "1");
      }
    } catch (_) {
      showSlotHint(btn.id === "btn-settings" || btn.hasAttribute("data-open-cfg") ? "无法打开设置" : "未能保存更改，请重试");
    }
  });

  function render() {
    if (!state.settings) return;
    const rings = visibleRings();
    const d = orbDiameter(rings.length);
    const sH = sliverHeight(rings.length);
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

    const expanded = state.mode === "expanded";
    shellEl.tabIndex = expanded ? -1 : 0;
    shellEl.setAttribute("role", expanded ? "group" : "button");
    shellEl.setAttribute("aria-label", expanded ? "额度详情" : "展开 LumaQuota 额度详情");
    shellEl.setAttribute("aria-expanded", String(expanded));
    expandedEl.inert = !expanded;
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

    shellEl.style.setProperty("--dial-size", `${d - 2}px`);
    shellEl.style.setProperty("--sliver-height", `${sH - 2}px`);
    shellEl.style.width = `${w}px`;
    shellEl.style.height = `${h}px`;
    shellEl.style.borderRadius = `${r}px`;

    const alerting = hasAnyAlert() && state.mode !== "expanded";
    shellEl.className = `shell mode-${state.mode} ${rings.length === 1 && state.mode === "orb" ? "single-hover" : ""} ${alerting ? "alert-breathing" : ""}`;

    sliverEl.className = `layer sliver-layer ${state.mode === "sliver" ? "" : "inactive"}`;
    orbEl.className = `layer orb-layer ${state.mode === "orb" ? "" : (state.mode === "expanded" ? "expanding" : "tucking")}`;
    expandedEl.classList.toggle("inactive", state.mode !== "expanded");

    renderSliver(rings);
    renderOrb(rings, d);
    renderDrawer(rings, d);
    syncHitRegions();
  }

  async function setMode(nextMode) {
    if (state.mode === nextMode) return;
    cancelHover();
    clearTimeout(state.ackTimer);
    wrapEl.dataset.from = state.mode;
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
    if (e.button !== 0 || e.target.closest("button") || e.target.classList.contains("exp-cards")) return;
    downPt = {
      x: e.clientX, y: e.clientY, id: e.pointerId,
      toggle: state.mode !== "expanded" || !!e.target.closest("#exp-collapse-hit"),
    };
    shellEl.setPointerCapture(e.pointerId);
  });

  window.addEventListener("pointermove", async (e) => {
    if (!downPt || state.dragging || downPt.id !== e.pointerId) return;
    if (!(e.buttons & 1)) { downPt = null; return; }
    if (Math.hypot(e.clientX - downPt.x, e.clientY - downPt.y) >= 4) {
      downPt = null;
      state.dragging = true;
      cancelHover();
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

  window.addEventListener("pointerup", e => {
    if (!downPt || e.pointerId !== downPt.id) return;
    const click = downPt.toggle && !state.dragging && Math.hypot(e.clientX - downPt.x, e.clientY - downPt.y) < 4;
    downPt = null;
    if (click) toggleExpand();
  });

  for (const type of ["blur", "pointercancel", "lostpointercapture"]) {
    window.addEventListener(type, () => { downPt = null; });
  }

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
    cancelHover();
    scheduleDrawerClose();
    scheduleEdgeRetract();
  });

  function cancelHover() {
    clearTimeout(state.hoverTimer);
    state.pendingHover = null;
    state.lastMouseEvent = null;
  }

  function selectTarget(target) {
    if (state.mode !== "orb" || state.dragging || state.isContextMenuOpen) return;
    clearTimeout(state.drawerTimer);
    state.activeDrawer = target;
    const rings = visibleRings();
    const d = orbDiameter(rings.length);
    renderOrb(rings, d);
    renderDrawer(rings, d);
    clearTimeout(state.ackTimer);
    state.ackTimer = setTimeout(() => {
      if (target.type === "ring") acknowledgeProvider(target.id);
      else acknowledgeAll();
    }, 240);
  }

  // During peek the native hit region already covers the dial, but the
  // element itself may not have reached the cursor yet.
  function queueOrbHover(clientX, clientY) {
    if (state.mode !== "orb" || state.dragging || state.isContextMenuOpen) return;
    state.lastMouseEvent = { clientX, clientY };
    if (state.mouseRafPending) return;
    state.mouseRafPending = true;
    requestAnimationFrame(() => {
      state.mouseRafPending = false;
      const ev = state.lastMouseEvent;
      if (!ev || state.dragging || state.mode !== "orb" || !orbEl._metrics || orbEl._metrics.ringMetrics.length < 2) return;
      const { cx, cy, ringMetrics, innerR, diameter } = orbEl._metrics;
      const { shellLeft, shellTop } = shellLayout(diameter, diameter);
      const dx = ev.clientX - shellLeft - cx;
      const dist = Math.hypot(dx, ev.clientY - shellTop - cy);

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
      if (!nextTarget || prevKey === nextKey) {
        cancelHover();
        return;
      }
      if (state.pendingHover === nextKey) return;
      cancelHover();
      // Briefly keep the selected account when crossing other rings on the
      // way to the drawer. The opposite half of the dial reacts immediately.
      const towardDrawer = dx * (state.settings.anchorRight ? -1 : 1) > 0;
      if (prevKey && towardDrawer && nextTarget.type === "ring") {
        state.pendingHover = nextKey;
        state.hoverTimer = setTimeout(() => {
          state.pendingHover = null;
          selectTarget(nextTarget);
        }, 115);
      } else {
        selectTarget(nextTarget);
      }
    });
  }

  window.addEventListener("mousemove", e => {
    if (!drawerEl.contains(e.target) && !e.buttons) queueOrbHover(e.clientX, e.clientY);
  });

  drawerEl.addEventListener("mouseenter", () => {
    if (!state.activeDrawer) return;
    cancelHover();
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
    cancelHover();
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
    if (e.key === "Escape" && state.mode === "expanded") {
      toggleExpand();
      shellEl.focus({ preventScroll: true });
    } else if ((e.key === "Enter" || e.key === " ") && e.target === shellEl && state.mode !== "expanded") {
      e.preventDefault();
      toggleExpand();
      document.getElementById("btn-refresh")?.focus({ preventScroll: true });
    }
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

    // Subscribe before requesting the initial snapshot. A fast local provider
    // can finish between get_state and the first positioning round-trip.
    let earlyPayload;
    if (listen) {
      await listen("lumaquota://state", async ({ payload }) => {
        if (!state.settings) {
          earlyPayload = payload;
          return;
        }
        state.settings = payload.settings;
        motion.setMode(state.settings.motionMode);
        state.snapshots = payload.snapshots || {};
        state.cachedIds = new Set(payload.cachedIds || []);
        evaluateAlerts();
        const rings = visibleRings();
        const lostRing = state.activeDrawer?.type === "ring" && !rings.some(r => r.id === state.activeDrawer.id);
        if (state.mode !== "orb" || rings.length < 2 || lostRing) {
          cancelHover();
          state.activeDrawer = null;
          state.isHoverDrawer = false;
        }
        if (state.mode === "sliver" && (!state.settings.edgeAutoHideEnabled || state.settings.dockedEdge === "none")) {
          state.mode = "orb";
        }
        render();
        if (!state.dragging) await syncWindowBounds();
      });
    }
    const initial = await invoke("get_state");
    const payload = earlyPayload || initial;
    earlyPayload = null;
    state.settings = payload.settings;
    state.snapshots = payload.snapshots || {};
    state.cachedIds = new Set(payload.cachedIds || []);
    state.mode = (state.settings.edgeAutoHideEnabled && state.settings.dockedEdge !== "none") ? "sliver" : "orb";
    evaluateAlerts(false);
    await syncWindowBounds();
    render();
    // Paint the initial layout without a transition from the empty canvas.
    shellEl.getBoundingClientRect();
    motion.setMode(state.settings.motionMode);
    await invoke("show_widget").catch(() => {});

    if (listen) {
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
        cancelHover();
        scheduleDrawerClose();
        scheduleEdgeRetract();
      });

      // Native Win32 cursor entry backup: ensures 14px screen-edge sliver peeks reliably even on a single-pixel edge bump!
      await listen("lumaquota://cursor-entered", ({ payload }) => {
        if (state.dragging || state.isContextMenuOpen) return;
        if (state.mode === "sliver") {
          state.isHoverOrb = true;
          clearTimeout(state.retractTimer);
          clearTimeout(state.peekTimer);
          state.peekTimer = setTimeout(() => {
            if (state.isHoverOrb && state.mode === "sliver") setMode("orb");
          }, 40);
        } else if (state.mode === "orb" && payload) {
          queueOrbHover(payload.x, payload.y);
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

    // A time tick must never replace a focused control or reset scroll.
    setInterval(() => {
      if (state.mode === "orb") {
        if (state.activeDrawer) updateTimes(drawerEl);
        const mode = state.settings.orbCenterDisplayMode;
        if (mode === "clock" || mode === "soonestReset" || mode === "lowestQuota") {
          const rings = visibleRings();
          if (rings.length >= 2) renderOrb(rings, orbDiameter(rings.length));
        }
      } else if (state.mode === "expanded") {
        updateTimes(expandedEl);
        updateFooter();
      }
    }, 15000);
  }

  boot();
})();
