"use strict";

const $ = (id) => document.getElementById(id);
const { core, event: events, app, window: nativeWindow } = window.__TAURI__ ?? {};
const schemes = window.matchMedia("(prefers-color-scheme: light)");
const motion = createMotionController((mode, enabled) => {
  $("motion-status").hidden = mode !== "auto";
  $("motion-status").textContent = enabled ? "系统动画已开启" : "系统动画已关闭";
});
const DEFAULT_IDS = new Set(["antigravity", "claude", "codex", "opencode-go"]);
const PLATFORMS = {
  antigravity: { name: "Antigravity", shortCode: "AGY", glyph: "✦", themeColor: "auroraCyan", refreshSeconds: 30 },
  claude: { name: "Claude", shortCode: "CLD", glyph: "✳", themeColor: "terracottaOrange", refreshSeconds: 180 },
  codex: { name: "GPT / Codex", shortCode: "GPT", glyph: "G", themeColor: "pearlWhite", refreshSeconds: 180 },
  opencodeGo: { name: "OpenCode Go", shortCode: "OCG", glyph: "O", themeColor: "electricIndigo", refreshSeconds: 120 },
  custom: { name: "", shortCode: "", glyph: "C", themeColor: "emeraldGreen", refreshSeconds: 60 },
};
const COLORS = {
  auroraCyan: ["极光青", "#079d94", "#42e0c1"],
  terracottaOrange: ["陶土橙", "#df682a", "#ffa268"],
  pearlWhite: ["珍珠白", "#607695", "#d8e6fc"],
  electricIndigo: ["电光紫", "#7862de", "#aa97ff"],
  emeraldGreen: ["祖母绿", "#149756", "#45d48e"],
  rosePink: ["玫瑰粉", "#d83273", "#ff7fa7"],
  amberGold: ["琥珀金", "#da8a0b", "#ffca54"],
};
const ICONS = {
  users: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20v-1.5A4.5 4.5 0 017 14h4a4.5 4.5 0 014.5 4.5V20m1-15.5a3.5 3.5 0 010 7M18 14a4.5 4.5 0 013.5 4.5V20"/>',
  palette: '<path d="M12 2.5a9.5 9.5 0 000 19 2.5 2.5 0 002-4c-1-1.5.1-3.5 2-3.5h2a3.5 3.5 0 003.5-3.5c0-4.5-4.8-8-9.5-8Z"/><path d="M7 12h.1M10 7.5h.1M15.5 8h.1" stroke-width="3"/>',
  bell: '<path d="M5.5 10a6.5 6.5 0 0113 0c0 3 1 5 2 6.5H3.5c1-1.5 2-3.5 2-6.5Zm4 10a3.5 3.5 0 005 0"/>',
  info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v5m0-9v.5" stroke-width="2.2"/>',
  refresh: '<path d="M20 4v5h-5M4 20v-5h5M4.5 9a8 8 0 0115-1m0 7a8 8 0 01-15 1"/>',
  arrow: '<path d="M3 12h18m-6-6 6 6-6 6"/>',
  plus: '<path d="M12 4v16M4 12h16"/>',
  rings: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="4.5"/>',
  move: '<path d="M3 12h18M12 3v18M9 6l3-3 3 3m-6 12 3 3 3-3M6 9l-3 3 3 3m12-6 3 3-3 3"/>',
  pulse: '<path d="M2 12h5l3-9 4 18 3-9h5"/>',
  pointer: '<path d="M4 3l16 8-7 2 4.5 6-3 2-4-6L6 20z"/>',
  left: '<rect x="2" y="4" width="20" height="16" rx="3"/><path d="M6 9v6" stroke-width="3"/>',
  right: '<rect x="2" y="4" width="20" height="16" rx="3"/><path d="M18 9v6" stroke-width="3"/>',
  corner: '<rect x="2" y="4" width="20" height="16" rx="3"/><circle cx="16" cy="10" r="2" fill="currentColor"/>',
  up: '<path d="M5 15l7-7 7 7"/>',
  down: '<path d="M5 9l7 7 7-7"/>',
  chevron: '<path d="M9 5l7 7-7 7"/>',
  close: '<path d="M6 6l12 12M6 18 18 6"/>',
  trash: '<path d="M3 6h18M6 6l1 15h10l1-15M9 6V3h6v3m-5 4v7m4-7v7"/>',
  terminal: '<rect x="2" y="4" width="20" height="16" rx="3"/><path d="M6 9l3 3-3 3m6 0h5"/>',
  antigravity: '<path d="M12 1.5C13.5 9 15 10.5 22.5 12 15 13.5 13.5 15 12 22.5 10.5 15 9 13.5 1.5 12 9 10.5 10.5 9 12 1.5Z" stroke="none" fill="currentColor"/>',
  claude: Array.from({ length: 7 }, (_, i) => `<path transform="rotate(${i * 180 / 7} 12 12)" d="M12 2v20" stroke-width="2.5"/>`).join(""),
  codex: '<path d="M7 6l-5 6 5 6m10-12 5 6-5 6M14 4l-4 16" stroke-width="2.4"/>',
  opencodeGo: '<path d="M4 3h16v18H4zM9 9h6v6H9z" stroke-width="2.5"/>',
};
const icon = (name, size = 16) => `<svg aria-hidden="true" width="${size}" height="${size}" viewBox="0 0 24 24" stroke="currentColor" fill="none" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">${ICONS[name] ?? ICONS.terminal}</svg>`;
for (const root of [document, $("account-template").content]) {
  for (const i of root.querySelectorAll("[data-icon]")) i.innerHTML = icon(i.dataset.icon);
}

