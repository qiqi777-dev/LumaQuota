import AppKit
import SwiftUI

@MainActor
final class QuotaMenuBarController: NSObject, NSPopoverDelegate {
    private let store: QuotaStore
    private let floatingController: FloatingQuotaController
    private let onOpenSettings: () -> Void
    private let onQuit: () -> Void

    private var statusItem: NSStatusItem
    private var popover: NSPopover
    private var lastPopoverCloseTime: CFAbsoluteTime = 0

    init(
        store: QuotaStore,
        floatingController: FloatingQuotaController,
        onOpenSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.store = store
        self.floatingController = floatingController
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        setupPopover()
        setupStatusItem()
        updateStatusTitle()

        store.onMenuBarUpdate = { [weak self] in
            self?.updateStatusTitle()
        }
    }

    private func setupPopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    private func setupStatusItem() {
        guard let button = statusItem.button else { return }
        if let image = NSImage(systemSymbolName: "circle.circle", accessibilityDescription: "LumaQuota") {
            let cfg = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .semibold)
            let styled = image.withSymbolConfiguration(cfg) ?? image
            styled.isTemplate = true
            button.image = styled
            button.imagePosition = .imageLeading
        }
        button.target = self
        button.action = #selector(handleStatusBarClick(_:))
        // Listen to both leftMouseDown & rightMouseDown (plus Control+click) for crisp native UX
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
    }

    func updateStatusTitle() {
        guard let button = statusItem.button else { return }
        let summary = store.menuBarSummaryText
        if summary.isEmpty {
            button.title = ""
        } else {
            button.title = " " + summary
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        }
    }

    @objc private func handleStatusBarClick(_ sender: AnyObject?) {
        guard let button = statusItem.button else { return }
        let event = NSApp.currentEvent
        let isContextTrigger = event?.type == .rightMouseDown ||
            (event?.type == .leftMouseDown && (event?.modifierFlags.contains(.control) == true))

        if isContextTrigger {
            if popover.isShown { popover.performClose(nil) }
            showContextMenu(from: button)
            return
        }

        // Strict toggle: 1st click opens, 2nd click closes reliably (synchronized with MainActor.assumeIsolated in popoverDidClose!)
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        if CFAbsoluteTimeGetCurrent() - lastPopoverCloseTime < 0.25 {
            return
        }

        store.now = Date()
        store.isMenuBarPopoverOpen = true

        let contentView = QuotaMenuBarPopoverView(
            store: store,
            isWidgetVisible: { [weak self] in self?.floatingController.isVisible ?? false },
            onToggleWidget: { [weak self] in self?.floatingController.toggleVisibility() },
            onSnapPreset: { [weak self] preset in self?.floatingController.snapToScreenPreset(preset) },
            onRefresh: { [weak self] in
                guard let self else { return }
                Task { await self.store.refreshAll(force: true) }
            },
            onOpenSettings: { [weak self] in
                self?.popover.performClose(nil)
                self?.onOpenSettings()
            },
            onQuit: { [weak self] in
                self?.onQuit()
            }
        )
        popover.contentViewController = NSHostingController(rootView: contentView)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        store.acknowledgeAllAlerts()
    }

    func popoverDidClose(_ notification: Notification) {
        // AppKit invokes delegate synchronously on main thread — update timestamp synchronously so 2nd-click debounce never races!
        self.lastPopoverCloseTime = CFAbsoluteTimeGetCurrent()
        self.store.isMenuBarPopoverOpen = false
        self.popover.contentViewController = nil
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        let toggleTitle = floatingController.isVisible ? "隐藏桌面悬浮球" : "显示桌面悬浮球"
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(menuToggleWidget), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let dockRight = NSMenuItem(title: "悬浮球贴靠右边缘", action: #selector(menuDockRight), keyEquivalent: "")
        dockRight.target = self
        menu.addItem(dockRight)

        menu.addItem(.separator())

        let refreshItem = NSMenuItem(title: "立即刷新全部平台", action: #selector(menuRefresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let settingsItem = NSMenuItem(title: "偏好设置…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 LumaQuota", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func menuToggleWidget() { floatingController.toggleVisibility() }
    @objc private func menuDockRight() { floatingController.snapToScreenPreset(.dockRightEdge) }
    @objc private func menuRefresh() { Task { await store.refreshAll(force: true) } }
    @objc private func menuOpenSettings() { onOpenSettings() }
    @objc private func menuQuit() { onQuit() }
}
