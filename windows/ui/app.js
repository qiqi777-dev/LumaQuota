(() => {
  const tauri = window.__TAURI__;
  const invoke = tauri?.core?.invoke;
  const listen = tauri?.event?.listen;
  const getCurrentWindow = tauri?.window?.getCurrentWindow;

  const THEMES = {
    auroraCyan:       { c1: "#28e8b5", c2: "#1fd6e0", c3: "#3db8fa", wk: "#1fd6e0" },
    terracottaOrange: { c1: "#ff994d", c2: "#fa7329", c3: "#ff8a3d", wk: "#fa7329" },
    pearlWhite:       { c1: "#fcffff", c2: "#d6e6fa", c3: "#f5faff", wk: "#d6e6fa" },
    electricIndigo:   { c1: "#ad8fff", c2: "#7a8fff", c3: "#6bb3ff", wk: "#7a8fff" },
    emeraldGreen:     { c1: "#29eb9e", c2: "#14c78f", c3: "#29eb9e", wk: "#14c78f" },
    rosePink:         { c1: "#ff6b9e", c2: "#f5427a", c3: "#ff6b9e", wk: "#f5427a" },
    amberGold:        { c1: "#ffd64d", c2: "#faa81f", c3: "#ffd64d", wk: "#faa81f" },
  };

  const state = {
    settings: null,
    snapshots: {},
    mode: "orb", // "sliver" | "orb" | "expanded"
    hoverTarget: null, // null | { type: "ring", id } | { type: "center" }
    activeDrawer: null,
    isHoverOrb: false,
    isHoverDrawer: false,
    unackAlertKeys: new Set(),
    ackAlertKeys: new Set(),
    previewAlertIds: new Set(),
    pulseOn: false,
    pulseTimer: null,
    peekTimer: null,
    retractTimer: null,
    drawerTimer: null,
    ackTimer: null,
    dragging: false,
  };

  const stageEl = document.getElementById("stage");
  const shellEl = document.getElementById("shell");
  const drawerEl = document.getElementById("drawer");
  const sliverEl = document.getElementById("sliver-layer");
  const orbEl = document.getElementById("orb-layer");
  const expandedEl = document.getElementById("expanded-layer");
  const ctxMenuEl = document.getElementById("ctx-menu");

  function themeFor(name) {
    return THEMES[name] || THEMES.auroraCyan;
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

  function activeCards() {
    if (!state.settings) return [];
    return state.settings.providers
      .filter((p) => p.isEnabled)
      .map((p) => state.snapshots[p.id] || {
        id: p.id, kind: p.kind, name: p.name, shortCode: p.shortCode,
        glyph: p.glyph, themeColor: p.themeColor, status: "loading",
        statusMessage: "同步中…", fiveHour: null, weekly: null,
        extraNote: null, planName: null, fetchedAtMs: Date.now(), isStale: false
      });
  }

  function visibleRings() {
    if (!state.settings) return [];
    const cap = Math.max(1, Math.min(4, state.settings.maxConcentricRings || 4));
    const list = state.settings.providers
      .filter((p) => p.isEnabled && p.showInRings)
      .map((p) => state.snapshots[p.id] || {
        id: p.id, kind: p.kind, name: p.name, shortCode: p.shortCode,
        glyph: p.glyph, themeColor: p.themeColor, status: "loading",
        fiveHour: null, weekly: null
      });
    if (state.settings.hideUnconfiguredRings) {
      const filtered = list.filter((s) => s.status !== "notConfigured" && s.status !== "idle");
      if (filtered.length > 0) return filtered.slice(0, cap);
    }
    return list.slice(0, cap);
  }

  function orbDiameter(ringCount) {
    const c = Math.max(1, Math.min(4, ringCount));
    return c === 1 ? 88 : c === 2 ? 94 : c === 3 ? 104 : 114;
  }

  function sliverHeight(ringCount) {
    const c = Math.max(1, Math.min(4, ringCount));
    return c === 1 ? 56 : c === 2 ? 64 : c === 3 ? 70 : 76;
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

  function evaluateAlerts(resetAck = false) {
    if (resetAck) state.ackAlertKeys.clear();
    if (!state.settings?.quotaAlertEnabled) {
      state.unackAlertKeys.clear();
      state.ackAlertKeys.clear();
      state.previewAlertIds.clear();
      syncPulseTimer();
      return;
    }
    const cards = activeCards();
    const enabledSet = new Set(cards.map((c) => c.id));
    for (const id of [...state.previewAlertIds]) {
      if (!enabledSet.has(id)) state.previewAlertIds.delete(id);
    }
    const low = new Set();
    for (const snap of cards) {
      const f = alertFlags(snap);
      if (f.fh) low.add(`${snap.id}:5h`);
      if (f.wk) low.add(`${snap.id}:wk`);
    }
    for (const k of [...state.ackAlertKeys]) {
      if (!low.has(k)) state.ackAlertKeys.delete(k);
    }
    state.unackAlertKeys = new Set([...low].filter((k) => !state.ackAlertKeys.has(k)));
    syncPulseTimer();
  }

  function acknowledgeAll() {
    if (!hasAnyAlert()) return;
    for (const k of state.unackAlertKeys) state.ackAlertKeys.add(k);
    state.unackAlertKeys.clear();
    state.previewAlertIds.clear();
    syncPulseTimer();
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
    if (changed) {
      syncPulseTimer();
      render();
    }
  }

  function syncPulseTimer() {
    if (!hasAnyAlert()) {
      if (state.pulseTimer) {
        clearInterval(state.pulseTimer);
        state.pulseTimer = null;
      }
      state.pulseOn = false;
    } else if (!state.pulseTimer) {
      state.pulseOn = true;
      state.pulseTimer = setInterval(() => {
        if (!hasAnyAlert()) {
          syncPulseTimer();
        } else {
          state.pulseOn = !state.pulseOn;
          render();
        }
      }, 720);
    }
  }

  // MARK: - Tight Window Geometry Sync (Zero Click-Through Blocking on Windows!)

  async function syncWindowBounds() {
    if (!invoke || !getCurrentWindow || !state.settings) return;
    const win = getCurrentWindow();
    const monitor = await win.currentMonitor();
    const scale = monitor?.scaleFactor || window.devicePixelRatio || 1;
    const monW = (monitor?.size?.width || screen.availWidth * scale) / scale;
    const monH = (monitor?.size?.height || screen.availHeight * scale) / scale;
    const monX = (monitor?.position?.x || 0) / scale;
    const monY = (monitor?.position?.y || 0) / scale;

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
      contentW = 312;
      const cards = activeCards();
      const estH = Math.min(448, Math.max(132, 92 + Math.max(1, cards.length) * 74));
      contentH = estH;
    } else if (state.activeDrawer && rings.length >= 2) {
      contentW = d + 168;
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

    // Keep expanded card strictly onscreen without mutating persisted anchor
    if (state.mode === "expanded") {
      x = Math.max(monX + 6 - pad, Math.min(monX + monW - winW + pad - 6, x));
      y = Math.max(monY + 6 - pad, Math.min(monY + monH - winH + pad - 6, y));
    }

    await invoke("set_widget_bounds", { x, y, width: winW, height: winH });
  }

  // MARK: - SVG Dual-Layer Concentric Rings Renderer

  function renderOrb(rings, diameter) {
    const count = rings.length;
    if (count === 0) {
      orbEl.innerHTML = `<div class="orb-center"><div style="font-size:16px;opacity:.65">+</div><div style="font-size:8.5px;opacity:.55">配置平台</div></div>`;
      return;
    }

    const specs = count === 1
      ? { lw: 6.2, gap: 0, inset: 8.0 }
      : count === 2
      ? { lw: 6.4, gap: 3.2, inset: 7.5 }
      : count === 3
      ? { lw: 6.2, gap: 2.8, inset: 7.5 }
      : { lw: 6.0, gap: 2.6, inset: 7.5 };

    const cx = diameter / 2;
    const cy = diameter / 2;
    const outerR = cx - specs.inset - specs.lw / 2;
    const focusedId = state.activeDrawer?.type === "ring" ? state.activeDrawer.id : null;

    let defs = "";
    let ringPaths = "";
    const ringMetrics = [];

    rings.forEach((snap, idx) => {
      const r = Math.max(12, outerR - idx * (specs.lw + specs.gap));
      ringMetrics.push({ id: snap.id, r, lw: specs.lw, gap: specs.gap });
      const circ = 2 * Math.PI * r;
      const th = themeFor(snap.themeColor);
      const isReady = snap.status === "ready";
      const fhFrac = isReady ? Math.max(0, Math.min(1, ((snap.fiveHour?.remainingPercent ?? snap.weekly?.remainingPercent ?? 0) / 100))) : 0;
      const hasSepWk = isReady && snap.fiveHour && snap.weekly;
      const wkFrac = hasSepWk ? Math.max(0, Math.min(1, snap.weekly.remainingPercent / 100)) : 0;
      const flashing = isFlashing(snap.id);
      const opacity = flashing ? (state.pulseOn ? 1 : 0.42) : (focusedId ? (focusedId === snap.id ? 1 : 0.24) : 1);

      defs += `
        <linearGradient id="g-${idx}" x1="0%" y1="0%" x2="100%" y2="100%">
          <stop offset="0%" stop-color="${th.c1}"/>
          <stop offset="55%" stop-color="${th.c2}"/>
          <stop offset="100%" stop-color="${th.c3}"/>
        </linearGradient>`;

      let pip = "";
      if (hasSepWk && wkFrac > 0.03 && wkFrac <= fhFrac) {
        const rad = (wkFrac * 360 - 90) * Math.PI / 180;
        const px = cx + Math.cos(rad) * r;
        const py = cy + Math.sin(rad) * r;
        const pipFill = snap.themeColor === "pearlWhite" ? "#1e2736" : "#ffffff";
        pip = `<circle cx="${px.toFixed(2)}" cy="${py.toFixed(2)}" r="${(specs.lw * 0.24).toFixed(2)}" fill="${pipFill}" />`;
      }

      ringPaths += `
        <g class="ring-group" style="opacity:${opacity}">
          <circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="rgba(255,255,255,0.105)" stroke-width="${specs.lw}" ${isReady ? "" : 'stroke-dasharray="3 4"'}/>
          ${hasSepWk && wkFrac > 0.005 ? `<circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="${th.wk}" stroke-opacity="0.34" stroke-width="${specs.lw}" stroke-linecap="round" stroke-dasharray="${(circ * wkFrac).toFixed(2)} ${circ.toFixed(2)}" transform="rotate(-90 ${cx} ${cy})"/>` : ""}
          ${fhFrac > 0.005 ? `<circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="url(#g-${idx})" stroke-width="${specs.lw}" stroke-linecap="round" stroke-dasharray="${(circ * fhFrac).toFixed(2)} ${circ.toFixed(2)}" transform="rotate(-90 ${cx} ${cy})" style="filter:drop-shadow(0 0 ${flashing && state.pulseOn ? 6 : 3.5}px ${flashing ? "#ff4257" : th.c1}88)"/>` : ""}
          ${pip}
        </g>`;
    });

    let centerHtml = "";
    if (count === 1) {
      const only = rings[0];
      const th = themeFor(only.themeColor);
      const fl = alertFlags(only);
      const fhVal = Math.round(only.fiveHour?.remainingPercent ?? only.weekly?.remainingPercent ?? 0);
      const wkVal = only.weekly ? Math.round(only.weekly.remainingPercent) : null;
      centerHtml = `
        <div class="orb-center">
          <div class="orb-brand" style="color:${th.c1}">${only.shortCode}</div>
          <div class="orb-pct" style="color:${fl.fh ? "#ff5c6c" : "#fff"}">${only.status === "ready" ? fhVal + "%" : "--"}</div>
          ${wkVal !== null && only.fiveHour ? `<div class="orb-wk" style="color:${fl.wk ? "#ff5c6c" : th.wk}">周${wkVal}%</div>` : ""}
        </div>`;
    } else {
      const alertDot = hasAnyAlert();
      centerHtml = `<div class="orb-center"><div class="jewel-dot ${alertDot ? "alert" : ""}"></div></div>`;
    }

    orbEl.innerHTML = `<svg class="orb-svg" width="${diameter}" height="${diameter}" viewBox="0 0 ${diameter} ${diameter}"><defs>${defs}</defs>${ringPaths}</svg>${centerHtml}`;
    orbEl._metrics = { cx, cy, ringMetrics, innerR: ringMetrics[ringMetrics.length - 1].r - specs.lw / 2, diameter };
  }

  function renderSliver(rings) {
    const sH = sliverHeight(rings.length);
    const count = Math.max(1, rings.length);
    const segH = Math.max(10, (sH - 14 - 4 * (count - 1)) / count);
    if (rings.length === 0) {
      sliverEl.innerHTML = `<div class="sliver-seg" style="height:${segH}px"></div>`;
      return;
    }
    sliverEl.innerHTML = rings.map((snap) => {
      const th = themeFor(snap.themeColor);
      const fl = isFlashing(snap.id);
      const col = fl && state.pulseOn ? "#ff4257" : th.c1;
      const fh = snap.status === "ready" ? Math.max(8, snap.fiveHour?.remainingPercent ?? snap.weekly?.remainingPercent ?? 16) : 16;
      const wk = snap.status === "ready" && snap.fiveHour && snap.weekly ? Math.max(8, snap.weekly.remainingPercent) : 0;
      return `
        <div class="sliver-seg" style="height:${segH.toFixed(1)}px;opacity:${fl && !state.pulseOn ? 0.42 : 1}">
          ${wk > 0 ? `<div class="sliver-fill-wk" style="height:${wk}%;background:${col}"></div>` : ""}
          <div class="sliver-fill-fh" style="height:${fh}%;background:${col};box-shadow:0 0 6px ${col}"></div>
        </div>`;
    }).join("");
  }

  function renderDrawer(rings, diameter) {
    const open = state.mode === "orb" && rings.length >= 2 && state.activeDrawer && !state.dragging;
    const dockRight = state.settings?.anchorRight !== false;

    if (!open) {
      drawerEl.classList.add("hidden");
      drawerEl.setAttribute("aria-hidden", "true");
      return;
    }

    drawerEl.classList.remove("hidden");
    drawerEl.setAttribute("aria-hidden", "false");

    const dW = 166;
    const dH = Math.min(diameter - 6, state.activeDrawer.type === "center" ? (34 + rings.length * 18) : 82);
    drawerEl.style.width = `${dW + 20}px`;
    drawerEl.style.height = `${dH}px`;
    drawerEl.style.top = `${16 + (diameter - dH) / 2}px`;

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
      const th = themeFor(snap.themeColor);
      const fh = snap.fiveHour;
      const wk = snap.weekly;
      const mainWin = fh || wk;
      drawerEl.innerHTML = `
        <div class="drawer-header">
          <span class="drawer-dot" style="background:${th.c1};box-shadow:0 0 6px ${th.c1}"></span>
          <span class="drawer-title">${snap.name}</span>
        </div>
        ${snap.status === "ready" && mainWin ? `
          <div class="drawer-main">
            <span class="drawer-big">${Math.round(mainWin.remainingPercent)}%</span>
            <span class="drawer-tag" style="color:${th.c1}">${mainWin.label}</span>
            <span class="drawer-reset">${formatReset(mainWin.resetIso)}</span>
          </div>
          ${fh && wk ? `
            <div class="drawer-sub">
              <span style="color:rgba(255,255,255,.55)">周额度</span>
              <span style="font-weight:700;color:${th.wk}">${Math.round(wk.remainingPercent)}%</span>
              <span class="drawer-reset">${formatReset(wk.resetIso)}</span>
            </div>` : ""}
        ` : `<div style="font-size:10.5px;color:rgba(255,255,255,.62)">${snap.statusMessage || "同步中…"}</div>`}
      `;
    } else {
      drawerEl.innerHTML = `
        <div style="font-size:9.5px;font-weight:700;color:rgba(255,255,255,.58);margin-bottom:4px">全部概览</div>
        ${rings.map((snap) => {
          const th = themeFor(snap.themeColor);
          const p5 = snap.status === "ready" ? Math.round(snap.fiveHour?.remainingPercent ?? snap.weekly?.remainingPercent ?? 0) + "%" : "--";
          const pw = snap.status === "ready" && snap.weekly ? `周${Math.round(snap.weekly.remainingPercent)}%` : "";
          return `<div class="drawer-overview-row">
            <span class="drawer-dot" style="width:5px;height:5px;background:${th.c1}"></span>
            <span style="width:28px;font-weight:700">${snap.shortCode}</span>
            <span style="margin-left:auto;font-weight:800">${p5}</span>
            <span style="width:34px;text-align:right;font-size:8.5px;color:rgba(255,255,255,.52)">${pw}</span>
          </div>`;
        }).join("")}
      `;
    }
  }

  function renderExpanded() {
    const cards = activeCards();
    const s = state.settings || {};
    expandedEl.innerHTML = `
      <div class="exp-header">
        <div class="exp-title-area" id="exp-collapse-hit">
          <div class="exp-title">LumaQuota</div>
          <div class="exp-subtitle">实色 = 5h · 半透明 = 周额度</div>
        </div>
        <div class="exp-actions">
          <button class="icon-btn" id="btn-refresh" title="刷新全部">↻</button>
          <button class="icon-btn" id="btn-settings" title="偏好设置">⚙</button>
          <button class="icon-btn" id="btn-collapse" title="收起为同心圆 (Esc)">◎</button>
        </div>
      </div>
      <div class="exp-cards">
        ${cards.length === 0 ? `<div style="padding:18px;text-align:center;font-size:11.5px;color:rgba(255,255,255,.65)">尚未启用任何订阅平台，请打开偏好设置启用</div>` : cards.map((snap) => {
          const th = themeFor(snap.themeColor);
          const fl = alertFlags(snap);
          const low = fl.fh || fl.wk;
          const fh = snap.fiveHour;
          const wk = snap.weekly;
          return `
            <div class="card-row ${low ? "low-alert" : ""}">
              <div class="card-info">
                <div class="card-top">
                  <span class="drawer-dot" style="background:${th.c1}"></span>
                  <span class="card-name">${snap.name}</span>
                  ${snap.planName ? `<span class="badge" style="color:${th.c1};background:${th.c1}26">${snap.planName}</span>` : ""}
                  ${low ? `<span class="badge badge-alert">低额度</span>` : `<span style="margin-left:auto;font-size:8.5px;color:rgba(255,255,255,.45);font-weight:700">${snap.shortCode}</span>`}
                </div>
                ${snap.status === "ready" ? `
                  ${fh ? `<div class="bar-row"><span class="bar-label">${fh.label}</span><div class="bar-track"><div class="bar-fill" style="width:${Math.round(fh.remainingPercent)}%;background:${th.c1}"></div></div><span class="bar-pct">${Math.round(fh.remainingPercent)}%</span><span class="bar-reset">${formatReset(fh.resetIso)}</span></div>` : ""}
                  ${wk ? `<div class="bar-row"><span class="bar-label">${wk.label}</span><div class="bar-track"><div class="bar-fill" style="width:${Math.round(wk.remainingPercent)}%;background:${th.wk};opacity:.48"></div></div><span class="bar-pct" style="opacity:.8">${Math.round(wk.remainingPercent)}%</span><span class="bar-reset">${formatReset(wk.resetIso)}</span></div>` : ""}
                  ${snap.extraNote ? `<div class="card-note">${snap.extraNote}</div>` : ""}
                ` : `<div class="card-note" style="color:${snap.status === "error" ? "#ff7a86" : "rgba(255,255,255,.55)"}">${snap.statusMessage || "同步中…"}</div>`}
              </div>
            </div>`;
        }).join("")}
      </div>
      <div class="exp-footer">
        <span>${s.edgeAutoHideEnabled && s.dockedEdge !== "none" ? "已贴边 · 收起自动隐身" : "拖到屏幕左/右边缘可自动隐身"}</span>
        <span>Windows 原生版</span>
      </div>
    `;

    document.getElementById("exp-collapse-hit")?.addEventListener("click", () => toggleExpand());
    document.getElementById("btn-collapse")?.addEventListener("click", (e) => { e.stopPropagation(); toggleExpand(); });
    document.getElementById("btn-refresh")?.addEventListener("click", (e) => { e.stopPropagation(); invoke?.("refresh_all", { force: true }); });
    document.getElementById("btn-settings")?.addEventListener("click", (e) => { e.stopPropagation(); invoke?.("open_settings_window"); });
  }

  function render() {
    if (!state.settings) return;
    const rings = visibleRings();
    const d = orbDiameter(rings.length);
    const sH = sliverHeight(rings.length);
    const s = state.settings;

    stageEl.className = `stage anchor-${s.anchorTop ? "t" : "b"}${s.anchorRight ? "r" : "l"}`;

    let w = d, h = d, r = d / 2;
    if (state.mode === "sliver") {
      w = 14; h = sH; r = 7;
    } else if (state.mode === "expanded") {
      w = 312;
      const cards = activeCards();
      h = Math.min(448, Math.max(132, 92 + Math.max(1, cards.length) * 74));
      r = 20;
    }

    shellEl.style.width = `${w}px`;
    shellEl.style.height = `${h}px`;
    shellEl.style.borderRadius = `${r}px`;

    const alerting = hasAnyAlert() && state.mode !== "expanded";
    shellEl.className = `shell mode-${state.mode} ${rings.length === 1 && state.mode === "orb" ? "single-hover" : ""} ${alerting ? (state.pulseOn ? "alert-pulse-on" : "alert-pulse-off") : ""}`;

    sliverEl.className = `layer sliver-layer ${state.mode === "sliver" ? "" : "inactive"}`;
    orbEl.className = `layer orb-layer ${state.mode === "orb" ? "" : (state.mode === "expanded" ? "expanding" : "tucking")}`;
    expandedEl.className = `layer expanded-layer ${state.mode === "expanded" ? "" : "inactive"}`;

    renderSliver(rings);
    renderOrb(rings, d);
    renderDrawer(rings, d);
    renderExpanded();
  }

  async function setMode(nextMode) {
    if (state.mode === nextMode) return;
    state.mode = nextMode;
    if (nextMode !== "orb") {
      state.activeDrawer = null;
      state.isHoverDrawer = false;
    }
    if (nextMode === "expanded") {
      acknowledgeAll();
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

  // MARK: - Dragging, Hover, Radial Hit-Test & Edge Auto-Peek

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
      if (state.mode === "sliver") await setMode("orb");
      if (getCurrentWindow) {
        await getCurrentWindow().startDragging();
        await finishDragSnap();
      }
      state.dragging = false;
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
      }, 85);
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

  orbEl.addEventListener("mousemove", async (e) => {
    if (state.mode !== "orb" || !orbEl._metrics || orbEl._metrics.ringMetrics.length < 2) return;
    const rect = orbEl.getBoundingClientRect();
    const { cx, cy, ringMetrics, innerR } = orbEl._metrics;
    const dist = Math.hypot(e.clientX - rect.left - cx, e.clientY - rect.top - cy);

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
      state.activeDrawer = nextTarget;
      await syncWindowBounds();
      render();
      clearTimeout(state.ackTimer);
      state.ackTimer = setTimeout(() => {
        if (nextTarget.type === "ring") acknowledgeProvider(nextTarget.id);
        else acknowledgeAll();
      }, 240);
    }
  });

  drawerEl.addEventListener("mouseenter", () => {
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
    clearTimeout(state.drawerTimer);
    state.drawerTimer = setTimeout(async () => {
      if (!state.isHoverDrawer && !state.isHoverOrb && state.activeDrawer) {
        state.activeDrawer = null;
        await syncWindowBounds();
        render();
      }
    }, 160);
  }

  function scheduleEdgeRetract() {
    clearTimeout(state.retractTimer);
    if (!state.settings?.edgeAutoHideEnabled || state.settings?.dockedEdge === "none" || state.mode !== "orb") return;
    state.retractTimer = setTimeout(() => {
      if (!state.isHoverOrb && !state.isHoverDrawer && state.mode === "orb") {
        setMode("sliver");
      }
    }, 450);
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

  ctxMenuEl.addEventListener("click", async (e) => {
    const act = e.target.dataset?.action;
    if (!act) return;
    if (act === "toggle-expand") toggleExpand();
    else if (act === "refresh") invoke?.("refresh_all", { force: true });
    else if (act === "dock-right") await applySnapPreset("dockRightEdge");
    else if (act === "dock-left") await applySnapPreset("dockLeftEdge");
    else if (act === "toggle-edge" && state.settings) {
      const next = { ...state.settings, edgeAutoHideEnabled: !state.settings.edgeAutoHideEnabled };
      await invoke?.("save_app_settings", { settings: next });
    } else if (act === "settings") invoke?.("open_settings_window");
    else if (act === "quit") invoke?.("quit_app");
  });

  async function applySnapPreset(preset) {
    if (!state.settings || !invoke) return;
    const next = { ...state.settings };
    if (preset === "dockRightEdge") {
      next.dockedEdge = "right"; next.anchorRight = true; next.anchorTop = true;
    } else if (preset === "dockLeftEdge") {
      next.dockedEdge = "left"; next.anchorRight = false; next.anchorTop = true;
    } else {
      next.dockedEdge = "none"; next.anchorRight = true; next.anchorTop = true;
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
    state.mode = (state.settings.edgeAutoHideEnabled && state.settings.dockedEdge !== "none") ? "sliver" : "orb";
    evaluateAlerts(false);
    await syncWindowBounds();
    render();

    if (listen) {
      await listen("lumaquota://state", async (ev) => {
        state.settings = ev.payload.settings;
        state.snapshots = ev.payload.snapshots || {};
        evaluateAlerts(false);
        await syncWindowBounds();
        render();
      });
      await listen("lumaquota://test-alert", () => {
        const rings = visibleRings();
        if (rings[0]) state.previewAlertIds.add(rings[0].id);
        syncPulseTimer();
        render();
      });
      await listen("lumaquota://snap-preset", (ev) => applySnapPreset(ev.payload));
    }
  }

  boot();
})();