let state;
let editing;
let theme;
let toastTimer;
const labelOf = p => p.accountAlias ? `${p.name} · ${p.accountAlias}` : p.name;
const colorOf = key => (COLORS[key] || COLORS.auroraCyan)[theme === "light" ? 1 : 2];
const capOf = s => Math.max(1, Math.min(4, s.maxConcentricRings || 4));
const valueOf = w => w && Number.isFinite(w.remainingPercent) ? `${Math.round(w.remainingPercent)}%` : "—";

function toast(message, duration = 3600) {
  clearTimeout(toastTimer);
  $("notice").querySelector("span").textContent = message;
  $("notice").hidden = false;
  toastTimer = setTimeout(() => $("notice").hidden = true, duration);
}

function feedback(message, error = false) {
  if (!$("editor").open) return toast(message, error ? 6000 : 3600);
  $("feedback").textContent = message;
  $("feedback").hidden = !message;
  $("feedback").classList.toggle("error", error);
  if (message) $("feedback").scrollIntoView({ block: "nearest" });
}

function handle(action) {
  return async e => {
    try {
      await action(e);
    } catch (err) {
      feedback(err.message || String(err), true);
    }
  };
}

function applyTheme() {
  const mode = state.settings.glassTheme || "auto";
  const selected = { auto: schemes.matches ? "light" : "mist", frostedLight: "light", softMist: "mist", obsidianDark: "dark" };
  document.documentElement.dataset.theme = theme = selected[mode] || selected.auto;
  nativeWindow?.getCurrentWindow?.()?.setTheme?.(mode === "auto" ? null : theme === "light" ? "light" : "dark")?.catch(() => {});
  for (const swatch of $("swatches").querySelectorAll("input")) {
    swatch.parentNode.style.setProperty("--brand", colorOf(swatch.value));
  }
}

// A refresh can arrive at any time. Patch the live rows, never recreate open forms.
function render(payload) {
  const priorMode = state?.settings.glassTheme;
  state = payload;
  const s = state.settings;
  motion.setMode(s.motionMode);
  if (!theme || s.glassTheme !== priorMode) applyTheme();
  renderAccounts(s);
  for (const control of document.querySelectorAll("[data-setting]")) {
    const key = control.dataset.setting;
    const value = key === "motionMode" ? s.motionMode || "auto" : s[key];
    if (control.type === "checkbox") control.checked = value;
    else if (control.type === "radio") control.checked = String(value) === control.value;
    else if (control.value !== String(value)) control.value = value;
    if (control.dataset.setting.endsWith("Threshold")) control.disabled = !s.quotaAlertEnabled;
  }
  $("refresh").disabled = !s.providers.some(p => p.isEnabled) || $("refresh").getAttribute("aria-busy") === "true";
}

