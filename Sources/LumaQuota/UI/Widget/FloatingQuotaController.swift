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
    private var expandedUnmountTimer: Timer?
    private var pointerIdleTimer: Timer?

    // Live mid-flight spring interpolation & pointer tracking (100% interruptible hover/retract/drawer!)
    private var morphStartTime: CFTimeInterval = 0
    private var morphFromMode: WidgetVisualMode = .compactOrb
    private var morphFromSize: CGSize = .zero
    private var morphToSize: CGSize = .zero
    private var morphFromOffsetX: CGFloat = 0
    private var morphToOffsetX: CGFloat = 0
    private var drawerCloseStartTime: CFTimeInterval = 0
    private var drawerAnimatingClosed: Bool = false
    private var isContextMenuTracking: Bool = false
    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?

    // Fixed transparent Metal canvas — accommodates up to 1.25x scaled Expanded Card (~380pt) and Orb+Drawer (~350pt) with generous 34pt shadow margin!
    private let canvasSize = CGSize(width: 500, height: 680)
    private let shadowMargin: CGFloat = 34
    private let edgeSnapThreshold: CGFloat = 16
    private let drawerTuckOverlap: CGFloat = 24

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
        stopPointerMonitor()
        resetAllHoverAndDrawerState()
        store.isExpandedLayerMounted = false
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
        drawerAnimatingClosed = false

        switch store.visualMode {
        case .expandedCard:
            store.isSortingExpanded = false
            store.expandedSlotHint = nil
            // Restore exact persisted anchor BEFORE computing cursor-in-orb check so docked collapse is 100% accurate
            applyPanelPositionFromAnchor()
            let mouseInOrb: Bool = {
                guard let panel else { return store.isHoveringOrb }
                let orbSz = shellSize(for: .compactOrb)
                let offX = edgeOffsetX(for: .compactOrb)
                let innerMinX = panel.frame.origin.x + shadowMargin
                let innerMaxX = panel.frame.origin.x + canvasSize.width - shadowMargin
                let innerMinY = panel.frame.origin.y + shadowMargin
                let innerMaxY = panel.frame.origin.y + canvasSize.height - shadowMargin
                let minX = (store.settings.anchorRight ? (innerMaxX - orbSz.width) : innerMinX) + offX
                let maxY = store.settings.anchorTop ? innerMaxY : (innerMinY + orbSz.height)
                let orbRect = NSRect(x: minX, y: maxY - orbSz.height, width: orbSz.width, height: orbSz.height)
                return orbRect.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation)
            }()
            store.isHoveringOrb = mouseInOrb
            let nextMode: WidgetVisualMode =
                (store.settings.edgeAutoHideEnabled && store.settings.dockedEdge != .none && !mouseInOrb)
                ? .edgeSliver
                : .compactOrb
            transitionVisualMode(to: nextMode)
            // Keep expanded layer mounted briefly while its fast 75ms fade-out finishes, then unmount for 0% idle overhead
            expandedUnmountTimer?.invalidate()
            expandedUnmountTimer = scheduleCommonTimer(interval: 0.22) { [weak self] in
                guard let self, self.store.visualMode != .expandedCard else { return }
                self.store.isExpandedLayerMounted = false
            }
            if nextMode == .compactOrb {
                startPointerMonitorIfNeeded()
                scheduleEdgeRetractIfNeeded()
            } else {
                startPointerMonitorIfNeeded()
                schedulePointerIdleStop(after: 0.42)
            }
        case .compactOrb, .edgeSliver:
            expandedUnmountTimer?.invalidate()
            expandedUnmountTimer = nil
            stopPointerMonitor()
            store.now = Date()
            store.acknowledgeAllAlerts()
            if store.expandedCardSize.height < 120 {
                store.expandedCardSize = CGSize(width: store.expandedCardWidth, height: store.estimatedExpandedCardHeight)
            }
            store.isExpandedLayerMounted = true
            transitionVisualMode(to: .expandedCard)
            store.refreshUnpinnedIfStale()
            ensureExpandedCardFitsOnScreen()
        }
    }

    /// Central mode transition recorder so live-pointer hit-testing knows the exact animated frame at every millisecond!
    private func transitionVisualMode(to nextMode: WidgetVisualMode, recordMorph: Bool = true) {
        let prevMode = store.visualMode
        guard prevMode != nextMode else { return }

        if recordMorph {
            let now = CACurrentMediaTime()
            morphFromMode = prevMode
            morphFromSize = interpolatedVisualShellSize(at: now)
            morphFromOffsetX = interpolatedEdgeOffsetX(at: now)
            morphStartTime = now
        } else {
            morphStartTime = 0
        }

        store.lastVisualMode = prevMode
        store.visualMode = nextMode

        if recordMorph {
            morphToSize = shellSize(for: nextMode)
            morphToOffsetX = edgeOffsetX(for: nextMode)
        } else {
            morphFromSize = shellSize(for: nextMode)
            morphToSize = morphFromSize
            morphFromOffsetX = edgeOffsetX(for: nextMode)
            morphToOffsetX = morphFromOffsetX
        }
    }

    func snapToScreenPreset(_ preset: ScreenPositionPreset) {
        cancelTimers()
        stopPointerMonitor()
        resetAllHoverAndDrawerState()
        store.isExpandedLayerMounted = false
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
            transitionVisualMode(to: store.settings.edgeAutoHideEnabled ? .edgeSliver : .compactOrb, recordMorph: false)

        case .dockLeftEdge:
            store.updateSettings(disableAnimation: true) { s in
                s.dockedEdge = .left
                s.anchorRight = false
                s.anchorTop = true
                s.anchorX = Double(vf.minX)
                s.anchorY = Double(vf.maxY - 140)
            }
            transitionVisualMode(to: store.settings.edgeAutoHideEnabled ? .edgeSliver : .compactOrb, recordMorph: false)

        case .topRightFloating:
            store.updateSettings(disableAnimation: true) { s in
                s.dockedEdge = .none
                s.anchorRight = true
                s.anchorTop = true
                s.anchorX = Double(vf.maxX - 24)
                s.anchorY = Double(vf.maxY - 140)
            }
            transitionVisualMode(to: .compactOrb, recordMorph: false)

        case .bottomRightFloating:
            store.updateSettings(disableAnimation: true) { s in
                s.dockedEdge = .none
                s.anchorRight = true
                s.anchorTop = false
                s.anchorX = Double(vf.maxX - 24)
                s.anchorY = Double(vf.minY + 24)
            }
            transitionVisualMode(to: .compactOrb, recordMorph: false)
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
                if self.store.visualMode == .compactOrb {
                    self.evaluateLivePointer(at: NSEvent.mouseLocation)
                }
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
        drawerAnimatingClosed = false
    }

    private func handleHoverTargetChanged(_ target: OrbHoverTarget) {
        guard !store.isDragging, store.visualMode == .compactOrb else { return }
        store.orbHoverTarget = target

        if target != .none {
            drawerCloseTimer?.invalidate()
            drawerCloseTimer = nil
            retractTimer?.invalidate()
            retractTimer = nil
            drawerAnimatingClosed = false
            store.now = Date()
            let prev = store.activeDrawerTarget != .none ? store.activeDrawerTarget : store.lastVisibleDrawerTarget
            store.updateDrawerSwitchDirection(from: prev, to: target)
            store.lastVisibleDrawerTarget = target
            if store.activeDrawerTarget != target {
                store.activeDrawerTarget = target
            }
            startPointerMonitorIfNeeded()
            scheduleHoverAlertAcknowledge(for: target)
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
            pointerIdleTimer?.invalidate()
            pointerIdleTimer = nil

            if store.visualMode == .edgeSliver {
                peekInTimer?.invalidate()
                // Ultra-crisp 18ms magnetic wake (~2 frames at 120Hz): feels instant while filtering 1px accidental edge flicks!
                peekInTimer = scheduleCommonTimer(interval: 0.018) { [weak self] in
                    guard let self, self.store.isHoveringOrb, self.store.visualMode == .edgeSliver else { return }
                    self.transitionVisualMode(to: .compactOrb)
                    self.startPointerMonitorIfNeeded()
                    if self.store.visibleRingSnapshots.count == 1 && self.store.hasUnacknowledgedAlert {
                        self.scheduleHoverAlertAcknowledge(for: .centerOverview)
                    }
                }
            } else if store.visualMode == .compactOrb {
                startPointerMonitorIfNeeded()
                if store.visibleRingSnapshots.count == 1 && store.hasUnacknowledgedAlert {
                    scheduleHoverAlertAcknowledge(for: .centerOverview)
                }
            }
        } else {
            // If orb glided 6pt off the screen edge while cursor stayed pinned flush at screen edge, keep hovered smoothly (zero oscillation!)
            if store.visualMode == .compactOrb && settingsAllowsEdgeRetract && isPointerInShellHitZone(NSEvent.mouseLocation) {
                store.isHoveringOrb = true
                startPointerMonitorIfNeeded()
                return
            }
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
        if hovering && !store.isDrawerOpen && !drawerAnimatingClosed {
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
            pointerIdleTimer?.invalidate()
            pointerIdleTimer = nil
            if drawerAnimatingClosed && !store.isDrawerOpen && store.visualMode == .compactOrb {
                drawerAnimatingClosed = false
                store.activeDrawerTarget = store.lastVisibleDrawerTarget
            }
            startPointerMonitorIfNeeded()
        } else {
            scheduleDrawerCloseIfNeeded()
            scheduleEdgeRetractIfNeeded()
        }
    }

    private func scheduleDrawerCloseIfNeeded(fast: Bool = false) {
        guard !isContextMenuTracking, !store.isHoveringDrawer && store.orbHoverTarget == .none else { return }
        guard store.activeDrawerTarget != .none else { return }
        drawerCloseTimer?.invalidate()
        let delay: TimeInterval = fast ? 0.055 : 0.075
        drawerCloseTimer = scheduleCommonTimer(interval: delay) { [weak self] in
            guard let self, !self.isContextMenuTracking else { return }
            if !self.store.isHoveringDrawer && self.store.orbHoverTarget == .none && self.store.activeDrawerTarget != .none {
                self.drawerCloseStartTime = CACurrentMediaTime()
                self.drawerAnimatingClosed = true
                self.store.activeDrawerTarget = .none
                self.startPointerMonitorIfNeeded()
                self.schedulePointerIdleStop(after: 0.36)
            }
        }
    }

    private func scheduleEdgeRetractIfNeeded() {
        guard !isContextMenuTracking,
              !isHoveringAnySurface,
              settingsAllowsEdgeRetract,
              store.visualMode == .compactOrb else { return }

        // If cursor already moved away while orb was still mid-expansion, reverse almost immediately (45ms) instead of stalling!
        let elapsedSinceExpand = CACurrentMediaTime() - morphStartTime
        let isMidExpandCancel = (morphFromMode == .edgeSliver && elapsedSinceExpand < 0.22)
        let delay: TimeInterval = isMidExpandCancel ? 0.045 : 0.175

        retractTimer?.invalidate()
        retractTimer = scheduleCommonTimer(interval: delay) { [weak self] in
            guard let self, !self.isContextMenuTracking else { return }
            guard !self.isHoveringAnySurface,
                  !self.store.isDragging,
                  self.settingsAllowsEdgeRetract,
                  self.store.visualMode == .compactOrb else { return }
            if self.store.activeDrawerTarget != .none {
                self.drawerCloseStartTime = CACurrentMediaTime()
                self.drawerAnimatingClosed = true
                self.store.activeDrawerTarget = .none
            }
            self.transitionVisualMode(to: .edgeSliver)
            // Keep pointer monitor alive through the 360ms retract curve so re-entering catches & reverses mid-flight!
            self.startPointerMonitorIfNeeded()
            self.schedulePointerIdleStop(after: 0.40)
        }
    }

    private var settingsAllowsEdgeRetract: Bool {
        store.settings.edgeAutoHideEnabled && store.settings.dockedEdge != .none
    }

    // MARK: - Live Continuous Pointer Tracking (Zero-Lag Exit + 100% Mid-Flight Retract/Drawer Interruption)

    private func startPointerMonitorIfNeeded() {
        guard localMouseMonitor == nil && globalMouseMonitor == nil else { return }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            MainActor.assumeIsolated {
                self?.evaluateLivePointer(at: NSEvent.mouseLocation)
            }
            return event
        }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateLivePointer(at: NSEvent.mouseLocation)
            }
        }
    }

    private func stopPointerMonitor() {
        pointerIdleTimer?.invalidate()
        pointerIdleTimer = nil
        if let m = localMouseMonitor {
            NSEvent.removeMonitor(m)
            localMouseMonitor = nil
        }
        if let m = globalMouseMonitor {
            NSEvent.removeMonitor(m)
            globalMouseMonitor = nil
        }
        drawerAnimatingClosed = false
    }

    private func schedulePointerIdleStop(after delay: TimeInterval) {
        pointerIdleTimer?.invalidate()
        pointerIdleTimer = scheduleCommonTimer(interval: delay) { [weak self] in
            guard let self else { return }
            if self.drawerAnimatingClosed && (CACurrentMediaTime() - self.drawerCloseStartTime) >= 0.30 {
                self.drawerAnimatingClosed = false
            }
            let isRestingSliver = self.store.visualMode == .edgeSliver && (CACurrentMediaTime() - self.morphStartTime) >= 0.35
            let isRestingFloatingOrb = self.store.visualMode == .compactOrb && !self.settingsAllowsEdgeRetract && !self.store.isDrawerOpen && !self.drawerAnimatingClosed
            if isRestingSliver || isRestingFloatingOrb || self.store.visualMode == .expandedCard || !self.isVisible {
                self.stopPointerMonitor()
            }
        }
    }

    private func evaluateLivePointer(at screenPoint: NSPoint) {
        guard !store.isDragging, !isContextMenuTracking, isVisible, let panel else { return }
        if store.visualMode == .expandedCard {
            stopPointerMonitor()
            return
        }

        let now = CACurrentMediaTime()
        if drawerAnimatingClosed && (now - drawerCloseStartTime) > 0.32 {
            drawerAnimatingClosed = false
        }

        let dtMorph = now - morphStartTime
        let isMidMorph = morphStartTime > 0 && dtMorph < 0.36
        let liveShellRect = liveVisualShellRect(panelOrigin: panel.frame.origin, at: now)
        let shellHitRect = expandedShellHitRect(from: liveShellRect, panelOrigin: panel.frame.origin)
        let inShell = shellHitRect.contains(screenPoint)

        let hasDrawer = store.visibleRingSnapshots.count >= 2 && (store.isDrawerOpen || drawerAnimatingClosed)
        let drawerRect = hasDrawer ? liveVisualDrawerRect(shellRect: liveShellRect) : .null
        let inDrawer = hasDrawer && drawerRect.insetBy(dx: -3, dy: -3).contains(screenPoint)

        // Seamless bridge corridor between orb and open drawer so sliding orb -> drawer NEVER drops hover!
        var inBridge = false
        if store.isDrawerOpen && !drawerRect.isNull {
            let unionXMin = min(liveShellRect.minX, drawerRect.minX)
            let unionXMax = max(liveShellRect.maxX, drawerRect.maxX)
            let bridgeMinY = min(liveShellRect.minY, drawerRect.minY)
            let bridgeMaxY = max(liveShellRect.maxY, drawerRect.maxY)
            let bridgeRect = NSRect(x: unionXMin, y: bridgeMinY, width: unionXMax - unionXMin, height: bridgeMaxY - bridgeMinY)
            inBridge = bridgeRect.contains(screenPoint)
        }

        // Case 1: Catching a retracting orb mid-flight! (SwiftUI hit-box already shrunk to 14pt on frame 0 — live pointer catches it smoothly!)
        if store.visualMode == .edgeSliver {
            if isMidMorph && inShell {
                retractTimer?.invalidate(); retractTimer = nil
                peekInTimer?.invalidate(); peekInTimer = nil
                pointerIdleTimer?.invalidate(); pointerIdleTimer = nil
                store.isHoveringOrb = true
                transitionVisualMode(to: .compactOrb)
            } else if !isMidMorph {
                stopPointerMonitor()
            }
            return
        }

        // Case 2: Orb is awake (.compactOrb)
        if inShell {
            retractTimer?.invalidate(); retractTimer = nil
            drawerCloseTimer?.invalidate(); drawerCloseTimer = nil
            pointerIdleTimer?.invalidate(); pointerIdleTimer = nil
            if !store.isHoveringOrb {
                store.isHoveringOrb = true
            }
            // Instant radial ring resolution as orb blooms open (cursor resting on newly bloomed ring opens drawer without a second wiggle!)
            if store.visibleRingSnapshots.count >= 2 && (!isMidMorph || dtMorph >= 0.14) {
                let d = store.orbDiameter
                let localX = screenPoint.x - liveShellRect.minX
                let localY = liveShellRect.maxY - screenPoint.y
                let resolved = ConcentricQuotaRingsView.resolveHoverTarget(
                    at: CGPoint(x: localX, y: localY),
                    diameter: d,
                    scale: store.effectiveUIScale,
                    snapshots: store.visibleRingSnapshots
                )
                if resolved != .none && resolved != store.orbHoverTarget {
                    handleHoverTargetChanged(resolved)
                }
            }
            return
        }

        if inDrawer {
            retractTimer?.invalidate(); retractTimer = nil
            drawerCloseTimer?.invalidate(); drawerCloseTimer = nil
            pointerIdleTimer?.invalidate(); pointerIdleTimer = nil
            if !store.isHoveringDrawer {
                store.isHoveringDrawer = true
            }
            if drawerAnimatingClosed && !store.isDrawerOpen {
                drawerAnimatingClosed = false
                store.activeDrawerTarget = store.lastVisibleDrawerTarget
            }
            return
        }

        if inBridge {
            retractTimer?.invalidate(); retractTimer = nil
            drawerCloseTimer?.invalidate(); drawerCloseTimer = nil
            return
        }

        // Case 3: Cursor is cleanly OUTSIDE shell, drawer & bridge — trigger crisp zero-stall exit!
        if store.isHoveringOrb { store.isHoveringOrb = false }
        if store.isHoveringDrawer { store.isHoveringDrawer = false }
        if store.orbHoverTarget != .none { store.orbHoverTarget = .none }
        alertAckTimer?.invalidate(); alertAckTimer = nil

        if store.activeDrawerTarget != .none && drawerCloseTimer == nil {
            scheduleDrawerCloseIfNeeded(fast: true)
        }
        if settingsAllowsEdgeRetract && retractTimer == nil {
            scheduleEdgeRetractIfNeeded()
        } else if !settingsAllowsEdgeRetract && !store.isDrawerOpen && !drawerAnimatingClosed {
            stopPointerMonitor()
        }
    }

    /// Under-damped physical spring envelope matching SwiftUI's `.spring(duration: 0.28, bounce: 0.14)`.
    private func springProgress(dt: CFTimeInterval, duration: CFTimeInterval = 0.28) -> CGFloat {
        guard dt > 0 else { return 0 }
        if dt >= duration * 1.35 { return 1 }
        let tau = dt / max(0.08, duration)
        let val = 1.0 - exp(-6.2 * tau) * cos(4.0 * tau)
        return CGFloat(max(0.0, min(1.06, val)))
    }

    private func shellSize(for mode: WidgetVisualMode) -> CGSize {
        switch mode {
        case .edgeSliver:
            return CGSize(width: 14, height: store.edgeSliverHeight)
        case .compactOrb:
            let d = store.orbDiameter
            return CGSize(width: d, height: d)
        case .expandedCard:
            return CGSize(width: store.expandedCardWidth, height: max(116, min(store.maxExpandedCardHeight, store.expandedCardSize.height)))
        }
    }

    private func edgeOffsetX(for mode: WidgetVisualMode) -> CGFloat {
        guard store.settings.edgeAutoHideEnabled else { return 0 }
        switch store.settings.dockedEdge {
        case .right: return mode == .edgeSliver ? 0 : -6
        case .left: return mode == .edgeSliver ? 0 : 6
        case .none: return 0
        }
    }

    private func interpolatedVisualShellSize(at now: CFTimeInterval) -> CGSize {
        let target = shellSize(for: store.visualMode)
        guard morphStartTime > 0 else { return target }
        let dt = now - morphStartTime
        if dt >= 0.36 { return target }
        let p = springProgress(dt: dt)
        let w = max(14, morphFromSize.width + (morphToSize.width - morphFromSize.width) * p)
        let h = max(24, morphFromSize.height + (morphToSize.height - morphFromSize.height) * p)
        return CGSize(width: w, height: h)
    }

    private func interpolatedEdgeOffsetX(at now: CFTimeInterval) -> CGFloat {
        let target = edgeOffsetX(for: store.visualMode)
        guard morphStartTime > 0 else { return target }
        let dt = now - morphStartTime
        if dt >= 0.36 { return target }
        let p = springProgress(dt: dt)
        return morphFromOffsetX + (morphToOffsetX - morphFromOffsetX) * p
    }

    private func liveVisualShellRect(panelOrigin: NSPoint, at now: CFTimeInterval) -> NSRect {
        let sz = interpolatedVisualShellSize(at: now)
        let offX = interpolatedEdgeOffsetX(at: now)
        let innerMinX = panelOrigin.x + shadowMargin
        let innerMaxX = panelOrigin.x + canvasSize.width - shadowMargin
        let innerMinY = panelOrigin.y + shadowMargin
        let innerMaxY = panelOrigin.y + canvasSize.height - shadowMargin

        let minX = (store.settings.anchorRight ? (innerMaxX - sz.width) : innerMinX) + offX
        let maxY = store.settings.anchorTop ? innerMaxY : (innerMinY + sz.height)
        return NSRect(x: minX, y: maxY - sz.height, width: sz.width, height: sz.height)
    }

    private func expandedShellHitRect(from liveShellRect: NSRect, panelOrigin: NSPoint) -> NSRect {
        var r = liveShellRect.insetBy(dx: -4, dy: -4)
        if settingsAllowsEdgeRetract {
            let innerMinX = panelOrigin.x + shadowMargin
            let innerMaxX = panelOrigin.x + canvasSize.width - shadowMargin
            if store.settings.dockedEdge == .right {
                let edgeMaxX = innerMaxX + 4
                if edgeMaxX > r.maxX {
                    r.size.width += (edgeMaxX - r.maxX)
                }
            } else if store.settings.dockedEdge == .left {
                let edgeMinX = innerMinX - 4
                if edgeMinX < r.minX {
                    let delta = r.minX - edgeMinX
                    r.origin.x = edgeMinX
                    r.size.width += delta
                }
            }
        }
        return r
    }

    private func isPointerInShellHitZone(_ screenPoint: NSPoint) -> Bool {
        guard let panel else { return false }
        let liveShellRect = liveVisualShellRect(panelOrigin: panel.frame.origin, at: CACurrentMediaTime())
        return expandedShellHitRect(from: liveShellRect, panelOrigin: panel.frame.origin).contains(screenPoint)
    }

    private func liveVisualDrawerRect(shellRect: NSRect) -> NSRect {
        let target = store.activeDrawerTarget != .none ? store.activeDrawerTarget : store.lastVisibleDrawerTarget
        let visibleW = store.drawerVisibleWidth(for: target)
        let totalW = visibleW + drawerTuckOverlap
        let h = store.drawerHeight(for: target)
        let slidesLeft = store.settings.anchorRight
        let minY = shellRect.midY - h / 2.0
        let minX: CGFloat = slidesLeft
            ? (shellRect.minX - visibleW)
            : (shellRect.maxX - drawerTuckOverlap)
        return NSRect(x: minX, y: minY, width: totalW, height: h)
    }

    private func scheduleHoverAlertAcknowledge(for target: OrbHoverTarget) {
        guard store.hasUnacknowledgedAlert else { return }
        alertAckTimer?.invalidate()
        alertAckTimer = scheduleCommonTimer(interval: 0.24) { [weak self] in
            guard let self, self.isHoveringAnySurface else { return }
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
        expandedUnmountTimer?.invalidate(); expandedUnmountTimer = nil
        pointerIdleTimer?.invalidate(); pointerIdleTimer = nil
    }

    // MARK: - Zero-Drift Anchor, Multi-Screen Clamping & Edge Snap Math

    private func handleDragBegan() {
        cancelTimers()
        stopPointerMonitor()
        store.isDragging = true
        store.isHoveringDrawer = false
        store.orbHoverTarget = .none
        store.activeDrawerTarget = .none
        if store.visualMode == .edgeSliver {
            transitionVisualMode(to: .compactOrb)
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
            if settingsAllowsEdgeRetract {
                startPointerMonitorIfNeeded()
            }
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
