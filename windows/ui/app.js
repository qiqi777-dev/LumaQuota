(() => {
  const tauri = window.__TAURI__;
  const invoke = tauri?.core?.invoke;
  const listen = tauri?.event?.listen;
  const getCurrentWindow = tauri?.window?.getCurrentWindow;

  // Harmonious 4-variant brand color families (variant 0 = classic brand color; 1..3 = sibling accounts of same platform)
  const THEME_VARIANTS = {
    auroraCyan: [
      { c1: "#28e8b5", c2: "#1fd6e0", c3: "#3db8fa", wk: "#1fd6e0", light: false },
      { c1: "#4dc7ff", c2: "#61a3ff", c3: "#3ddbf5", wk: "#61a3ff", light: false },
      { c1: "#1aa8ad", c2: "#38e6c2", c3: "#24f094", wk: "#38e6c2", light: false },
      { c1: "#8fedff", c2: "#57d6fa", c3: "#70f5e0", wk: "#57d6fa", light: false },
    ],
    terracottaOrange: [
      { c1: "#ff994d", c2: "#fa7329", c3: "#ff8a3d", wk: "#fa7329", light: false },
      { c1: "#ffc257", c2: "#ff9433", c3: "#ffb347", wk: "#ff9433", light: false },
      { c1: "#ff8a5c", c2: "#f5574d", c3: "#ff7861", wk: "#f5574d", light: false },
      { c1: "#ffad85", c2: "#fa8561", c3: "#ffc28f", wk: "#fa8561", light: false },
    ],
    pearlWhite: [
      { c1: "#fcffff", c2: "#d6e6fa", c3: "#f5faff", wk: "#d6e6fa", light: true },
      { c1: "#c7e8ff", c2: "#9eccfa", c3: "#d6f0ff", wk: "#9eccfa", light: true },
      { c1: "#fcedcc", c2: "#ebd9b8", c3: "#fff2d6", wk: "#ebd9b8", light: true },
      { c1: "#e0dbff", c2: "#c2c7f5", c3: "#ebe6ff", wk: "#c2c7f5", light: true },
    ],
    electricIndigo: [
      { c1: "#ad8fff", c2: "#7a8fff", c3: "#6bb3ff", wk: "#7a8fff", light: false },
      { c1: "#d18fff", c2: "#ad70fa", c3: "#db9eff", wk: "#ad70fa", light: false },
      { c1: "#85c2ff", c2: "#528afa", c3: "#66adff", wk: "#528afa", light: false },
      { c1: "#c2b3ff", c2: "#8fa3ff", c3: "#b3ccff", wk: "#8fa3ff", light: false },
    ],
    emeraldGreen: [
      { c1: "#29eb9e", c2: "#14c78f", c3: "#29eb9e", wk: "#14c78f", light: false },
      { c1: "#61f585", c2: "#2ed670", c3: "#61f585", wk: "#2ed670", light: false },
      { c1: "#14bdb8", c2: "#1fe0c7", c3: "#14bdb8", wk: "#1fe0c7", light: false },
      { c1: "#8af5c2", c2: "#3ddba8", c3: "#8af5c2", wk: "#3ddba8", light: false },
    ],
    rosePink: [
      { c1: "#ff6b9e", c2: "#f5427a", c3: "#ff6b9e", wk: "#f5427a", light: false },
      { c1: "#ff8fc2", c2: "#f061a8", c3: "#ff8fc2", wk: "#f061a8", light: false },
      { c1: "#eb3d5c", c2: "#ff6b75", c3: "#eb3d5c", wk: "#ff6b75", light: false },
      { c1: "#eb7adb", c2: "#cc52bd", c3: "#eb7adb", wk: "#cc52bd", light: false },
    ],
    amberGold: [
      { c1: "#ffd64d", c2: "#faa81f", c3: "#ffd64d", wk: "#faa81f", light: false },
      { c1: "#ffeb75", c2: "#f5c733", c3: "#ffeb75", wk: "#f5c733", light: false },
      { c1: "#f5851f", c2: "#ffb33d", c3: "#f5851f", wk: "#ffb33d", light: false },
      { c1: "#ffdb94", c2: "#f5b357", c3: "#ffdb94", wk: "#f5b357", light: false },
    ],
  };

  const state = {
    settings: null,
    snapshots: {},
    cachedIds: new Set(),
    mode: "orb", // "sliver" | "orb" | "expanded"
    hoverTarget: null,
    activeDrawer: null,
    isHoverOrb: false,
    isHoverDrawer: false,
    isSortingExpanded: false,
    slotHint: null,
    slotHintTimer: null,
    unackAlertKeys: new Set(),
    ackAlertKeys: new Set(),
    previewAlertIds: new Set(),
    peekTimer: null,
    retractTimer: null,
    drawerTimer: null,
    drawerShrinkTimer: null,
    drawerClosing: false,
    ackTimer: null,
    dragging: false,
    boundsQueue: Promise.resolve(),
    lastOrbKey: "",
    lastSliverKey: "",
    monitorScale: window.devicePixelRatio || 1,
    monitorLogicalW: screen.availWidth || 1920,
    monitorLogicalH: screen.availHeight || 1080,
    mouseRafPending: false,
    lastMouseEvent: null,
  };

  const stageEl = document.getElementById("stage");
  const shellEl = document.getElementById("shell");
  const drawerEl = document.getElementById("drawer");
  const sliverEl = document.getElementById("sliver-layer");
  const orbEl = document.getElementById("orb-layer");
  const expandedEl = document.getElementById("expanded-layer");
  const ctxMenuEl = document.getElementById("ctx-menu");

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
    if (mode === "large") return 1.22;
    // Auto resolution & DPI adaptation
    if (state.monitorLogicalW >= 3200 && state.monitorLogicalH >= 1700) return 1.18;
    if (state.monitorLogicalW >= 2400 && state.monitorLogicalH >= 1300) return 1.10;
    if (state.monitorScale <= 1.15 && state.monitorLogicalH >= 860) return 1.06;
    return 1.0;
  }

  function snapPixel(val, scale) {
    const s = Math.max(1, scale || state.monitorScale || 1);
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
    return `${Math.max(1, m)}m`;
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

  function resolvedPalette(snap) {
    const baseVariants = THEME_VARIANTS[snap.themeColor] || THEME_VARIANTS.auroraCyan;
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
    return Math.round(base * effectiveUIScale());
  }

  function sliverHeight(ringCount) {
    const c = Math.max(1, Math.min(4, ringCount));
    const base = c === 1 ? 56 : c === 2 ? 64 : c === 3 ? 70 : 76;
    return Math.round(base * effectiveUIScale());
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

  // Strict "unpin first, then pin" workflow (auto-contracts remaining rings)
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

  // MARK: - Serialized Pixel-Snapped Window Geometry Sync

  function syncWindowBounds() {
    state.boundsQueue = state.boundsQueue.then(() => syncWindowBoundsImpl()).catch(() => {});
    return state.boundsQueue;
  }

  async function syncWindowBoundsImpl() {
    if (!invoke || !getCurrentWindow || !state.settings) return;
    const win = getCurrentWindow();
    const monitor = await win.currentMonitor();
    const scale = monitor?.scaleFactor || window.devicePixelRatio || 1;
    const monW = (monitor?.size?.width || screen.availWidth * scale) / scale;
    const monH = (monitor?.size?.height || screen.availHeight * scale) / scale;
    const monX = (monitor?.position?.x || 0) / scale;
    const monY = (monitor?.position?.y || 0) / scale;

    state.monitorScale = scale;
    state.monitorLogicalW = monW;
    state.monitorLogicalH = monH;

    const uiS = effectiveUIScale();
    document.documentElement.style.setProperty("--ui-scale", String(uiS));

    const s = state.settings;
    const rings = visibleRings();
    const d = orbDiameter(rings.length);
    const sH = sliverHeight(rings.length);
    const pad = 16;

    let contentW = d;
    let contentH = d;
    if (state.mode === "sliver") {
      contentW = 14;
      contentH = sH;
    } else if (state.mode === "expanded") {
      contentW = Math.round(312 * uiS);
      const cards = activeCards();
      const hasSplit = cards.length > rings.length;
      const maxH = Math.min(540, Math.max(240, Math.floor(monH - 48)));
      const estH = Math.min(maxH, Math.max(132, Math.round((98 + (hasSplit ? 46 : 0) + Math.max(1, cards.length) * 92) * uiS)));
      contentH = estH;
    } else if ((state.activeDrawer || state.drawerClosing) && rings.length >= 2) {
      contentW = d + Math.round(192 * uiS);
      contentH = d;
    }

    const winW = Math.ceil(contentW + pad * 2);
    const winH = Math.ceil(contentH + pad * 2);

    let ax = s.anchorX ?? (monX + monW - 24);
    let ay = s.anchorY ?? (monY + 120);
    if (s.edgeAutoHideEnabled && s.dockedEdge === "right") ax = monX + monW;
    if (s.edgeAutoHideEnabled && s.dockedEdge === "left") ax = monX;

    let x = s.anchorRight ? (ax - winW + pad) : (ax - pad);
    let y = s.anchorTop ? (ay - pad) : (ay - winH + pad);

    // Clamp both expanded AND floating orb onscreen (only edge sliver sits flush on screen edge)
    if (state.mode === "expanded" || (state.mode === "orb" && s.dockedEdge === "none")) {
      x = Math.max(monX + 6 - pad, Math.min(monX + monW - winW + pad - 6, x));
      y = Math.max(monY + 6 - pad, Math.min(monY + monH - winH + pad - 6, y));
    }

    await invoke("set_widget_bounds", {
      x: snapPixel(x, scale),
      y: snapPixel(y, scale),
      width: winW,
      height: winH
    });
  }

  // MARK: - Persistent-DOM 120Hz+ SVG Concentric Rings Renderer (Zero innerHTML Thrash!)

  function renderOrb(rings, diameter) {
    const count = rings.length;
    const uiS = effectiveUIScale();
    const focusedId = state.activeDrawer?.type === "ring" ? state.activeDrawer.id : null;

    if (count === 0) {
      state.lastOrbKey = "empty";
      orbEl.innerHTML = `<div class="orb-center"><div style="font-size:16px;opacity:.70">+</div><div style="font-size:9.5px;opacity:.65">配置平台</div></div>`;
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

    const structureKey = `${diameter}|${rings.map((r) => `${r.id}:${r.themeColor}:${r.status === "ready" ? 1 : 0}:${resolvedPalette(r).styleVariant}`).join(",")}`;
    const ringMetrics = rings.map((snap, idx) => ({
      id: snap.id,
      r: Math.max(12 * uiS, outerR - idx * (specs.lw + specs.gap)),
      lw: specs.lw,
      gap: specs.gap
    }));

    if (state.lastOrbKey !== structureKey) {
      state.lastOrbKey = structureKey;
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
        ringPaths += `
          <g class="ring-group" data-ring-id="${escHtml(snap.id)}">
            <circle cx="${cx}" cy="${cy}" r="${r.toFixed(2)}" fill="none" stroke="rgba(255,255,255,0.11)" stroke-width="${specs.lw.toFixed(2)}" ${isReady ? "" : 'stroke-dasharray="3 4"'}/>
            <circle class="ring-arc ring-wk" cx="${cx}" cy="${cy}" r="${r.toFixed(2)}" fill="none" stroke="${pal.wk}" stroke-opacity="0.34" stroke-width="${specs.lw.toFixed(2)}" stroke-linecap="round" stroke-dasharray="0 9999" transform="rotate(-90 ${cx} ${cy})"/>
            <circle class="ring-arc ring-fh" cx="${cx}" cy="${cy}" r="${r.toFixed(2)}" fill="none" stroke="url(#g-${idx})" stroke-width="${specs.lw.toFixed(2)}" stroke-linecap="round" stroke-dasharray="0 9999" transform="rotate(-90 ${cx} ${cy})"/>
            ${pal.styleVariant >= 1 ? `<circle class="ring-arc ring-sheen" cx="${cx}" cy="${cy}" r="${r.toFixed(2)}" fill="none" stroke="${sheenColor}" stroke-width="${(pal.styleVariant === 3 ? 1.15 : 0.95).toFixed(2)}" stroke-linecap="round" stroke-dasharray="0 9999" transform="rotate(-90 ${cx} ${cy})"/>` : ""}
            ${pal.styleVariant >= 2 ? `<circle class="ring-tip" cx="${cx}" cy="${cy}" r="${(specs.lw * 0.19).toFixed(2)}" fill="${pal.light ? "#263854" : "#ffffff"}" opacity="0"/>` : ""}
            <circle class="ring-pip" cx="${cx}" cy="${cy}" r="${(specs.lw * 0.24).toFixed(2)}" fill="${pal.light ? "#1e2736" : "#ffffff"}" opacity="0"/>
          </g>`;
      });

      const centerHtml = count === 1
        ? `<div class="orb-center"><div class="orb-brand"></div><div class="orb-pct"></div><div class="orb-wk"></div></div>`
        : `<div class="orb-center"><div class="jewel-dot"></div></div>`;

      orbEl.innerHTML = `<svg class="orb-svg" width="${diameter}" height="${diameter}" viewBox="0 0 ${diameter} ${diameter}"><defs>${defs}</defs>${ringPaths}</svg>${centerHtml}`;
    }

    // Smooth in-place GPU attribute updates (preserves 120Hz+ CSS transitions on opacity, transform, stroke-dasharray!)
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

      g.classList.toggle("hovered", focusedId === snap.id);
      g.classList.toggle("dimmed", !!focusedId && focusedId !== snap.id && !flashing);
      g.classList.toggle("alert-breathing", flashing);

      const wkEl = g.querySelector(".ring-wk");
      if (wkEl) {
        wkEl.setAttribute("stroke-dasharray", hasSepWk && wkFrac > 0.005 ? `${(circ * wkFrac).toFixed(2)} ${circ.toFixed(2)}` : `0 ${circ.toFixed(2)}`);
        wkEl.setAttribute("stroke-opacity", focusedId === snap.id ? "0.44" : "0.34");
      }

      const fhEl = g.querySelector(".ring-fh");
      if (fhEl) {
        fhEl.setAttribute("stroke-dasharray", fhFrac > 0.005 ? `${(circ * fhFrac).toFixed(2)} ${circ.toFixed(2)}` : `0 ${circ.toFixed(2)}`);
        fhEl.style.filter = `drop-shadow(0 0 ${flashing ? 5.5 : (focusedId === snap.id ? 5 : 3.5)}px ${flashing ? "#ff4257" : pal.c1}88)`;
      }

      const sheenEl = g.querySelector(".ring-sheen");
      if (sheenEl) {
        sheenEl.setAttribute("stroke-dasharray", fhFrac > 0.005 ? `${(circ * fhFrac).toFixed(2)} ${circ.toFixed(2)}` : `0 ${circ.toFixed(2)}`);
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
        pctEl.textContent = only.status === "ready" ? `${fhVal}%` : "--";
        pctEl.style.color = fl.fh ? "#ff5c6c" : "#fff";
      }
      if (wkLabelEl) {
        if (wkVal !== null && only.fiveHour) {
          wkLabelEl.textContent = `周${wkVal}%`;
          wkLabelEl.style.color = fl.wk ? "#ff5c6c" : pal.wk;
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
    const hole = Math.max(24, (ringMetrics[ringMetrics.length - 1].r - specs.lw / 2) * 2);
    const spacious = hole >= 42;
    const mode = state.settings?.orbCenterDisplayMode || "lowestQuota";
    const isCenterHover = state.activeDrawer?.type === "center";
    const hoveredSnap = focusedId ? rings.find((r) => r.id === focusedId) : null;

    if (isCenterHover) {
      centerEl.innerHTML = `<div style="width:22px;height:22px;border-radius:50%;background:rgba(255,255,255,.14);display:flex;align-items:center;justify-content:center;font-size:10px;color:rgba(255,255,255,.90)">⊞</div>`;
      return;
    }

    const ready = rings.filter((r) => r.status === "ready");
    const lowest = ready.reduce((best, r) => {
      const p = r.fiveHour?.remainingPercent ?? r.weekly?.remainingPercent ?? 100;
      const bp = best ? (best.fiveHour?.remainingPercent ?? best.weekly?.remainingPercent ?? 100) : 101;
      return p < bp ? r : best;
    }, null) || rings[0];

    const renderQuota = (target) => {
      const pal = resolvedPalette(target);
      const fl = alertFlags(target);
      const flash = isFlashing(target.id);
      const val = target.status === "ready" ? `${Math.round(target.fiveHour?.remainingPercent ?? target.weekly?.remainingPercent ?? 0)}%` : "--";
      const code = compactRingCode(target, rings);
      const rst = formatReset(target.fiveHour?.resetIso || target.weekly?.resetIso);
      const sub = hoveredSnap ? (rst || "当前") : (rst || "最低");
      centerEl.innerHTML = `<div class="orb-center-multi">
        ${hole >= 35 ? `<div class="orb-center-code" style="color:${pal.c1}">${escHtml(code)}</div>` : ""}
        <div class="orb-center-val" style="font-size:${spacious ? "12.5px" : "10.5px"};color:${flash || fl.fh || fl.wk ? "#ff5c6c" : "#fff"}">${val}</div>
        ${spacious ? `<div class="orb-center-sub">${escHtml(sub)}</div>` : ""}
      </div>`;
    };

    if (mode === "minimalDot") {
      const alertAny = hasAnyAlert();
      const belowAny = rings.some((r) => { const f = alertFlags(r); return f.fh || f.wk; });
      const hovPal = hoveredSnap ? resolvedPalette(hoveredSnap) : null;
      centerEl.innerHTML = `<div class="jewel-dot ${alertAny || belowAny ? "alert" : ""} ${alertAny ? "breathing" : ""}" style="${!alertAny && !belowAny && hovPal ? `background:${hovPal.c1};width:5px;height:5px;box-shadow:0 0 6px ${hovPal.c1}` : ""}"></div>`;
      return;
    }

    if (mode === "brandBadge") {
      if (hoveredSnap) {
        const pal = resolvedPalette(hoveredSnap);
        centerEl.innerHTML = `<div style="font-size:${spacious ? "15px" : "12px"};font-weight:800;color:${pal.c1};text-shadow:0 0 8px ${pal.c1}">${escHtml(hoveredSnap.glyph || "✦")}</div>`;
      } else if (hasAnyAlert()) {
        centerEl.innerHTML = `<div class="jewel-dot alert breathing" style="width:7px;height:7px"></div>`;
      } else {
        const dots = rings.slice(0, 4).map((r) => `<span style="background:${resolvedPalette(r).c1};box-shadow:0 0 5px ${resolvedPalette(r).c1}"></span>`).join("");
        centerEl.innerHTML = `<div class="orb-center-dots">${dots}</div>`;
      }
      return;
    }

    if (mode === "clock") {
      if (hoveredSnap) { renderQuota(hoveredSnap); return; }
      const alertSnap = rings.find((r) => isFlashing(r.id));
      if (alertSnap) { renderQuota(alertSnap); return; }
      const now = new Date();
      const hhmm = `${String(now.getHours()).padStart(2, "0")}:${String(now.getMinutes()).padStart(2, "0")}`;
      const dots = spacious ? `<div class="orb-center-dots">${rings.slice(0, 4).map((r) => `<span style="background:${resolvedPalette(r).c1};opacity:${r.status === "ready" ? 0.92 : 0.35}"></span>`).join("")}</div>` : "";
      centerEl.innerHTML = `<div class="orb-center-multi"><div class="orb-center-val" style="font-size:${spacious ? "11.5px" : "9.8px"}">${hhmm}</div>${dots}</div>`;
      return;
    }

    if (mode === "soonestReset") {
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
        const pct = Math.round(best.snap.fiveHour?.remainingPercent ?? best.snap.weekly?.remainingPercent ?? 0);
        centerEl.innerHTML = `<div class="orb-center-multi">
          ${spacious ? `<div class="orb-center-code" style="color:${pal.c1}">↻ ${escHtml(compactRingCode(best.snap, rings))}</div>` : ""}
          <div class="orb-center-val" style="font-size:${spacious ? "10.5px" : "9.2px"}">${escHtml(best.text)}</div>
          ${spacious ? `<div class="orb-center-sub">${pct}%</div>` : ""}
        </div>`;
        return;
      }
    }

    renderQuota(hoveredSnap || lowest);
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
    const uiS = effectiveUIScale();

    drawerEl.classList.toggle("slide-left", dockRight);
    drawerEl.classList.toggle("slide-right", !dockRight);

    if (!open) {
      drawerEl.classList.add("hidden");
      drawerEl.setAttribute("aria-hidden", "true");
      state.lastDrawerMode = "";
      return;
    }

    drawerEl.classList.remove("hidden");
    drawerEl.setAttribute("aria-hidden", "false");

    const hasLongCode = rings.some((r) => compactRingCode(r, rings).length > 3);
    const dW = Math.round((state.activeDrawer.type === "center" ? (hasLongCode ? 174 : 164) : 158) * uiS);
    const dH = Math.min(diameter - 4, Math.round((state.activeDrawer.type === "center" ? (36 + rings.length * 18.5) : 88) * uiS));
    drawerEl.style.width = `${dW + 20}px`;
    drawerEl.style.height = `${dH}px`;
    drawerEl.style.top = `${Math.round(16 + (diameter - dH) / 2)}px`;

    if (dockRight) {
      drawerEl.style.right = `${16 + diameter - 22}px`;
      drawerEl.style.left = "auto";
      drawerEl.style.paddingRight = "28px";
      drawerEl.style.paddingLeft = "12px";
    } else {
      drawerEl.style.left = `${16 + diameter - 22}px`;
      drawerEl.style.right = "auto";
      drawerEl.style.paddingLeft = "28px";
      drawerEl.style.paddingRight = "12px";
    }

    if (state.activeDrawer.type === "ring") {
      const snap = rings.find((r) => r.id === state.activeDrawer.id) || rings[0];
      const pal = resolvedPalette(snap);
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
        if (fhBarEl) { fhBarEl.style.width = `${Math.round(mainWin.remainingPercent)}%`; fhBarEl.style.background = pal.c1; }
        if (wkBarEl) {
          wkBarEl.style.width = fh && wk ? `${Math.round(wk.remainingPercent)}%` : "0%";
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
        return;
      }

      const popCls = modeChanged ? "drawer-mode-pop" : "";
      if (snap.status === "ready" && mainWin) {
        drawerEl.innerHTML = `<div class="drawer-single-ready ${popCls}">
          <div class="drawer-header">
            <span class="drawer-dot" style="background:${pal.c1};box-shadow:0 0 6px ${pal.c1}"></span>
            <span class="drawer-title">${escHtml(displayName(snap))}</span>
          </div>
          <div class="drawer-main">
            <span class="drawer-big">${Math.round(mainWin.remainingPercent)}%</span>
            <span class="drawer-tag" style="color:${pal.c1}">${escHtml(mainWin.label)}</span>
            <span class="drawer-reset drawer-reset-main">${escHtml(formatReset(mainWin.resetIso))}</span>
          </div>
          <div class="drawer-mini-track" style="margin:3px 0 2px">
            <div class="drawer-mini-wk" style="width:${fh && wk ? Math.round(wk.remainingPercent) : 0}%;background:${pal.wk}"></div>
            <div class="drawer-mini-fh" style="width:${Math.round(mainWin.remainingPercent)}%;background:${pal.c1}"></div>
          </div>
          <div class="drawer-sub" style="display:${fh && wk ? "flex" : "none"}">
            <span style="color:rgba(255,255,255,.68)">周额度</span>
            <span class="drawer-wk-pct" style="font-weight:700;color:${pal.wk}">${wk ? Math.round(wk.remainingPercent) + "%" : ""}</span>
            <span class="drawer-reset drawer-reset-wk">${wk ? escHtml(formatReset(wk.resetIso)) : ""}</span>
          </div>
        </div>`;
      } else {
        drawerEl.innerHTML = `<div class="${popCls}">
          <div class="drawer-header">
            <span class="drawer-dot" style="background:${pal.c1};box-shadow:0 0 6px ${pal.c1}"></span>
            <span class="drawer-title">${escHtml(displayName(snap))}</span>
          </div>
          <div style="font-size:10.5px;color:rgba(255,255,255,.72)">${escHtml(snap.statusMessage || "同步中…")}</div>
        </div>`;
      }
    } else {
      const modeChanged = state.lastDrawerMode !== "center";
      state.lastDrawerMode = "center";
      const codeW = Math.round((hasLongCode ? 38 : 27) * uiS);
      drawerEl.innerHTML = `<div class="${modeChanged ? "drawer-mode-pop" : ""}">
        <div style="font-size:calc(10px * var(--ui-scale));font-weight:700;color:rgba(255,255,255,.72);margin-bottom:4px">全部概览</div>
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
            ${snap.status === "ready" ? `<span class="drawer-mini-track">${wkP !== null ? `<span class="drawer-mini-wk" style="width:${wkP}%;background:${pal.wk}"></span>` : ""}<span class="drawer-mini-fh" style="width:${fhP}%;background:${pal.c1}"></span></span>` : `<span style="flex:1"></span>`}
            <span style="font-weight:800;min-width:${Math.round(28 * uiS)}px;text-align:right">${p5}</span>
            <span style="width:${Math.round(33 * uiS)}px;text-align:right;font-size:calc(9.0px * var(--ui-scale));color:rgba(255,255,255,.68)">${pw}</span>
          </div>`;
        }).join("")}
      </div>`;
    }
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

    return `
      <div class="card-row ${isPinned ? "" : "unpinned"} ${isMonitoredAlert ? "low-alert" : ""}">
        <div class="card-info">
          <div class="card-top">
            <span class="drawer-dot" style="background:${pal.c1};box-shadow:0 0 5px ${pal.c1}88"></span>
            <span class="card-name">${escHtml(displayName(snap))}</span>
            ${ord ? `<span class="badge" style="color:${pal.c1};background:${pal.c1}22">#${ord}</span>` : ""}
            ${snap.planName ? `<span class="badge" style="color:${pal.c1};background:${pal.c1}26">${escHtml(snap.planName)}</span>` : ""}
            ${isMonitoredAlert ? `<span class="badge badge-alert">低额度</span>` : (!isPinned && low ? `<span class="badge badge-muted">低余量</span>` : "")}
            ${state.isSortingExpanded ? `
              <span class="sort-btns">
                <button class="sort-btn" data-move-id="${escHtml(snap.id)}" data-move-dir="-1" data-move-pin="${pinnedGroup ? 1 : 0}" ${idxInGroup === 0 ? "disabled" : ""}>↑</button>
                <button class="sort-btn" data-move-id="${escHtml(snap.id)}" data-move-dir="1" data-move-pin="${pinnedGroup ? 1 : 0}" ${idxInGroup === groupLen - 1 ? "disabled" : ""}>↓</button>
              </span>` : ""}
            <button class="pin-pill ${!isPinned && slotsFull ? "locked" : ""}" data-pin-id="${escHtml(snap.id)}" style="${isPinned ? `color:${pal.c1};background:${pal.c1}26;border-color:${pal.c1}66` : ""}" title="${isPinned ? "点击取消此环展示（其余圆环自动收缩）" : (slotsFull ? "圆环已满，请先取消上方一个环再补充" : "点击添加到同心圆并开启预警")}">
              ${isPinned ? `◎ ${ringIndex + 1}` : "○ 上环"}
            </button>
          </div>
          ${snap.status === "ready" ? `
            ${fh ? `<div class="bar-row"><span class="bar-label">${escHtml(fh.label)}</span><div class="bar-track"><div class="bar-fill" style="width:${Math.round(fh.remainingPercent)}%;background:${pal.c1}"></div></div><span class="bar-pct">${Math.round(fh.remainingPercent)}%</span><span class="bar-reset">${escHtml(formatReset(fh.resetIso))}</span></div>` : ""}
            ${wk ? `<div class="bar-row"><span class="bar-label">${escHtml(wk.label)}</span><div class="bar-track"><div class="bar-fill" style="width:${Math.round(wk.remainingPercent)}%;background:${pal.wk};opacity:.48"></div></div><span class="bar-pct" style="opacity:.86">${Math.round(wk.remainingPercent)}%</span><span class="bar-reset">${escHtml(formatReset(wk.resetIso))}</span></div>` : ""}
            ${subParts ? `<div class="card-note ${snap.isStale ? "stale" : ""}">${escHtml(subParts)}</div>` : ""}
          ` : `<div class="card-note" style="color:${snap.status === "error" ? "#ff828e" : "rgba(255,255,255,.70)"}">${escHtml(snap.statusMessage || "同步中…")}</div>`}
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

    expandedEl.innerHTML = `
      <div class="exp-header">
        <div class="exp-title-area" id="exp-collapse-hit">
          <div class="exp-title">LumaQuota</div>
          <div class="exp-subtitle">实色 = 5h · 半透明 = 周额度</div>
        </div>
        <div class="exp-actions">
          ${cards.length >= 2 ? `<button class="icon-btn ${state.isSortingExpanded ? "active" : ""}" id="btn-sort" title="${state.isSortingExpanded ? "完成排序" : "调整圆环与账号顺序"}">⇅</button>` : ""}
          <button class="icon-btn" id="btn-refresh" title="刷新全部">↻</button>
          <button class="icon-btn" id="btn-settings" title="偏好设置">⚙</button>
          <button class="icon-btn" id="btn-collapse" title="收起为同心圆 (Esc)">◎</button>
        </div>
      </div>
      <div class="exp-cards">
        ${cards.length === 0 ? `<div style="padding:18px;text-align:center;font-size:11.5px;color:rgba(255,255,255,.72)">尚未启用任何订阅平台，请打开偏好设置启用</div>` : `
          ${hasSplit && pinned.length > 0 ? `<div class="section-divider">圆环展示中 ${pinned.length}/${ringCap()} · 预警监控</div>` : ""}
          ${pinned.map((snap, i) => renderCardRowHtml(snap, cards, i, slotsFull, i, pinned.length, true)).join("")}
          ${hasSplit ? `<div class="section-divider">更多账号 · 不触发预警</div>` : ""}
          ${unpinned.map((snap, i) => renderCardRowHtml(snap, cards, null, slotsFull, i, unpinned.length, false)).join("")}
        `}
      </div>
      <div class="exp-footer ${state.slotHint ? "hint" : ""}">
        ${state.slotHint
          ? `<span>⚠ ${escHtml(state.slotHint)}</span>`
          : `<span>${s.edgeAutoHideEnabled && s.dockedEdge !== "none" ? "已贴边 · 收起自动隐身" : "拖到屏幕左/右边缘可自动隐身"}</span><span>Windows 原生版</span>`}
      </div>
    `;

    const nextScrollEl = expandedEl.querySelector(".exp-cards");
    if (nextScrollEl && savedScrollTop > 0) {
      nextScrollEl.scrollTop = savedScrollTop;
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

    document.documentElement.style.setProperty("--ui-scale", String(uiS));
    stageEl.className = `stage anchor-${s.anchorTop ? "t" : "b"}${s.anchorRight ? "r" : "l"}`;

    // Keep directional slide class initialized even while hidden so the VERY FIRST hover animates smoothly!
    const dockRight = s.anchorRight !== false;
    drawerEl.classList.toggle("slide-left", dockRight);
    drawerEl.classList.toggle("slide-right", !dockRight);

    let w = d, h = d, r = d / 2;
    if (state.mode === "sliver") {
      w = 14; h = sH; r = 7;
    } else if (state.mode === "expanded") {
      w = Math.round(312 * uiS);
      const cards = activeCards();
      const hasSplit = cards.length > rings.length;
      const maxH = Math.min(540, Math.max(240, Math.floor(state.monitorLogicalH - 48)));
      h = Math.min(maxH, Math.max(132, Math.round((98 + (hasSplit ? 46 : 0) + Math.max(1, cards.length) * 92) * uiS)));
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
    if (state.mode === "expanded") {
      renderExpanded();
    }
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
    await syncWindowBounds();
    render();
  }

  function toggleExpand() {
    if (state.mode === "expanded") {
      const retract = state.settings?.edgeAutoHideEnabled && state.settings?.dockedEdge !== "none" && !state.isHoverOrb;
      setMode(retract ? "sliver" : "orb");
    } else {
      setMode("expanded");
    }
  }

  // MARK: - Dragging, rAF-Coalesced Radial Hover Hit-Test & Edge Auto-Peek

  let downPt = null;
  shellEl.addEventListener("pointerdown", (e) => {
    if (e.button !== 0 || e.target.closest("button")) return;
    downPt = { x: e.screenX, y: e.screenY };
  });

  window.addEventListener("pointermove", async (e) => {
    if (!downPt || state.dragging) return;
    if (Math.hypot(e.screenX - downPt.x, e.screenY - downPt.y) >= 4) {
      state.dragging = true;
      downPt = null;
      state.activeDrawer = null;
      state.drawerClosing = false;
      clearTimeout(state.drawerShrinkTimer);
      try {
        if (state.mode === "sliver") await setMode("orb");
        if (getCurrentWindow) {
          await getCurrentWindow().startDragging();
          await finishDragSnap();
        }
      } catch (_) {
        // Never leave dragging locked true if OS drag cancels or rejects
      } finally {
        state.dragging = false;
      }
    }
  });

  window.addEventListener("pointerup", () => {
    if (downPt && !state.dragging && state.mode !== "expanded") {
      toggleExpand();
    }
    downPt = null;
  });

  async function finishDragSnap() {
    if (!getCurrentWindow || !invoke || !state.settings) return;
    const win = getCurrentWindow();
    const pos = await win.outerPosition();
    const size = await win.outerSize();
    const mon = await win.currentMonitor();
    const scale = mon?.scaleFactor || 1;
    const monX = (mon?.position?.x || 0) / scale;
    const monY = (mon?.position?.y || 0) / scale;
    const monW = (mon?.size?.width || screen.availWidth * scale) / scale;
    const monH = (mon?.size?.height || screen.availHeight * scale) / scale;

    state.monitorScale = scale;
    state.monitorLogicalW = monW;
    state.monitorLogicalH = monH;

    const pad = 16;
    const shellMinX = pos.x / scale + pad;
    const shellMaxX = (pos.x + size.width) / scale - pad;
    const shellMinY = pos.y / scale + pad;
    const shellMaxY = (pos.y + size.height) / scale - pad;
    const cx = (shellMinX + shellMaxX) / 2;
    const cy = (shellMinY + shellMaxY) / 2;

    const next = { ...state.settings };
    if (next.edgeAutoHideEnabled && shellMinX <= monX + 16) {
      next.dockedEdge = "left";
      next.anchorRight = false;
      next.anchorX = monX;
    } else if (next.edgeAutoHideEnabled && shellMaxX >= monX + monW - 16) {
      next.dockedEdge = "right";
      next.anchorRight = true;
      next.anchorX = monX + monW;
    } else {
      next.dockedEdge = "none";
      next.anchorRight = cx >= monX + monW / 2;
      next.anchorX = next.anchorRight ? Math.min(monX + monW - 6, shellMaxX) : Math.max(monX + 6, shellMinX);
    }
    next.anchorTop = cy < monY + monH / 2;
    next.anchorY = next.anchorTop ? Math.max(monY + 6, shellMinY) : Math.min(monY + monH - 6, shellMaxY);

    state.settings = next;
    await invoke("save_app_settings", { settings: next });
    await syncWindowBounds();
    render();
  }

  shellEl.addEventListener("mouseenter", () => {
    state.isHoverOrb = true;
    clearTimeout(state.retractTimer);
    clearTimeout(state.drawerTimer);
    if (state.mode === "sliver") {
      clearTimeout(state.peekTimer);
      state.peekTimer = setTimeout(() => {
        if (state.isHoverOrb && state.mode === "sliver") setMode("orb");
      }, 28);
    } else if (state.mode === "orb" && visibleRings().length === 1 && hasAnyAlert()) {
      clearTimeout(state.ackTimer);
      state.ackTimer = setTimeout(() => acknowledgeAll(), 240);
    }
  });

  shellEl.addEventListener("mouseleave", () => {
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
    requestAnimationFrame(async () => {
      state.mouseRafPending = false;
      const ev = state.lastMouseEvent;
      if (!ev || state.mode !== "orb" || !orbEl._metrics || orbEl._metrics.ringMetrics.length < 2) return;
      const rect = orbEl.getBoundingClientRect();
      const { cx, cy, ringMetrics, innerR } = orbEl._metrics;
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
        if (best) nextTarget = { type: "ring", id: best };
      }

      const prevKey = state.activeDrawer ? `${state.activeDrawer.type}:${state.activeDrawer.id || ""}` : "";
      const nextKey = nextTarget ? `${nextTarget.type}:${nextTarget.id || ""}` : "";
      if (nextTarget && nextKey !== prevKey) {
        clearTimeout(state.drawerTimer);
        clearTimeout(state.drawerShrinkTimer);
        const wasOpen = !!state.activeDrawer || state.drawerClosing;
        state.drawerClosing = false;
        state.activeDrawer = nextTarget;
        if (!wasOpen) {
          await syncWindowBounds();
        }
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
    state.isHoverDrawer = true;
    clearTimeout(state.drawerTimer);
    clearTimeout(state.drawerShrinkTimer);
    clearTimeout(state.retractTimer);
    state.drawerClosing = false;
  });

  drawerEl.addEventListener("mouseleave", () => {
    state.isHoverDrawer = false;
    scheduleDrawerClose();
    scheduleEdgeRetract();
  });

  function scheduleDrawerClose() {
    clearTimeout(state.drawerTimer);
    state.drawerTimer = setTimeout(() => {
      if (!state.isHoverDrawer && !state.isHoverOrb && state.activeDrawer) {
        state.activeDrawer = null;
        state.drawerClosing = true;
        const rings = visibleRings();
        const d = orbDiameter(rings.length);
        renderDrawer(rings, d);
        renderOrb(rings, d);
        clearTimeout(state.drawerShrinkTimer);
        state.drawerShrinkTimer = setTimeout(() => {
          state.drawerClosing = false;
          if (!state.activeDrawer && state.mode === "orb") syncWindowBounds();
        }, 280);
      }
    }, 110);
  }

  function scheduleEdgeRetract() {
    clearTimeout(state.retractTimer);
    if (!state.settings?.edgeAutoHideEnabled || state.settings?.dockedEdge === "none" || state.mode !== "orb") return;
    state.retractTimer = setTimeout(() => {
      if (!state.isHoverOrb && !state.isHoverDrawer && state.mode === "orb") {
        setMode("sliver");
      }
    }, 220);
  }

  // Context Menu
  shellEl.addEventListener("contextmenu", (e) => {
    e.preventDefault();
    ctxMenuEl.style.left = `${Math.min(window.innerWidth - 166, e.clientX)}px`;
    ctxMenuEl.style.top = `${Math.min(window.innerHeight - 200, e.clientY)}px`;
    ctxMenuEl.classList.remove("hidden");
  });
  window.addEventListener("click", () => ctxMenuEl.classList.add("hidden"));
  window.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && state.mode === "expanded") toggleExpand();
  });
  window.addEventListener("resize", () => {
    if ((window.devicePixelRatio || 1) !== state.monitorScale) {
      syncWindowBounds().then(() => render());
    }
  });

  ctxMenuEl.addEventListener("click", async (e) => {
    const act = e.target.dataset?.action;
    if (!act) return;
    if (act === "toggle-expand") toggleExpand();
    else if (act === "refresh") invoke?.("refresh_all", { force: true });
    else if (act === "cycle-center" && state.settings) {
      const modes = ["lowestQuota", "soonestReset", "clock", "brandBadge", "minimalDot"];
      const cur = state.settings.orbCenterDisplayMode || "lowestQuota";
      const nextMode = modes[(modes.indexOf(cur) + 1) % modes.length];
      const next = { ...state.settings, orbCenterDisplayMode: nextMode };
      state.settings = next;
      render();
      await invoke?.("save_app_settings", { settings: next });
    } else if (act === "dock-right") await applySnapPreset("dockRightEdge");
    else if (act === "dock-left") await applySnapPreset("dockLeftEdge");
    else if (act === "toggle-edge" && state.settings) {
      const next = { ...state.settings, edgeAutoHideEnabled: !state.settings.edgeAutoHideEnabled };
      await invoke?.("save_app_settings", { settings: next });
    } else if (act === "settings") invoke?.("open_settings_window");
    else if (act === "quit") invoke?.("quit_app");
  });

  async function applySnapPreset(preset) {
    if (!state.settings || !invoke) return;
    let monX = 0, monY = 0, monW = screen.availWidth || 1920;
    if (getCurrentWindow) {
      try {
        const mon = await getCurrentWindow().currentMonitor();
        const scale = mon?.scaleFactor || window.devicePixelRatio || 1;
        monX = (mon?.position?.x || 0) / scale;
        monY = (mon?.position?.y || 0) / scale;
        monW = (mon?.size?.width || screen.availWidth * scale) / scale;
      } catch (_) {}
    }

    const next = { ...state.settings };
    if (preset === "dockRightEdge") {
      next.dockedEdge = "right";
      next.anchorRight = true;
      next.anchorTop = true;
      next.anchorX = monX + monW;
      next.anchorY = monY + 120;
    } else if (preset === "dockLeftEdge") {
      next.dockedEdge = "left";
      next.anchorRight = false;
      next.anchorTop = true;
      next.anchorX = monX;
      next.anchorY = monY + 120;
    } else {
      next.dockedEdge = "none";
      next.anchorRight = true;
      next.anchorTop = true;
      next.anchorX = monX + monW - 24;
      next.anchorY = monY + 120;
    }
    state.settings = next;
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

    if (listen) {
      await listen("lumaquota://state", async (ev) => {
        state.settings = ev.payload.settings;
        state.snapshots = ev.payload.snapshots || {};
        state.cachedIds = new Set(ev.payload.cachedIds || []);
        evaluateAlerts(false);
        await syncWindowBounds();
        render();
      });
      await listen("lumaquota://test-alert", () => {
        const rings = visibleRings();
        if (rings[0]) state.previewAlertIds.add(rings[0].id);
        render();
      });
      await listen("lumaquota://snap-preset", (ev) => applySnapPreset(ev.payload));
    }

    // Keep live multi-ring clock / soonest-reset center complication fresh every 15s (zero work in other modes)
    setInterval(() => {
      if (state.mode !== "orb") return;
      const m = state.settings?.orbCenterDisplayMode || "lowestQuota";
      if (m !== "clock" && m !== "soonestReset") return;
      const rings = visibleRings();
      if (rings.length >= 2) {
        renderOrb(rings, orbDiameter(rings.length));
      }
    }, 15000);
  }

  boot();
})();