// Writes carry a whole settings object. Serialize edits so queued events start from
// the last acknowledged state, including changes from the floating widget.
let pendingWrite = Promise.resolve();
function save(change, tokenUpdates) {
  const write = pendingWrite.then(async () => {
    const settings = structuredClone(state.settings);
    change(settings);
    render(await core.invoke("save_app_settings", { settings, ...(tokenUpdates && {tokenUpdates}) }));
  });
  pendingWrite = write.catch(() => render(state));
  return write;
}

function visibleRings(s) {
  const pinned = s.providers.filter(p => p.isEnabled && p.showInRings);
  const ready = pinned.filter(p => !["notConfigured", "idle"].includes(state.snapshots[p.id]?.status) || state.cachedIds.includes(p.id));
  return (s.hideUnconfiguredRings && ready.length ? ready : pinned).slice(0, capOf(s));
}

function pin(s, provider) {
  const shown = visibleRings(s);
  if (shown.length >= capOf(s)) return false;
  const hidden = s.providers.filter(p => p.isEnabled && p.showInRings && !shown.includes(p));
  const release = Math.max(0, hidden.length + shown.length + 1 - capOf(s));
  for (const p of hidden.slice(0, release)) p.showInRings = false;
  provider.showInRings = true;
  return true;
}

function renderLegend(rings, cap) {
  $("ring-count").textContent = `${rings.length} / ${cap}`;
  $("orb").innerHTML = rings.length ? rings.map((p, i) => {
    const snap = state.snapshots[p.id];
    const radius = 30 - i * 6;
    const circle = `<circle cx="34" cy="34" r="${radius}" fill="none" stroke-width="4" stroke="${colorOf(p.themeColor)}"`;
    const arc = (w, opacity) => {
      const pct = Math.min(100, Math.max(0, w?.remainingPercent || 0));
      return pct ? `${circle} opacity="${opacity}" transform="rotate(-90 34 34)" pathLength="100" stroke-linecap="round" stroke-dasharray="${pct} 100"/>` : "";
    };
    return `${circle} opacity=".23"/>${arc(snap?.weekly, .4)}${arc(snap?.fiveHour, 1)}`;
  }).join("") : '<circle cx="34" cy="34" r="30" fill="none" stroke="var(--edge)" stroke-width="3" stroke-dasharray="5 4"/>';
  const legend = $("rings");
  if (!rings.length) {
    legend.innerHTML = "<p>添加账号，或点击已启用账号旁的「上环」。</p>";
    return;
  }
  legend.querySelector("p")?.remove();
  rings.forEach((p, i) => {
    let item = legend.children[i];
    if (!item) {
      item = document.createElement("button");
      item.innerHTML = `<b></b><span></span><i>${icon("close", 13)}</i>`;
      legend.append(item);
    }
    item.dataset.id = p.id;
    const siblings = rings.filter(x => x.shortCode === p.shortCode);
    const suffix = siblings.length > 1 ? ` ${siblings.indexOf(p) + 1}` : "";
    const compact = rings.length === 4 || (rings.length >= 3 && labelOf(p).length > 12);
    item.querySelector("span").textContent = compact ? p.shortCode + suffix : labelOf(p);
    item.style.setProperty("--brand", colorOf(p.themeColor));
    item.title = `取消第 ${i + 1} 环 · ${labelOf(p)}`;
    item.setAttribute("aria-label", item.title);
  });
  while (legend.childElementCount > rings.length) legend.lastElementChild.remove();
}

