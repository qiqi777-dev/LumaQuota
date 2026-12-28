import AppKit
import Combine
import QuartzCore
import SwiftUI

@MainActor
final class FloatingQuotaController {
    private let store: QuotaStore
    private let onOpenSettings: () -> Void
    private let onQuit: () -> Void

    private var panel: FloatingQuotaPanel?
    private var cancellables: Set<AnyCancellable> = []

    private var peekInTimer: Timer?
    private var retractTimer: Timer?
    private var drawerCloseTimer: Timer?
    private var alertAckTimer: Timer?
    private var isContextMenuTracking: Bool = false

    // Fixed transparent Metal canvas — accommodates up to 1.25x scaled Expanded Card (~380pt) and Orb+Drawer (~350pt) with generous 34pt shadow margin!
    private let canvasSize = CGSize(width: 500, height: 680)
    private let shadowMargin: CGFloat = 34
    private let edgeSnapThreshold: CGFloat = 16

    init(
        store: QuotaStore,
        onOpenSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.store = store
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit
        setupPanel()
        observeStoreAndScreen()
    }

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func show() {
        validateAnchorOnCurrentScreens()
        applyPanelPositionFromAnchor()
        panel?.orderFrontRegardless()
    }

    func hide() {
        cancelTimers()
        resetAllHoverAndDrawerState()
        panel?.orderOut(nil)
    }

    func toggleVisibility() {
        if isVisible { hide() } else { show() }
    }

    func toggleExpanded() {
        cancelTimers()
        store.orbHoverTarget = .none
        store.activeDrawerTarget = .none
        store.isHoveringDrawer = false

        switch store.visualMode {
        case .expandedCard:
            store.acknowledgeAllAlerts()
            store.isSortingExpanded = false
            store.expandedSlotHint = nil
            if store.settings.edgeAutoHideEnabled && store.settings.dockedEdge != .none && !store.isHoveringOrb {
                store.visualMode = .edgeSliver
            } else {
                store.visualMode = .compactOrb
            }
            // Restore exact persisted anchor after any temporary expanded-card screen clamp
            applyPanelPositionFromAnchor()
        case .compactOrb, .edgeSliver:
            store.now = Date()
            store.acknowledgeAllAlerts()
            store.visualMode = .expandedCard
            store.refreshUnpinnedIfStale()
            ensureExpandedCardFitsOnScreen()
        }
    }

    func snapToScreenPreset(_ preset: ScreenPositionPreset) {
        cancelTimers()
        resetAllHoverAndDrawerState()
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let vf = screen.visibleFrame

        switch preset {
        case .dockRightEdge:
            store.updateSettings(disableAnimation: true) { s in
                s.dockedEdge = .right
                s.anchorRight = true
                s.anchorTop = true
                s.anchorX = Double(vf.maxX)
                s.anchorY = Double(vf.maxY - 140)
            }
            store.visualMode = store.settings.edgeAutoHideEnabled ? .edgeSliver : .compactOrb

        case .dockLeftEdge:
            store.updateSettings(disableAnimation: true) { s in
                s.dockedEdge = .left
                s.anchorRight = false
                s.anchorTop = true
                s.anchorX = Double(vf.minX)
                s.anchorY = Double(vf.maxY - 140)
            }
            store.visualMode = store.settings.edgeAutoHideEnabled ? .edgeSliver : .compactOrb

        case .topRightFloating:
            store.updateSettings(disableAnimation: true) { s in
                s.dockedEdge = .none
                s.anchorRight = true
                s.anchorTop = true
                s.anchorX = Double(vf.maxX - 24)
                s.anchorY = Double(vf.maxY - 140)
            }
            store.visualMode = .compactOrb

        case .bottomRightFloating:
            store.updateSettings(disableAnimation: true) { s in
                s.dockedEdge = .none
                s.anchorRight = true
                s.anchorTop = false
                s.anchorX = Double(vf.maxX - 24)
                s.anchorY = Double(vf.minY + 24)
            }
            store.visualMode = .compactOrb
        }

        applyPanelPositionFromAnchor()
        panel?.orderFrontRegardless()
    }

    // MARK: - Panel Setup

