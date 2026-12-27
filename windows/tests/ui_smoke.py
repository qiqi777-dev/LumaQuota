"""Offline UI checks. On Windows with Edge and Playwright for Python, run
python windows/tests/ui_smoke.py. No Rust process or real account is used.
"""
from pathlib import Path

from playwright.sync_api import expect, sync_playwright


UI = Path(__file__).resolve().parents[1] / "ui"
MOCK = """
const providers = ["antigravity", "codex", "claude", "opencodeGo"].map((kind, i) => ({
  kind, id: kind, name: ["Antigravity", "GPT / Codex", "Claude", "OpenCode Go"][i],
  shortCode: ["AGY", "GPT", "CLD", "OCG"][i], themeColor: ["auroraCyan", "pearlWhite", "terracottaOrange", "electricIndigo"][i],
  isEnabled: true, showInRings: true, configDir: "", customCommand: "", accountId: "", accountAlias: ""
}));
const quota = (label, remainingPercent, hours) => ({
  label, remainingPercent, resetIso: new Date(Date.now() + hours * 3600000).toISOString()
});
window.data = {
  settings: {providers, maxConcentricRings: 4, anchorTop: false, anchorRight: true, anchorX: 1920, anchorY: 970,
    edgeAutoHideEnabled: true, dockedEdge: "right", glassTheme: "obsidianDark", uiScaleMode: "auto",
    orbCenterDisplayMode: "lowestQuota", quotaAlertEnabled: false, hideUnconfiguredRings: true},
  cachedIds: [], configuredTokenIds: ["codex"],
  snapshots: Object.fromEntries(providers.map((p,i) => [p.id, {
    ...p, status: "ready", fetchedAtMs: Date.now(), accountLabel: "demo@example.com",
    fiveHour: i === 2 ? null : quota("5h", i === 1 ? 0 : 80, 3),
    weekly: quota("周", i === 2 ? 27 : 54, 24)
  }]))
};
window.handlers = {};
window.sendUpdate = () => handlers["lumaquota://state"]({payload: structuredClone(data)});
window.__TAURI__ = {
  event: {listen: async (n,f) => { handlers[n] = f; }},
  core: {invoke: async (cmd,args) => {
    if (cmd === "get_monitor_info") return {x:0, y:0, width:1920, height:1040, scaleFactor:1};
    if (cmd === "set_hit_regions") window.hits = args.regions;
    if (cmd === "refresh_all") {
      window.requests = (window.requests || 0) + 1;
      await new Promise(resolve => window.releaseRefresh = resolve);
    }
    if (cmd === "save_app_settings") {
      data.settings = args.settings;
      await sendUpdate();
    }
    return structuredClone(data);
  }}
};
"""


def widget(page):
    page.goto((UI / "index.html").as_uri())
    page.locator("#shell.mode-sliver").hover()
    orb = page.locator("#shell.mode-orb")
    orb.hover()
    expect(page.locator("#drawer")).to_have_attribute("aria-hidden", "false")
    expect(page.locator(".drawer-overview-row").nth(2)).to_contain_text("周 27%")
    assert page.locator(".drawer-overview-row").nth(2).inner_text().count("27%") == 1
    expect(page.locator('[data-ring-id="codex"] .ring-fh')).to_have_attribute("opacity", "0")
    expect(page.locator('[data-sliver-id="codex"] .sliver-fill-fh')).to_have_css("height", "0px")

    refresh = page.locator('[data-drawer-act="refresh"]')
    box = refresh.bounding_box()
    page.mouse.move(box["x"] + 10, box["y"] + 10, steps=14)
    refresh.click()
    page.locator('[data-drawer-act="expand"]').click()
    expect(page.locator("#btn-refresh")).to_have_attribute("aria-busy", "true")
    page.locator("#btn-refresh").evaluate("b => b.click()")
    assert page.evaluate("window.requests") == 1
    page.evaluate("window.releaseRefresh()")
    expect(page.locator("#btn-refresh")).to_have_attribute("aria-busy", "false")
    expect(page.locator(".card-row")).to_have_count(4)
    assert page.locator(".exp-cards").evaluate("e => e.scrollHeight <= e.clientHeight + 1")

    reset = page.locator("button.bar-reset").first
    reset.click()
    expect(reset).to_contain_text(":")
    page.evaluate("sendUpdate()")
    expect(reset).to_be_focused()
    page.locator("#btn-sort").click()
    page.locator('[data-move-id="antigravity"][data-move-dir="1"]').click()
    expect(page.locator(".card-row").first).to_have_attribute("data-account", "codex")
    page.keyboard.press("Escape")
    expect(page.locator("#expanded-layer")).to_have_attribute("inert", "")


def settings(page):
    page.set_viewport_size({"width": 560, "height": 440})
    page.goto((UI / "settings.html").as_uri())
    page.locator('[data-id="codex"] .edit').click()
    page.fill("#alias", "工作")
    page.evaluate("sendUpdate()")
    expect(page.locator("#alias")).to_be_focused()
    expect(page.locator("#alias")).to_have_value("工作")
    page.locator("#clear-token").click()
    page.locator("#confirm-action").click()
    page.locator("#cancel").click()
    page.locator("#confirm-action").click()
    expect(page.locator("#editor")).not_to_be_visible()
    assert page.evaluate("data.settings.providers[1].accountAlias") == ""
    assert page.evaluate("data.configuredTokenIds") == ["codex"]
    page.locator("#tab-appearance").click()
    page.locator('[value="frostedLight"]').click()
    expect(page.locator("html")).to_have_attribute("data-theme", "light")
    assert page.locator("main").evaluate("el => el.scrollWidth <= el.clientWidth")


if __name__ == "__main__":
    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel="msedge")
        pg = browser.new_page(viewport={"width": 480, "height": 620}, offline=True,
                              reduced_motion="reduce", locale="zh-CN")
        pg.set_default_timeout(4000)
        errors = []
        pg.on("pageerror", lambda e: errors.append(e))
        pg.add_init_script(MOCK)
        widget(pg)
        settings(pg)
        assert not errors, errors
        browser.close()
    print("Widget and preferences checks passed")