function statusOf(p, snap) {
  if (!p.isEnabled) return "已停用";
  if (snap?.status !== "ready") return snap?.statusMessage || (snap?.status === "loading" ? "正在刷新…" : "待连接");
  const quota = `5h ${valueOf(snap.fiveHour)}   ·   周 ${valueOf(snap.weekly)}`;
  return [snap.isStale ? "上次缓存" : "已连接", quota, snap.accountLabel].filter(Boolean).join("  ·  ");
}

function renderAccounts(s) {
  const rings = visibleRings(s);
  renderLegend(rings, capOf(s));
  $("enabled-count").textContent = `${s.providers.filter(p => p.isEnabled).length} 个已启用`;
  const list = $("providers");
  list.hidden = !s.providers.length;
  const existing = new Map([...list.children].map(row => [row.dataset.id, row]));
  // Capture visual positions only when the order changes. The save response
  // and the broadcast can both arrive during the same move.
  const positions = new Map();
  if (motion.enabled && s.providers.some((p, i) => p.id !== list.children[i]?.dataset.id) && list.clientHeight) {
    for (const row of existing.values()) positions.set(row, row.getBoundingClientRect().top);
    for (const row of positions.keys()) motion.cancel(row);
  }
  const active = document.activeElement;
  s.providers.forEach((p, i) => {
    let row = existing.get(p.id);
    if (!row) {
      row = $("account-template").content.firstElementChild.cloneNode(true);
      row.dataset.id = p.id;
      row.querySelector(".avatar").innerHTML = icon(p.kind, 22);
    }
    existing.delete(p.id);
    if (row !== list.children[i]) list.insertBefore(row, list.children[i] || null);
    const title = labelOf(p);
    const snap = state.snapshots[p.id];
    const idx = rings.indexOf(p);
    row.style.setProperty("--brand", colorOf(p.themeColor));
    row.querySelector("strong").textContent = title;
    const status = row.querySelector("small");
    status.textContent = status.title = statusOf(p, snap);
    status.dataset.status = p.isEnabled ? (snap?.isStale ? "stale" : snap?.status) : "disabled";
    const pinBtn = row.querySelector(".pin");
    pinBtn.hidden = !p.isEnabled;
    pinBtn.setAttribute("aria-pressed", p.showInRings);
    pinBtn.querySelector("span").textContent = idx >= 0 ? `第 ${idx + 1} 环` : p.showInRings ? "已隐藏" : "上环";
    pinBtn.title = p.showInRings ? (idx >= 0 ? "取消上环" : "该环未显示，点击可取消上环") : "在悬浮球中显示";
    const toggle = row.querySelector("input");
    toggle.checked = p.isEnabled;
    toggle.setAttribute("aria-label", `启用 ${title}`);
    row.querySelector("[data-action=up]").disabled = !i;
    row.querySelector("[data-action=down]").disabled = i === s.providers.length - 1;
    for (const btn of row.querySelectorAll("button")) {
      const labels = { pin: pinBtn.title, up: "上移", down: "下移", edit: "配置" };
      btn.setAttribute("aria-label", `${labels[btn.dataset.action] || "配置"} ${title}`);
      if (btn !== pinBtn) btn.title = btn.getAttribute("aria-label");
    }
  });
  for (const row of existing.values()) row.remove();
  if (active?.isConnected && active !== document.activeElement) active.focus({ preventScroll: true });
  for (const [row, top] of positions) {
    if (!row.isConnected) continue;
    const dy = Math.round(top - row.getBoundingClientRect().top);
    if (dy) motion.from(row, { transform: `translateY(${dy}px)` }, 240);
  }
}

function findProvider(s, id) {
  const p = s.providers.find(x => x.id === id);
  if (!p) throw new Error("这个账号已被移除，请关闭后重新选择。");
  return p;
}