    private func setupPanel() {
        let initialRect = NSRect(origin: .zero, size: canvasSize)
        let panel = FloatingQuotaPanel(contentRect: initialRect)
        panel.level = store.settings.alwaysOnTop ? .floating : .normal

        let rootView = LumaQuotaWidgetView(
            store: store,
            canvasSize: canvasSize,
            shadowMargin: shadowMargin,
            onHoverOrbChanged: { [weak self] hovering in
                self?.handleHoverOrbChanged(hovering)
            },
            onHoverDrawerChanged: { [weak self] hovering in
                self?.handleHoverDrawerChanged(hovering)
            },
            onHoverTargetChanged: { [weak self] target in
                self?.handleHoverTargetChanged(target)
            },
            onToggleExpanded: { [weak self] in
                self?.toggleExpanded()
            },
            onOpenSettings: { [weak self] in
                self?.onOpenSettings()
            },
            onRefresh: { [weak self] in
                guard let self else { return }
                Task { await self.store.refreshAll(force: true) }
            },
            onQuit: { [weak self] in
                self?.onQuit()
            }
        )

        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: canvasSize)
        hosting.wantsLayer = true
        hosting.layer?.isOpaque = false
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting

        panel.onDragBegan = { [weak self] in
            self?.handleDragBegan()
        }
        panel.onDragEnded = { [weak self] newOrigin in
            self?.handleDragEnded(panelOrigin: newOrigin)
        }
        panel.onEscapePressed = { [weak self] in
            guard let self else { return }
            if self.store.visualMode == .expandedCard {
                self.toggleExpanded()
            }
        }

