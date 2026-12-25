import AppKit
import Foundation

extension Notification.Name {
    static let lumaQuotaWakeup = Notification.Name("dev.lumaquota.app.wakeup")
}

@main
struct LumaQuotaEntry {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        // Single-instance guard: wake up existing running instance (even if orb was hidden) before exiting (BUG-15.8)
        if let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty {
                DistributedNotificationCenter.default().post(name: .lumaQuotaWakeup, object: nil)
                exit(0)
            }
        }

        let delegate = LumaQuotaAppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
final class LumaQuotaAppDelegate: NSObject, NSApplicationDelegate {
    private var floatingController: FloatingQuotaController?
    private var menuBarController: QuotaMenuBarController?
    private var settingsController: QuotaSettingsWindowController?
    private var wakeupObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()

        let store = QuotaStore.shared

        let floating = FloatingQuotaController(
            store: store,
            onOpenSettings: { [weak self] in self?.settingsController?.show() },
            onQuit: { NSApp.terminate(nil) }
        )
        self.floatingController = floating

        let settings = QuotaSettingsWindowController(
            store: store,
            onSnapPreset: { [weak floating] preset in
                floating?.snapToScreenPreset(preset)
            }
        )
        self.settingsController = settings

        let menuBar = QuotaMenuBarController(
            store: store,
            floatingController: floating,
            onOpenSettings: { [weak settings] in settings?.show() },
            onQuit: { NSApp.terminate(nil) }
        )
        self.menuBarController = menuBar

        wakeupObserver = DistributedNotificationCenter.default().addObserver(
            forName: .lumaQuotaWakeup,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.floatingController?.show()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let wakeupObserver {
            DistributedNotificationCenter.default().removeObserver(wakeupObserver)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        floatingController?.show()
        return true
    }

    /// Standard AppKit responder menu so Cmd+V / Cmd+C / Cmd+X / Cmd+A / Cmd+Z / Cmd+W work reliably in LSUIElement settings windows.
    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "LumaQuota")
        appMenu.addItem(withTitle: "退出 LumaQuota", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