$("rings").onclick = handle(e => {
  const id = e.target.closest("button")?.dataset.id;
  if (id) return save(s => findProvider(s, id).showInRings = false);
});
$("providers").onchange = handle(e => {
  const id = e.target.closest(".account").dataset.id;
  const enabled = e.target.checked;
  return save(s => findProvider(s, id).isEnabled = enabled);
});
$("providers").onclick = handle(e => {
  const btn = e.target.closest("button");
  if (!btn) return;
  const id = btn.closest(".account").dataset.id;
  const action = btn.dataset.action;
  if (!action || action === "edit") return openEditor(findProvider(state.settings, id));
  return save(s => {
    const p = findProvider(s, id);
    if (action === "pin") {
      if (p.showInRings) p.showInRings = false;
      else if (!pin(s, p)) throw new Error(`已达 ${capOf(s)} 环上限，请先取消一个圆环。`);
      return;
    }
    const i = s.providers.indexOf(p);
    const j = i + (action === "up" ? -1 : 1);
    if (s.providers[j]) [s.providers[i], s.providers[j]] = [s.providers[j], p];
  });
});

function templateAccount(kind) {
  const { providers } = state.settings;
  const prefix = kind === "opencodeGo" ? "opencode" : kind;
  const dirs = providers.map(p => p.configDir.trim().toLowerCase().replace(/\\/g, "/").replace(/\/+$/, ""));
  let n = Math.max(2, providers.filter(p => p.kind === kind).length + 1);
  while (dirs.some(d => d.endsWith(`/${prefix}-${n}`))) n++;
  return {
    kind, ...PLATFORMS[kind], isEnabled: true, showInRings: false, manualToken: "",
    configDir: ["claude", "codex", "opencodeGo"].includes(kind) ? `~/.lumaquota/profiles/${prefix}-${n}` : "",
    customCommand: kind === "custom" ? `Write-Output '{"5h": 85, "weekly": 70, "plan": "Custom"}'` : "",
    accountId: "", accountAlias: kind === "custom" ? "" : `账号 ${n}`,
  };
}

function openEditor(provider) {
  $("notice").hidden = true;
  editing = { id: provider?.id, dirty: false, drafts: new Map(), busy: false };
  $("kind").value = provider?.kind || "claude";
  fillEditor(provider || templateAccount("claude"));
  editing.original = readFields();
  $("editor").showModal();
  $("editor").querySelector(".fields").scrollTop = 0;
  $(provider ? "alias" : "kind").focus();
}

function fillEditor(p) {
  const creating = !editing.id;
  const custom = p.kind === "custom";
  const agy = p.kind === "antigravity";
  const codex = p.kind === "codex";
  const { providers } = state.settings;
  editing.kind = p.kind;
  $("editor-title").textContent = $("editor-title").title = creating ? "添加账号" : `配置 ${labelOf(p)}`;
  $("kind").closest("label").hidden = !creating;
  $("name").closest("label").hidden = $("code").closest("label").hidden = !(creating && custom);
  $("name").value = custom ? p.name : "";
  $("code").value = custom ? p.shortCode : "";
  $("alias").value = p.accountAlias;
  $("dir").closest("label").hidden = custom || agy;
  $("dir").value = p.configDir;
  $("accid").closest("label").hidden = !(agy || codex);
  $("account-label").textContent = agy ? "绑定邮箱" : "Account ID";
  $("accid").placeholder = agy ? "留空自动识别当前登录邮箱" : "可选";
  $("accid").value = p.accountId;
  $("agy-info").hidden = !agy;
  $("cmd").closest("label").hidden = $("custom-info").hidden = !custom;
  $("cmd").value = p.customCommand;
  $("cmd").required = custom;
  for (const input of $("swatches").querySelectorAll("input")) input.checked = input.value === p.themeColor;
  $("token").closest("label").hidden = agy || custom;
  $("token").value = p.token || "";
  updateTokenHint(p.kind);
  $("login").hidden = !["claude", "codex", "antigravity"].includes(p.kind);
  $("delete").hidden = creating || (DEFAULT_IDS.has(p.id) && providers.filter(x => x.kind === p.kind).length === 1);
  $("save").textContent = creating ? "添加并测试" : p.isEnabled ? "保存并测试" : "保存";
  $("feedback").hidden = true;
}