        self.panel = panel
        ensureInitialAnchor()
        validateAnchorOnCurrentScreens()
        applyPanelPositionFromAnchor()
        panel.orderFrontRegardless()
    }

    private func observeStoreAndScreen() {
        store.$settings
            .map(\.alwaysOnTop)
            .removeDuplicates()
            .sink { [weak self] alwaysOnTop in
                self?.panel?.level = alwaysOnTop ? .floating : .normal
            }
            .store(in: &cancellables)

        // Prevent stuck `isHoveringDrawer` after `@Published` didSet (use .receive(on: DispatchQueue.main) to avoid willSet stale reads!) (R2-BUG-05)
        Publishers.CombineLatest3(store.$visualMode, store.$snapshotsByID, store.$settings)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] mode, _, _ in
                guard let self else { return }
                if mode != .compactOrb || self.store.visibleRingSnapshots.count < 2 {
                    if self.store.isHoveringDrawer { self.store.isHoveringDrawer = false }
                    if self.store.activeDrawerTarget != .none { self.store.activeDrawerTarget = .none }
                    if self.store.orbHoverTarget != .none { self.store.orbHoverTarget = .none }
                }
            }
            .store(in: &cancellables)

        // Re-clamp expanded card using the actual NEW measured size (avoids @Published willSet stale height read!) (R2-BUG-05)
        store.$expandedCardSize
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newSize in
                guard let self, self.store.visualMode == .expandedCard else { return }
                self.ensureExpandedCardFitsOnScreen(overrideCardHeight: newSize.height)
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.handleScreenParametersChanged()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.panel?.cancelActiveDragIfNeeded()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.isContextMenuTracking = true
                self.retractTimer?.invalidate()
                self.retractTimer = nil
                self.drawerCloseTimer?.invalidate()
                self.drawerCloseTimer = nil
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.isContextMenuTracking = false
                self.scheduleDrawerCloseIfNeeded()
                self.scheduleEdgeRetractIfNeeded()
            }
            .store(in: &cancellables)
    }

    private func handleScreenParametersChanged() {
        validateAnchorOnCurrentScreens()
        if store.visualMode == .expandedCard {
            ensureExpandedCardFitsOnScreen()
        } else {
            applyPanelPositionFromAnchor()
        }
    }

    // MARK: - Coordinated Hover, Sliding Drawer & Edge Auto-Peek State Machine

    private var isHoveringAnySurface: Bool {
        store.isHoveringOrb || store.isHoveringDrawer
    }

    private func resetAllHoverAndDrawerState() {
        store.isHoveringOrb = false
        store.isHoveringDrawer = false
        store.orbHoverTarget = .none
        store.activeDrawerTarget = .none
    }

    private func handleHoverTargetChanged(_ target: OrbHoverTarget) {
        guard !store.isDragging, store.visualMode == .compactOrb else { return }
        let targetChanged = (store.orbHoverTarget != target)
        store.orbHoverTarget = target

        if target != .none {
            drawerCloseTimer?.invalidate()
            drawerCloseTimer = nil
            store.now = Date()
            store.lastVisibleDrawerTarget = target
            if case .ring(let id) = target {
                store.lastVisibleSingleRingID = id
            }
            if store.activeDrawerTarget != target {
                store.activeDrawerTarget = target
            }
            if targetChanged || alertAckTimer == nil {
                scheduleHoverAlertAcknowledge(for: target)
            }
        } else {
            alertAckTimer?.invalidate()
            alertAckTimer = nil
            scheduleDrawerCloseIfNeeded()
        }
    }

    private func handleHoverOrbChanged(_ hovering: Bool) {
        store.isHoveringOrb = hovering
        guard !store.isDragging else { return }

        if hovering {
            retractTimer?.invalidate()
            retractTimer = nil
            drawerCloseTimer?.invalidate()
            drawerCloseTimer = nil

            if store.visualMode == .edgeSliver {
                peekInTimer?.invalidate()
                // Crisp 45ms anti-misfire hover intent delay (responsive yet rock-solid against edge graze)
                peekInTimer = scheduleCommonTimer(interval: 0.045) { [weak self] in
                    guard let self, self.store.isHoveringOrb, self.store.visualMode == .edgeSliver else { return }
                    self.store.visualMode = .compactOrb
                    if self.store.visibleRingSnapshots.count == 1 && self.store.hasUnacknowledgedAlert {
                        self.scheduleHoverAlertAcknowledge(for: .centerOverview)
                    }
                }
            } else if store.visualMode == .compactOrb && store.visibleRingSnapshots.count == 1 && store.hasUnacknowledgedAlert {
                scheduleHoverAlertAcknowledge(for: .centerOverview)
            }
        } else {
            peekInTimer?.invalidate()
            peekInTimer = nil
            alertAckTimer?.invalidate()
            alertAckTimer = nil
            store.orbHoverTarget = .none
            scheduleDrawerCloseIfNeeded()
            scheduleEdgeRetractIfNeeded()
        }
    }

    private func handleHoverDrawerChanged(_ hovering: Bool) {
        if hovering && !store.isDrawerOpen {
            if store.isHoveringDrawer { store.isHoveringDrawer = false }
            return
        }
        store.isHoveringDrawer = hovering
        guard !store.isDragging else { return }

        if hovering {
            retractTimer?.invalidate()
            retractTimer = nil
            drawerCloseTimer?.invalidate()
            drawerCloseTimer = nil
            if store.hasUnacknowledgedAlert && alertAckTimer == nil {
                let drawerTarget = store.activeDrawerTarget != .none ? store.activeDrawerTarget : store.lastVisibleDrawerTarget
                scheduleHoverAlertAcknowledge(for: drawerTarget)
            }
        } else {
            scheduleDrawerCloseIfNeeded()
            scheduleEdgeRetractIfNeeded()
        }
    }

    private func scheduleDrawerCloseIfNeeded() {
        guard !isContextMenuTracking, !store.isHoveringDrawer && store.orbHoverTarget == .none else { return }
        drawerCloseTimer?.invalidate()
        drawerCloseTimer = scheduleCommonTimer(interval: 0.13) { [weak self] in
            guard let self, !self.isContextMenuTracking else { return }
            if !self.store.isHoveringDrawer && self.store.orbHoverTarget == .none {
                self.store.activeDrawerTarget = .none
            }
        }
    }

    private func scheduleEdgeRetractIfNeeded() {
        guard !isContextMenuTracking,
              !isHoveringAnySurface,
              store.settings.edgeAutoHideEnabled,
              store.settings.dockedEdge != .none,
              store.visualMode == .compactOrb else { return }

        retractTimer?.invalidate()
        retractTimer = scheduleCommonTimer(interval: 0.28) { [weak self] in
            guard let self, !self.isContextMenuTracking else { return }
            guard !self.isHoveringAnySurface,
                  !self.store.isDragging,
                  self.store.settings.edgeAutoHideEnabled,
                  self.store.settings.dockedEdge != .none,
                  self.store.visualMode == .compactOrb else { return }
            self.store.activeDrawerTarget = .none
            self.store.visualMode = .edgeSliver
        }
    }

    private func scheduleHoverAlertAcknowledge(for target: OrbHoverTarget) {
        guard store.hasUnacknowledgedAlert else { return }
        alertAckTimer?.invalidate()
        alertAckTimer = scheduleCommonTimer(interval: 0.24) { [weak self] in
            guard let self else { return }
            self.alertAckTimer = nil
            guard self.isHoveringAnySurface else { return }
            switch target {
            case .ring(let id):
                self.store.acknowledgeAlert(for: id)
            case .centerOverview:
                self.store.acknowledgeAllAlerts()
            case .none:
                break
            }
        }
    }

    private func scheduleCommonTimer(interval: TimeInterval, action: @escaping @MainActor () -> Void) -> Timer {
        let t = Timer(timeInterval: interval, repeats: false) { _ in
            Task { @MainActor in
                action()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        return t
    }

    private func cancelTimers() {
        peekInTimer?.invalidate(); peekInTimer = nil
        retractTimer?.invalidate(); retractTimer = nil
        drawerCloseTimer?.invalidate(); drawerCloseTimer = nil
        alertAckTimer?.invalidate(); alertAckTimer = nil
    }

    // MARK: - Zero-Drift Anchor, Multi-Screen Clamping & Edge Snap Math

    private func handleDragBegan() {
        cancelTimers()
        store.isDragging = true
        store.isHoveringDrawer = false
        store.orbHoverTarget = .none
        store.activeDrawerTarget = .none
        if store.visualMode == .edgeSliver {
            store.visualMode = .compactOrb
        }
    }

    private func handleDragEnded(panelOrigin: NSPoint) {
        store.isDragging = false
        let shellSize = currentVisualShellSize()
        let currentOffsetX = store.edgePeekOffsetX

        let innerMinX = panelOrigin.x + shadowMargin
        let innerMaxX = panelOrigin.x + canvasSize.width - shadowMargin
        let innerMinY = panelOrigin.y + shadowMargin
        let innerMaxY = panelOrigin.y + canvasSize.height - shadowMargin

        let shellMinX = (store.settings.anchorRight ? (innerMaxX - shellSize.width) : innerMinX) + currentOffsetX
        let shellMaxX = shellMinX + shellSize.width
        let shellMaxY = store.settings.anchorTop ? innerMaxY : (innerMinY + shellSize.height)
        let shellMinY = shellMaxY - shellSize.height
        let shellCenter = NSPoint(x: (shellMinX + shellMaxX) / 2.0, y: (shellMinY + shellMaxY) / 2.0)

        let screen = Self.nearestScreen(to: shellCenter)
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        syncDisplayMetrics(for: screen)

        let newDockedEdge: DockedScreenEdge
        let newAnchorRight: Bool
        let newAnchorTop: Bool = shellCenter.y >= vf.midY
        let newAnchorX: CGFloat
        let newAnchorY: CGFloat

        if store.settings.edgeAutoHideEnabled && shellMinX <= vf.minX + edgeSnapThreshold {
            newDockedEdge = .left
            newAnchorRight = false
            newAnchorX = vf.minX
        } else if store.settings.edgeAutoHideEnabled && shellMaxX >= vf.maxX - edgeSnapThreshold {
            newDockedEdge = .right
            newAnchorRight = true
            newAnchorX = vf.maxX
        } else {
            newDockedEdge = .none
            newAnchorRight = shellCenter.x >= vf.midX
            let clampedMinX = max(vf.minX + 6, min(vf.maxX - shellSize.width - 6, shellMinX))
            newAnchorX = newAnchorRight ? (clampedMinX + shellSize.width) : clampedMinX
        }

        let clampedMinY = max(vf.minY + 6, min(vf.maxY - shellSize.height - 6, shellMinY))
        newAnchorY = newAnchorTop ? (clampedMinY + shellSize.height) : clampedMinY

        // Commit anchor flip + panel reposition in ONE non-animated CA transaction (zero 1-frame jump!)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        store.updateSettings(disableAnimation: true) { s in
            s.dockedEdge = newDockedEdge
            s.anchorRight = newAnchorRight
            s.anchorTop = newAnchorTop
            s.anchorX = Double(newAnchorX)
            s.anchorY = Double(newAnchorY)
        }
        applyPanelPositionFromAnchor()
        panel?.contentView?.layoutSubtreeIfNeeded()
        CATransaction.commit()

        if store.visualMode == .expandedCard {
            ensureExpandedCardFitsOnScreen()
        } else {
            scheduleEdgeRetractIfNeeded()
        }
    }

    private func syncDisplayMetrics(for screen: NSScreen?) {
        guard let screen else { return }
        let vf = screen.visibleFrame
        let backingScale = max(1.0, screen.backingScaleFactor)
        let maxCardH = max(240, min(540, floor(vf.height - 28)))
        if abs(store.displayBackingScale - backingScale) > 0.01 {
            store.displayBackingScale = backingScale
        }
        if abs(store.displayLogicalSize.width - vf.width) > 1 || abs(store.displayLogicalSize.height - vf.height) > 1 {
            store.displayLogicalSize = vf.size
        }
        if abs(store.maxExpandedCardHeight - maxCardH) > 0.5 {
            store.maxExpandedCardHeight = maxCardH
        }
        panel?.contentView?.layer?.contentsScale = backingScale
    }

    private func snapToPixel(_ value: CGFloat, scale: CGFloat) -> CGFloat {
        let s = max(1.0, scale)
        return (value * s).rounded() / s
    }

    private func ensureInitialAnchor() {
        guard store.settings.anchorX == nil || store.settings.anchorY == nil else { return }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let vf = screen.visibleFrame
        syncDisplayMetrics(for: screen)
        store.updateSettings(disableAnimation: true) { s in
            s.anchorRight = true
            s.anchorTop = true
            s.dockedEdge = .none
            s.anchorX = Double(vf.maxX - 24)
            s.anchorY = Double(vf.maxY - 150)
        }
    }

    /// Re-clamps persisted desktop anchor into nearest available display whenever screens change or an external monitor disconnects.
    private func validateAnchorOnCurrentScreens() {
        ensureInitialAnchor()
        guard let ax = store.settings.anchorX, let ay = store.settings.anchorY else { return }
        let anchorPoint = NSPoint(x: ax, y: ay)
        guard let screen = Self.nearestScreen(to: anchorPoint) else { return }
        let vf = screen.visibleFrame
        syncDisplayMetrics(for: screen)

        let orbSize = store.orbDiameter
        var nextX = CGFloat(ax)
        var nextY = CGFloat(ay)
        var nextDocked = store.settings.dockedEdge

        if store.settings.edgeAutoHideEnabled && nextDocked == .right {
            nextX = vf.maxX
        } else if store.settings.edgeAutoHideEnabled && nextDocked == .left {
            nextX = vf.minX
        } else {
            let minAnchorX = store.settings.anchorRight ? (vf.minX + orbSize + 6) : (vf.minX + 6)
            let maxAnchorX = store.settings.anchorRight ? (vf.maxX - 6) : (vf.maxX - orbSize - 6)
            nextX = max(minAnchorX, min(maxAnchorX, nextX))
            if !vf.insetBy(dx: -24, dy: -24).contains(anchorPoint) {
                nextDocked = .none
            }
        }

        let minAnchorY = store.settings.anchorTop ? (vf.minY + orbSize + 6) : (vf.minY + 6)
        let maxAnchorY = store.settings.anchorTop ? (vf.maxY - 6) : (vf.maxY - orbSize - 6)
        nextY = max(minAnchorY, min(maxAnchorY, nextY))

        if abs(nextX - CGFloat(ax)) > 0.5 || abs(nextY - CGFloat(ay)) > 0.5 || nextDocked != store.settings.dockedEdge {
            store.updateSettings(disableAnimation: true) { s in
                s.anchorX = Double(nextX)
                s.anchorY = Double(nextY)
                s.dockedEdge = nextDocked
            }
        }
    }

    private func anchorPanelOrigin() -> NSPoint {
        ensureInitialAnchor()
        let ax = CGFloat(store.settings.anchorX ?? 0)
        let ay = CGFloat(store.settings.anchorY ?? 0)
        let scale = store.displayBackingScale
        let originX: CGFloat = store.settings.anchorRight
            ? (ax - (canvasSize.width - shadowMargin))
            : (ax - shadowMargin)
        let originY: CGFloat = store.settings.anchorTop
            ? (ay - (canvasSize.height - shadowMargin))
            : (ay - shadowMargin)
        return NSPoint(x: snapToPixel(originX, scale: scale), y: snapToPixel(originY, scale: scale))
    }

    private func applyPanelPositionFromAnchor() {
        guard let panel else { return }
        let targetFrame = NSRect(origin: anchorPanelOrigin(), size: canvasSize)
        if abs(panel.frame.origin.x - targetFrame.origin.x) > 0.25 ||
            abs(panel.frame.origin.y - targetFrame.origin.y) > 0.25 ||
            abs(panel.frame.size.width - targetFrame.size.width) > 0.25 ||
            abs(panel.frame.size.height - targetFrame.size.height) > 0.25 {
            panel.setFrame(targetFrame, display: true)
        }
    }

    /// Temporarily translates panel.frame by minimum (dx, dy) if Expanded Card would clip outside screen visibleFrame,
    /// without mutating persisted anchorX/anchorY (so collapse restores the exact original anchor!).
    private func ensureExpandedCardFitsOnScreen(overrideCardHeight: CGFloat? = nil) {
        guard let panel else { return }
        let baseOrigin = anchorPanelOrigin()
        let rawH = overrideCardHeight ?? store.expandedCardSize.height
        let cardW = store.expandedCardWidth
        let cardSize = CGSize(width: cardW, height: max(116, min(store.maxExpandedCardHeight, rawH)))
        let offsetX = store.edgePeekOffsetX

        let innerMinX = baseOrigin.x + shadowMargin
        let innerMaxX = baseOrigin.x + canvasSize.width - shadowMargin
        let innerMinY = baseOrigin.y + shadowMargin
        let innerMaxY = baseOrigin.y + canvasSize.height - shadowMargin

        let cardMinX = (store.settings.anchorRight ? (innerMaxX - cardSize.width) : innerMinX) + offsetX
        let cardMaxX = cardMinX + cardSize.width
        let cardMaxY = store.settings.anchorTop ? innerMaxY : (innerMinY + cardSize.height)
        let cardMinY = cardMaxY - cardSize.height
        let cardCenter = NSPoint(x: (cardMinX + cardMaxX) / 2.0, y: (cardMinY + cardMaxY) / 2.0)

        guard let screen = Self.nearestScreen(to: cardCenter) else { return }
        // Only nudge panel.frame when the expanded card genuinely overflows screen visibleFrame (2pt tolerance < 6pt anchor margin -> 0px jump in normal use!)
        let safe = screen.visibleFrame.insetBy(dx: 2, dy: 2)

        var dx: CGFloat = 0
        var dy: CGFloat = 0
        if cardMinX < safe.minX { dx = safe.minX - cardMinX }
        else if cardMaxX > safe.maxX { dx = safe.maxX - cardMaxX }

        if cardMinY < safe.minY { dy = safe.minY - cardMinY }
        else if cardMaxY > safe.maxY { dy = safe.maxY - cardMaxY }

        let scale = max(1.0, screen.backingScaleFactor)
        let targetOrigin = NSPoint(
            x: snapToPixel(baseOrigin.x + dx, scale: scale),
            y: snapToPixel(baseOrigin.y + dy, scale: scale)
        )
        let targetFrame = NSRect(origin: targetOrigin, size: canvasSize)
        if abs(panel.frame.origin.x - targetFrame.origin.x) > 0.25 ||
            abs(panel.frame.origin.y - targetFrame.origin.y) > 0.25 {
            panel.setFrame(targetFrame, display: true)
        }
    }

    private func currentVisualShellSize() -> CGSize {
        switch store.visualMode {
        case .edgeSliver:
            return CGSize(width: 14, height: store.edgeSliverHeight)
        case .compactOrb:
            let d = store.orbDiameter
            return CGSize(width: d, height: d)
        case .expandedCard:
            return CGSize(width: store.expandedCardWidth, height: max(116, min(store.maxExpandedCardHeight, store.expandedCardSize.height)))
        }
    }

    static func nearestScreen(to point: NSPoint, screens: [NSScreen] = NSScreen.screens) -> NSScreen? {
        if let containing = screens.first(where: { $0.frame.contains(point) }) {
            return containing
        }
        return screens.min { a, b in
            squaredDistance(from: point, to: a.frame) < squaredDistance(from: point, to: b.frame)
        } ?? NSScreen.main
    }

    nonisolated static func squaredDistance(from p: NSPoint, to rect: NSRect) -> CGFloat {
        let clampedX = max(rect.minX, min(rect.maxX, p.x))
        let clampedY = max(rect.minY, min(rect.maxY, p.y))
        let dx = p.x - clampedX
        let dy = p.y - clampedY
        return dx * dx + dy * dy
    }
}

enum ScreenPositionPreset {
    case dockRightEdge
    case dockLeftEdge
    case topRightFloating
    case bottomRightFloating
}
