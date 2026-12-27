"""Offline Edge regression checks. Run python -B windows/tests/ui_motion.py.

Use the smoke test's mock IPC. Seek actual browser animations so a slow
machine can still check intermediate frames and interrupted transitions.
"""
from playwright.sync_api import expect, sync_playwright

from ui_smoke import MOCK, UI


def motion(page, mode):
    page.evaluate("v => { data.settings.motionMode = v; return sendUpdate(); }", mode)


def settle(page):
    page.evaluate("() => document.getAnimations().forEach(a => a.finish())")


def midway(target, prop, css=False):
    """Sample a transition or scripted effect at 0%, 25%, and 100%."""
    return target.evaluate("""(el, [name, css]) => {
        const measure = () => parseFloat(getComputedStyle(el)[name]);
        measure();
        const a = el.getAnimations().find(x => css ? x.transitionProperty === name
                                                 : x.effect.getKeyframes().some(f => name in f));
        if (!a) throw Error('Missing animation on ' + el.className + ' for ' + name);
        const {duration, delay} = a.effect.getTiming();
        a.pause();
        const at = t => { a.currentTime = delay + duration * t; return measure(); };
        const start = at(0), end = at(1);
        return [start, at(.25), end];
    }""", [prop, css])


def widget(page):
    page.goto((UI / "index.html").as_uri())
    root = page.locator("html")
    shell = page.locator("#shell")
    expect(root).to_have_attribute("data-motion", "reduced")
    motion(page, "smooth")
    expect(root).to_have_attribute("data-motion", "smooth")
    shell.hover()
    expect(page.locator("#shell.mode-orb")).to_be_visible()
    start, mid, end = midway(shell, "width", css=True)
    assert start == 14 and start < mid < end
    # Stop near the start of the reveal. Move directly to the second ring's
    # final position, outside the current CSS box but inside the Win32 target.
    target = shell.evaluate("""shell => {
        for (const a of shell.getAnimations()) {
            a.pause();
            a.currentTime = 10;
        }
        return window.hits.find(h => h.kind === "circle");
    }""")
    x, y = target["cx"], target["cy"]
    radii = page.locator("#orb-layer").evaluate("el => el._metrics.ringMetrics.map(m => m.r)")
    assert shell.bounding_box()["x"] > x
    page.mouse.move(x, y - radii[1])
    drawer = page.locator("#drawer")
    expect(drawer.locator(".drawer-title")).to_contain_text("Codex")
    assert 0 < midway(drawer, "opacity", css=True)[1] < 1
    settle(page)
    page.mouse.move(x, y)
    expect(drawer.locator(".drawer-overview-row")).to_have_count(4)
    settle(page)

    # An overview update must animate only the changed provider, from its own
    # displayed width. The neighboring meter is at 0%, even during refresh.
    first = drawer.locator(".bar-fill").first
    before = first.bounding_box()["width"]
    page.evaluate("() => { data.snapshots.antigravity.fiveHour.remainingPercent = 30; return sendUpdate(); }")
    start, mid, end = midway(first, "width")
    assert abs(before - start) < .1 and start > mid > end
    assert drawer.locator(".bar-fill").nth(1).bounding_box()["width"] == 0
    settle(page)

    def ring(i):
        page.mouse.move(x, y - radii[i])
        expect(drawer.locator(".drawer-title")).to_contain_text(["Antigravity", "Codex"][i])

    ring(0)
    settle(page)
    ring(1)
    start, mid, end = midway(first, "width")
    assert start > mid > end == 0
    ring(0)
    resumed, back, end = midway(first, "width")
    assert abs(resumed - mid) < .1 and resumed < back < end
    motion(page, "reduced")
    assert first.evaluate("e => e.getAnimations().length") == 0
    assert abs(first.bounding_box()["width"] - end) < .1

    motion(page, "smooth")
    page.mouse.click(x, y)
    start, mid, end = midway(shell, "width", css=True)
    assert start < mid < end
    page.keyboard.press("Escape")
    expect(page.locator("#shell.mode-orb")).to_be_visible()
    settle(page)
    assert shell.bounding_box()["width"] == start
    expect(page.locator("#expanded-layer")).to_have_attribute("inert", "")
    motion(page, "auto")
    expect(root).to_have_attribute("data-motion", "reduced")
    page.emulate_media(reduced_motion="no-preference")
    expect(root).to_have_attribute("data-motion", "smooth")
    motion(page, "reduced")
    page.mouse.click(x, y)
    expect(shell).to_have_css("transition-duration", "0s")
    assert page.evaluate("document.getAnimations().length") == 0


def settings(page):
    page.emulate_media(reduced_motion="reduce")
    page.set_viewport_size({"width": 640, "height": 580})
    page.goto((UI / "settings.html").as_uri())
    page.locator("#tab-appearance").click()
    mode = page.locator("[data-setting=motionMode]")
    expect(mode).to_have_value("auto")
    expect(page.locator("#motion-status")).to_contain_text("已关闭")
    mode.select_option("smooth")
    expect(page.locator("html")).to_have_attribute("data-motion", "smooth")
    page.locator("#tab-accounts").click()
    assert 0 < midway(page.locator("#accounts"), "opacity")[1] < 1
    settle(page)
    row = page.locator('[data-id="antigravity"].account')
    row.locator("[data-action=down]").click()
    expect(page.locator("#providers .account").nth(1)).to_have_attribute("data-id", "antigravity")
    assert row.evaluate("e => e.getAnimations().some(a => a.effect.getKeyframes().some(f => f.transform))")
    motion(page, "reduced")
    expect(row).to_have_css("transform", "none")


if __name__ == "__main__":
    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel="msedge")
        page = browser.new_page(viewport={"width": 480, "height": 620}, offline=True,
                                locale="zh-CN", reduced_motion="reduce")
        page.set_default_timeout(4000)
        errors = []
        page.on("pageerror", lambda error: errors.append(error))
        page.add_init_script(MOCK)
        widget(page)
        settings(page)
        assert not errors, errors
        browser.close()
    print("Widget and preferences motion checks passed")