function updateTokenHint(kind) {
  const hasToken = state.configuredTokenIds.includes(editing.id);
  $("clear-token").hidden = !hasToken;
  $("clear-token").textContent = editing.clearToken ? "撤销" : "清除";
  if (editing.clearToken) {
    $("token").placeholder = "保存后清除，输入新值可替换";
    return;
  }
  $("token").placeholder = hasToken ? "已保存，留空保持不变" : kind === "codex"
    ? "留空使用本地凭证，或粘贴 Token / auth.json" : "留空使用本地凭证";
}

function readFields() {
  return {
    accountAlias: $("alias").value,
    themeColor: $("swatches").querySelector(":checked")?.value || PLATFORMS[editing.kind].themeColor,
    configDir: $("dir").value,
    accountId: $("accid").value,
    customCommand: $("cmd").value,
  };
}

function confirmAction(title, text, action) {
  $("confirm-title").textContent = title;
  $("confirm-info").textContent = text;
  $("confirm-action").textContent = action;
  const dialog = $("confirm");
  return new Promise(resolve => {
    dialog.oncancel = dialog.onsubmit = e => {
      e.preventDefault();
      dialog.close();
      resolve(e.submitter?.value === "yes");
    };
    dialog.showModal();
  });
}

async function cancelEdit() {
  if (editing.busy) return;
  const dirty = editing.id
    ? editing.clearToken || $("token").value || Object.entries(readFields()).some(([key, value]) => value !== editing.original[key])
    : editing.dirty;
  if (!dirty || await confirmAction("放弃更改？", "尚未保存的账号信息将丢失。", "放弃更改")) $("editor").close();
}

function editorAction(action) {
  return handle(async e => {
    e.preventDefault();
    if (editing.busy) return;
    editing.busy = true;
    const active = document.activeElement;
    const controls = $("account-form").querySelectorAll("button, input, select, textarea");
    controls.forEach(c => c.disabled = true);
    try {
      await action(editing.id);
    } finally {
      controls.forEach(c => c.disabled = false);
      if (editing) editing.busy = false;
      if ($("editor").open && active?.isConnected) active.focus({ preventScroll: true });
    }
  });
}

async function testProvider(id) {
  try {
    const result = await core.invoke("refresh_provider", { id });
    render(result);
    const snap = result.snapshots[id];
    if (snap?.status === "ready" && !snap.isStale) toast("账号已保存，连接正常。");
    else toast(`账号已保存。\n${snap?.statusMessage || "请检查登录状态。"}`, 6000);
  } catch {
    toast("账号已保存，刷新失败。请稍后重试。", 6000);
  }
}

$("add").onclick = () => openEditor();
$("kind").onchange = () => {
  const kind = $("kind").value;
  editing.drafts.set(editing.kind, {
    ...templateAccount(editing.kind), ...readFields(),
    name: $("name").value, shortCode: $("code").value, token: $("token").value
  });
  fillEditor(editing.drafts.get(kind) || templateAccount(kind));
};
$("account-form").oninput = e => { if (e.target !== $("kind")) editing.dirty = true; };
$("editor").oncancel = e => { e.preventDefault(); cancelEdit(); };
$("close-editor").onclick = $("cancel").onclick = cancelEdit;
$("editor").onclose = () => {
  if ($("editor").open) return;
  $("token").value = "";
  $("cmd").value = "";
  editing = null;
};
$("account-form").onsubmit = editorAction(async existingId => {
  const fields = readFields();
  if (editing.kind === "custom" && !fields.customCommand.trim()) throw new Error("请输入 PowerShell 命令。");
  // Keep changes from a login or external refresh if the user did not edit that field.
  for (const key of Object.keys(fields)) {
    if (existingId && fields[key] === editing.original[key]) delete fields[key];
    else fields[key] = fields[key].trim();
  }
  const id = existingId || `${editing.kind}-${crypto.randomUUID()}`;
  const token = $("token").value.trim();
  const { kind } = editing;
  await save(s => {
    if (existingId) {
      Object.assign(findProvider(s, existingId), fields);
      return;
    }
    const p = { ...templateAccount(kind), ...fields, id };
    if (kind === "custom") {
      p.name = $("name").value.trim() || "Custom AI";
      p.shortCode = [...($("code").value.trim() || [...p.name].slice(0, 3).join("")).toUpperCase()].slice(0, 4).join("");
      p.glyph = [...p.name][0].toUpperCase();
    }
    if (kind === "antigravity") {
      const first = s.providers.find(x => x.kind === kind);
      const email = first && state.snapshots[first.id]?.accountLabel;
      if (email && !first.accountId) {
        first.accountId = email;
        first.accountAlias ||= "主账号";
      }
    }
    pin(s, p);
    s.providers.push(p);
  }, token || editing.clearToken ? { [id]: token } : undefined);
  $("editor").close();
  if (findProvider(state.settings, id).isEnabled) {
    toast("已保存，正在测试连接…");
    void testProvider(id);
  } else toast("已保存账号设置。");
});
$("login").onclick = editorAction(async () => {
  const kind = editing.kind;
  const configDir = $("dir").value.trim();
  await core.invoke("open_terminal_login", { kind, configDir });
  feedback("已打开终端。完成授权后，请在这里保存账号。");
});
$("clear-token").onclick = editorAction(async () => {
  if (!editing.clearToken) {
    if (!await confirmAction("清除手动 Token？", "保存账号后改用本地凭证，取消编辑可保留原凭证。", "清除")) return;
    $("token").value = "";
    editing.dirty = true;
  }
  editing.clearToken = !editing.clearToken;
  updateTokenHint(editing.kind);
});
$("token").oninput = () => {
  if (editing.clearToken && $("token").value.trim()) {
    editing.clearToken = false;
    updateTokenHint(editing.kind);
  }
};
$("delete").onclick = editorAction(async id => {
  const p = findProvider(state.settings, id);
  if (!await confirmAction("删除账号？", `将移除「${labelOf(p)}」及其在 LumaQuota 中保存的凭证和额度缓存。不会删除 CLI 登录目录。`, "删除")) return;
  await save(s => { s.providers = s.providers.filter(x => x.id !== id); });
  $("editor").close();
  toast("账号已移除。");
});

function sampleOrb(key) {
  const light = key === "frostedLight";
  const bg = light ? "#fff" : key === "softMist" ? "#3a4555" : "#1c2330";
  const stroke = light ? "#0a9e95" : "#42e0c1";
  const secondary = light ? "#657693" : "#c1d2ef";
  return `<span class="sample ${key}"><svg viewBox="0 0 86 52" aria-hidden="true">
    <rect x="2" y="9" width="63" height="34" rx="10" fill="${key === "auto" ? "#fff" : bg}"/>
    <path d="M11 20h20m-20 6h28m-28 6h16" stroke="${key === "auto" ? "#657693" : secondary}" stroke-width="3" opacity=".75" stroke-linecap="round"/>
    <circle cx="61" cy="26" r="23" fill="${bg}" stroke="#93a8ca" stroke-opacity=".4"/>
    <g fill="none" transform="rotate(-90 61 26)" stroke-linecap="round" stroke-width="3.5">
      <circle cx="61" cy="26" r="17" stroke="${stroke}" stroke-dasharray="84 116"/>
      <circle cx="61" cy="26" r="11" stroke="${secondary}" stroke-dasharray="40 70"/>
    </g></svg></span>`;
}

const themes = { auto: "跟随系统", frostedLight: "清雅云白", softMist: "柔雾冷灰", obsidianDark: "深邃曜石" };
for (const [key, title] of Object.entries(themes)) {
  $("themes").insertAdjacentHTML("beforeend", `<label><input type="radio" name="theme" value="${key}" data-setting="glassTheme">${sampleOrb(key)}${title}</label>`);
}
for (const [key, [name]] of Object.entries(COLORS)) {
  $("swatches").insertAdjacentHTML("beforeend", `<label title="${name}"><input type="radio" name="color" value="${key}" aria-label="${name}"></label>`);
}
for (const n of [1, 2, 3, 4]) {
  $("capacity").insertAdjacentHTML("beforeend", `<label><input type="radio" name="cap" value="${n}" data-setting="maxConcentricRings">${n} 环</label>`);
}
for (const select of document.querySelectorAll("select[data-setting$=Threshold]")) {
  for (const n of [0, 5, 10, 15, 20, 25, 30, 40, 50, 60, 70, 80]) select.add(new Option(n ? `≤ ${n}%` : "关闭", n));
}
for (const control of document.querySelectorAll("[data-setting]")) {
  control.onchange = handle(() => {
    const key = control.dataset.setting;
    const value = control.type === "checkbox" ? control.checked : typeof state.settings[key] === "number" ? Number(control.value) : control.value;
    return save(s => s[key] = value);
  });
}
schemes.onchange = () => {
  if (state?.settings.glassTheme === "auto") {
    applyTheme();
    renderAccounts(state.settings);
  }
};
$("test-alert").onclick = handle(() => {
  if (!visibleRings(state.settings).length) return toast("请先选一个账号上环。");
  return core.invoke("trigger_test_alert");
});
for (const btn of document.querySelectorAll("[data-snap]")) {
  btn.onclick = handle(() => core.invoke("snap_preset", { preset: btn.dataset.snap }));
}
$("notice").querySelector("button").onclick = () => $("notice").hidden = true;
$("refresh").onclick = handle(async () => {
  $("refresh").disabled = true;
  $("refresh").setAttribute("aria-busy", true);
  $("refresh").querySelector("span").textContent = "刷新中…";
  try {
    render(await core.invoke("refresh_all", { force: true }));
    toast("已完成刷新。");
  } finally {
    $("refresh").setAttribute("aria-busy", false);
    $("refresh").querySelector("span").textContent = "全部刷新";
    $("refresh").disabled = !state.settings.providers.some(p => p.isEnabled);
  }
});

const tabs = [...document.querySelectorAll("[role=tab]")];
const tabBar = document.querySelector("[role=tablist]");
function positionIndicator() {
  const current = tabBar.querySelector('[aria-selected="true"]');
  tabBar.style.setProperty("--tab-left", current.offsetLeft + "px");
  tabBar.style.setProperty("--tab-width", current.offsetWidth + "px");
}
new ResizeObserver(positionIndicator).observe(tabBar);
positionIndicator();

function selectTab(selected) {
  const previous = tabs.findIndex(tab => tab.getAttribute("aria-selected") === "true");
  const index = tabs.indexOf(selected);
  if (index === previous) return;
  const main = document.querySelector("main");
  for (const tab of tabs) {
    const active = tab === selected;
    tab.setAttribute("aria-selected", active);
    tab.tabIndex = active ? 0 : -1;
    $(tab.getAttribute("aria-controls")).hidden = !active;
  }
  positionIndicator();
  main.scrollTop = 0;
  const offset = index > previous ? 12 : -12;
  motion.from($(selected.getAttribute("aria-controls")), {
    opacity: .35, transform: `translateX(${offset}px)`,
  }, 220);
}
tabs.forEach((tab, index) => {
  tab.onclick = () => selectTab(tab);
  tab.onkeydown = e => {
    const positions = { ArrowLeft: index - 1, ArrowRight: index + 1, Home: 0, End: tabs.length - 1 };
    if (!(e.key in positions)) return;
    e.preventDefault();
    const next = tabs[(positions[e.key] + tabs.length) % tabs.length];
    selectTab(next);
    next.focus();
  };
});

async function init() {
  try {
    await events.listen("lumaquota://state", e => render(e.payload));
    const payload = await core.invoke("get_state");
    render(state || payload);
    $("loading").hidden = true;
    document.querySelector("main").hidden = false;
    if (app?.getVersion) $("version").textContent = `v${await app.getVersion()}`;
  } catch (err) {
    if (!state) $("loading").textContent = "无法读取偏好设置，请重新打开窗口。";
    toast(err.message || String(err), 8000);
  }
}

init();
