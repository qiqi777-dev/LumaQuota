import AppKit
import Combine
import Foundation
import ServiceManagement
import SwiftUI

enum OrbHoverTarget: Equatable {
    case none
    case ring(String)
    case centerOverview
}

enum RingPinToggleResult: Equatable {
    case pinned
    case unpinned
    case limitReached(Int)
    case hiddenUnconfigured
}

@MainActor
final class QuotaStore: ObservableObject {
    static let shared = QuotaStore()
    static let defaultBaseIDs: Set<String> = ["antigravity", "claude", "codex", "opencode-go"]

    @Published var settings: LumaQuotaSettings
    @Published var snapshotsByID: [String: ProviderQuotaSnapshot] = [:]
    @Published var isRefreshingAny: Bool = false
    @Published var now: Date = Date()

    // Live UI Presentation State (120Hz Pure-GPU State Machine!)
    @Published var visualMode: WidgetVisualMode = .compactOrb
    @Published var lastVisualMode: WidgetVisualMode = .compactOrb
    @Published var isExpandedLayerMounted: Bool = false
    @Published var orbHoverTarget: OrbHoverTarget = .none
    @Published var activeDrawerTarget: OrbHoverTarget = .none
    @Published var lastVisibleDrawerTarget: OrbHoverTarget = .centerOverview
    @Published var drawerSwitchDirection: Int = 1
    @Published var isHoveringOrb: Bool = false
    @Published var isHoveringDrawer: Bool = false
    @Published var isMenuBarPopoverOpen: Bool = false
    @Published var isDragging: Bool = false
    @Published var isSortingExpanded: Bool = false
    @Published var expandedSlotHint: String? = nil
    @Published var expandedCardSize: CGSize = CGSize(width: 312, height: 220)
    @Published var maxExpandedCardHeight: CGFloat = 468
    /// Active screen metrics for crisp typography across 1x (1080p/1440p), Retina 2x, 4K/5K, and small screens.
    @Published var displayBackingScale: CGFloat = 2.0
    @Published var displayLogicalSize: CGSize = CGSize(width: 1440, height: 900)

    // Quota Low-Remaining Alert State (driven by pure-GPU 120Hz CoreAnimation repeatForever — 0.0% CPU & zero Timer wakeups!)
    @Published var unacknowledgedAlertKeys: Set<QuotaAlertKey> = []
    @Published var previewAlertProviderIDs: Set<String> = []

    var onMenuBarUpdate: (() -> Void)?

    private let settingsKey = "dev.lumaquota.app.settings.v1"
    private var lastFetchAtByID: [String: Date] = [:]
    private var backoffUntilByID: [String: Date] = [:]
    private var cachedRecordsByID: [String: CachedQuotaRecord] = [:]
    private var acknowledgedAlertKeys: Set<QuotaAlertKey> = []
    private var inFlightTasksByID: [String: Task<Void, Never>] = [:]
    private var generationByID: [String: Int] = [:]
    private var hintDismissTimer: Timer?
    private var mainTimer: Timer?

    private init() {
        var loaded: LumaQuotaSettings
        if let data = UserDefaults.standard.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(LumaQuotaSettings.self, from: data) {
            loaded = decoded
        } else {
            loaded = LumaQuotaSettings()
        }

        // Clamp legacy maxConcentricRings cleanly to 1...4
        loaded.maxConcentricRings = max(1, min(4, loaded.maxConcentricRings))

        // Migrate any legacy plaintext UserDefaults tokens into atomic 0600 CredentialVault & hydrate tokens
        var vaultTokens = CredentialVault.loadAll()
        var migratedLegacyPlaintext = false
        for idx in loaded.providers.indices {
            let id = loaded.providers[idx].id
            let legacy = loaded.providers[idx].manualToken.trimmingCharacters(in: .whitespacesAndNewlines)
            if !legacy.isEmpty {
                vaultTokens[id] = legacy
                migratedLegacyPlaintext = true
            }
            loaded.providers[idx].manualToken = vaultTokens[id] ?? ""
        }
        if migratedLegacyPlaintext {
            CredentialVault.saveAll(vaultTokens)
        }

        // Sync launchAtLogin with real SMAppService status when running as a bundled .app
        if #available(macOS 13.0, *), Bundle.main.bundleURL.pathExtension == "app" {
            loaded.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }

        self.settings = loaded
        self.cachedRecordsByID = SnapshotCacheVault.loadAll()

        // Pre-hydrate cached snapshots for multi-account Antigravity accounts so switched-away accounts show immediately on relaunch
        let agyCount = loaded.providers.filter { $0.kind == .antigravity }.count
        if agyCount >= 2 {
            for cfg in loaded.providers where cfg.kind == .antigravity && cfg.isEnabled {
                if let cached = cachedRecordsByID[cfg.id] {
                    self.snapshotsByID[cfg.id] = cached.toSnapshot(config: cfg, staleNote: "正在验证当前登录账号…")
                }
            }
        }

        if migratedLegacyPlaintext {
            persistSettings() // Immediately scrub legacy plaintext tokens out of UserDefaults plist!
        }

        if settings.edgeAutoHideEnabled && settings.dockedEdge != .none {
            self.visualMode = .edgeSliver
            self.lastVisualMode = .edgeSliver
        } else {
            self.visualMode = .compactOrb
            self.lastVisualMode = .compactOrb
        }
        self.expandedCardSize = CGSize(width: expandedCardWidth, height: estimatedExpandedCardHeight)

        startScheduler()
        Task { await refreshAll(force: true) }
    }

    // MARK: - Computed Ring & Card Data

    var ringCap: Int {
        max(1, min(4, settings.maxConcentricRings))
    }

    var anchorAlignment: Alignment {
        switch (settings.anchorRight, settings.anchorTop) {
        case (true, true): return .topTrailing
        case (false, true): return .topLeading
        case (true, false): return .bottomTrailing
        case (false, false): return .bottomLeading
        }
    }

    var anchorUnitPoint: UnitPoint {
        switch (settings.anchorRight, settings.anchorTop) {
        case (true, true): return .topTrailing
        case (false, true): return .topLeading
        case (true, false): return .bottomTrailing
        case (false, false): return .bottomLeading
        }
    }

    /// Snapshots for all enabled providers in user-configured order (for Expanded Card & Menu Bar).
    var activeCardSnapshots: [ProviderQuotaSnapshot] {
        settings.providers
            .filter(\.isEnabled)
            .map { cfg in
                snapshotsByID[cfg.id] ?? ProviderUtilities.makeSnapshot(config: cfg, status: .loading)
            }
    }

    /// Ordered outer -> inner snapshots displayed on the concentric rings (capped at 1...4).
    /// NOTE: `hideUnconfiguredRings` hides never-configured default slots, NEVER transient `.error` or previously active accounts!
    var visibleRingSnapshots: [ProviderQuotaSnapshot] {
        let cap = ringCap
        let enabledInOrder = settings.providers.filter { $0.isEnabled && $0.showInRings }
        let mapped: [(ProviderConfig, ProviderQuotaSnapshot)] = enabledInOrder.map { cfg in
            let snap = snapshotsByID[cfg.id] ?? ProviderUtilities.makeSnapshot(config: cfg, status: .loading)
            return (cfg, snap)
        }

        if settings.hideUnconfiguredRings {
            let active = mapped.filter { cfg, snap in
                switch snap.status {
                case .ready, .loading, .error:
                    return true
                case .idle, .notConfigured:
                    // Keep previously-synced accounts on their pinned slot so an expired token doesn't silently pull another account into its ring!
                    return cachedRecordsByID[cfg.id] != nil
                }
            }
            if !active.isEmpty {
                return Array(active.prefix(cap).map(\.1))
            }
        }
        return Array(mapped.prefix(cap).map(\.1))
    }

    /// Enabled accounts currently pinned & displayed on the orb rings (outer -> inner).
    var pinnedCardSnapshots: [ProviderQuotaSnapshot] {
        visibleRingSnapshots
    }

    /// Enabled accounts NOT currently displayed on the orb rings (shown in Expanded Card without triggering alerts).
    var unpinnedCardSnapshots: [ProviderQuotaSnapshot] {
        let ringIDs = Set(visibleRingSnapshots.map(\.id))
        return activeCardSnapshots.filter { !ringIDs.contains($0.id) }
    }

    /// Real 0-based ring order index for a provider (nil if currently not on the concentric orb).
    func activeRingIndex(for providerID: String) -> Int? {
        visibleRingSnapshots.firstIndex { $0.id == providerID }
    }

    func isAlertMonitored(providerID: String) -> Bool {
        visibleRingSnapshots.contains { $0.id == providerID }
    }

    /// Resolves subtle same-brand-family color/texture variations when 2+ accounts of the same platform share the same base color.
    /// Single account per platform always resolves to `variantIndex == 0` (100% pure classic appearance).
    func resolvedPalette(for snapshot: ProviderQuotaSnapshot) -> RingColorPalette {
        let rings = visibleRingSnapshots
        if let ringIdx = rings.firstIndex(where: { $0.id == snapshot.id }) {
            let sameGroup = rings.filter { $0.kind == snapshot.kind && $0.themeColor == snapshot.themeColor }
            if sameGroup.count >= 2,
               let groupIdx = sameGroup.firstIndex(where: { $0.id == rings[ringIdx].id }) {
                return snapshot.themeColor.variantPalette(variantIndex: groupIdx)
            }
            return snapshot.themeColor.variantPalette(variantIndex: 0)
        }

        let cards = activeCardSnapshots
        let sameGroup = cards.filter { $0.kind == snapshot.kind && $0.themeColor == snapshot.themeColor }
        if sameGroup.count >= 2,
           let groupIdx = sameGroup.firstIndex(where: { $0.id == snapshot.id }) {
            return snapshot.themeColor.variantPalette(variantIndex: groupIdx)
        }
        return snapshot.themeColor.variantPalette(variantIndex: 0)
    }

    /// 1-based ordinal among sibling accounts of the same platform within `list`, or `nil` if unique.
    func sameKindOrdinal(for snapshot: ProviderQuotaSnapshot, in list: [ProviderQuotaSnapshot]) -> Int? {
        let siblings = list.filter { $0.kind == snapshot.kind }
        guard siblings.count >= 2,
              let idx = siblings.firstIndex(where: { $0.id == snapshot.id }) else { return nil }
        return idx + 1
    }

    /// Compact label for Overview Drawer & single-ring center readout that disambiguates sibling accounts cleanly.
    func compactRingCode(for snapshot: ProviderQuotaSnapshot, in list: [ProviderQuotaSnapshot]) -> String {
        guard let ord = sameKindOrdinal(for: snapshot, in: list) else {
            return snapshot.shortCode
        }
        if let alias = snapshot.accountAlias?.trimmingCharacters(in: .whitespacesAndNewlines), !alias.isEmpty {
            let firstChar = alias.first!
            if firstChar.isASCII {
                let tag = String(alias.prefix(2)).uppercased()
                return "\(snapshot.shortCode)·\(tag)"
            }
            return "\(snapshot.shortCode)\(firstChar)"
        }
        return "\(snapshot.shortCode)·\(ord)"
    }

    /// True on non-Retina 1x monitors (1080p/1440p) where small CJK fonts benefit from crisp +0.8pt boost and pixel snapping.
    var isLowDPIDisplay: Bool {
        displayBackingScale <= 1.15
    }

    /// Adaptive UI scale factor across resolutions (clamped cleanly so orb + drawer + card always fit inside transparent canvas).
    var effectiveUIScale: CGFloat {
        if let fixed = settings.uiScaleMode.fixedScale {
            return fixed
        }
        return Self.recommendedAutoScale(logicalSize: displayLogicalSize, backingScale: displayBackingScale)
    }

    nonisolated static func recommendedAutoScale(logicalSize: CGSize, backingScale: CGFloat) -> CGFloat {
        // Large high-resolution logical desktops (e.g. 4K native / 5K scaled / ultrawide): gently boost legibility
        if logicalSize.width >= 3200 && logicalSize.height >= 1700 {
            return 1.18
        }
        if logicalSize.width >= 2400 && logicalSize.height >= 1300 {
            return 1.10
        }
        // Non-Retina 1x external monitor (e.g. 1920x1080 / 2560x1440 at 1x): gentle +6% for crisp CJK pixel hinting
        if backingScale <= 1.15 && logicalSize.height >= 860 {
            return 1.06
        }
        return 1.0
    }

    /// Scales typography with crisp minimum legible floor across 1x & Retina displays.
    func scaledFontSize(_ base: CGFloat, minLowDPI: CGFloat = 10.0) -> CGFloat {
        let scaled = base * effectiveUIScale
        let floorVal = isLowDPIDisplay ? max(minLowDPI, base + 0.6) : base
        return (max(scaled, floorVal) * 2.0).rounded() / 2.0
    }

    var expandedCardWidth: CGFloat {
        (312.0 * min(1.22, effectiveUIScale)).rounded()
    }

    /// Pre-estimated Expanded Card height so the very first click expands with zero post-layout jump.
    var estimatedExpandedCardHeight: CGFloat {
        let s = effectiveUIScale
        let cards = activeCardSnapshots
        let hasSplit = !unpinnedCardSnapshots.isEmpty
        let raw = (96.0 + (hasSplit ? 44.0 : 0.0) + CGFloat(max(1, cards.count)) * 88.0) * s
        return max(132.0, min(maxExpandedCardHeight, raw.rounded()))
    }

    /// Shared Drawer geometry (used identically by SwiftUI view and AppKit live-pointer hit-testing).
    func drawerVisibleWidth(for target: OrbHoverTarget) -> CGFloat {
        let s = min(1.22, effectiveUIScale)
        switch target {
        case .centerOverview:
            let rings = visibleRingSnapshots
            let hasLongCode = rings.contains { compactRingCode(for: $0, in: rings).count > 3 }
            return ((hasLongCode ? 182 : 172) * s).rounded()
        case .ring, .none:
            return (168 * s).rounded()
        }
    }

    func drawerHeight(for target: OrbHoverTarget) -> CGFloat {
        let s = effectiveUIScale
        let maxAllowed = max(72 * s, orbDiameter - 6)
        switch target {
        case .centerOverview:
            let rows = max(2, visibleRingSnapshots.count)
            return min(maxAllowed, (36 + CGFloat(rows) * 18.5) * s).rounded()
        case .ring, .none:
            return min(maxAllowed, 84 * s).rounded()
        }
    }

    /// Computes vertical kinetic slide direction (+1 inward/down, -1 outward/up) when sweeping between rings/overview.
    func updateDrawerSwitchDirection(from previous: OrbHoverTarget, to next: OrbHoverTarget) {
        guard previous != next, next != .none else { return }
        let rings = visibleRingSnapshots
        func rank(_ t: OrbHoverTarget) -> Int {
            switch t {
            case .ring(let id):
                return rings.firstIndex(where: { $0.id == id }) ?? 0
            case .centerOverview:
                return rings.count
            case .none:
                return -1
            }
        }
        let rPrev = rank(previous)
        let rNext = rank(next)
        if rPrev >= 0 && rPrev != rNext {
            drawerSwitchDirection = rNext > rPrev ? 1 : -1
        }
    }

    /// Sleek Apple-Watch-proportioned growing diameter: 1 = 88pt, 2 = 94pt, 3 = 104pt, 4 = 114pt (scaled cleanly by resolution).
    var orbDiameter: CGFloat {
        let count = max(1, min(4, visibleRingSnapshots.count))
        let base: CGFloat
        switch count {
        case 1: base = 88
        case 2: base = 94
        case 3: base = 104
        default: base = 114
        }
        return (base * effectiveUIScale).rounded()
    }

    /// Balanced vertical sliver height evenly divided by active ring count.
    var edgeSliverHeight: CGFloat {
        let count = max(1, min(4, visibleRingSnapshots.count))
        let base: CGFloat
        switch count {
        case 1: base = 56
        case 2: base = 64
        case 3: base = 70
        default: base = 76
        }
        return (base * effectiveUIScale).rounded()
    }

    var hoveredRingProviderID: String? {
        if case .ring(let id) = activeDrawerTarget { return id }
        if case .ring(let id) = orbHoverTarget { return id }
        return nil
    }

    var isDrawerOpen: Bool {
        visualMode == .compactOrb && visibleRingSnapshots.count >= 2 && activeDrawerTarget != .none && !isDragging
    }

    var isAnyCountdownVisible: Bool {
        visualMode == .expandedCard || isDrawerOpen || isMenuBarPopoverOpen
    }

    var unacknowledgedAlertIDs: Set<String> {
        var ids = Set(unacknowledgedAlertKeys.map(\.providerID))
        ids.formUnion(previewAlertProviderIDs)
        return ids
    }

    var hasUnacknowledgedAlert: Bool {
        !unacknowledgedAlertKeys.isEmpty || !previewAlertProviderIDs.isEmpty
    }

    func alertState(for snap: ProviderQuotaSnapshot) -> (fiveHourLow: Bool, weeklyLow: Bool) {
        guard settings.quotaAlertEnabled, snap.status.isReady else { return (false, false) }
        let fhLow: Bool = {
            guard settings.fiveHourAlertThreshold > 0, let fh = snap.fiveHour else { return false }
            return fh.remainingPercent <= Double(settings.fiveHourAlertThreshold)
        }()
        let wkLow: Bool = {
            guard settings.weeklyAlertThreshold > 0, let wk = snap.weekly else { return false }
            return wk.remainingPercent <= Double(settings.weeklyAlertThreshold)
        }()
        return (fhLow, wkLow)
    }

    func isBelowUserThreshold(_ snap: ProviderQuotaSnapshot) -> Bool {
        let s = alertState(for: snap)
        return s.fiveHourLow || s.weeklyLow
    }

    func isActivelyFlashing(providerID: String) -> Bool {
        previewAlertProviderIDs.contains(providerID) ||
            unacknowledgedAlertKeys.contains { $0.providerID == providerID }
    }

    func evaluateQuotaAlerts(resetAcknowledgements: Bool = false) {
        if resetAcknowledgements {
            acknowledgedAlertKeys.removeAll()
        }
        guard settings.quotaAlertEnabled else {
            unacknowledgedAlertKeys.removeAll()
            acknowledgedAlertKeys.removeAll()
            previewAlertProviderIDs.removeAll()
            onMenuBarUpdate?()
            return
        }

        // Strictly monitor ONLY the currently displayed concentric ring accounts (max 4)!
        let monitoredSnapshots = visibleRingSnapshots
        let monitoredIDs = Set(monitoredSnapshots.map(\.id))
        previewAlertProviderIDs = previewAlertProviderIDs.intersection(monitoredIDs)

        var currentlyLowKeys = Set<QuotaAlertKey>()
        for snap in monitoredSnapshots {
            let state = alertState(for: snap)
            if state.fiveHourLow {
                currentlyLowKeys.insert(QuotaAlertKey(providerID: snap.id, window: .fiveHour))
            }
            if state.weeklyLow {
                currentlyLowKeys.insert(QuotaAlertKey(providerID: snap.id, window: .weekly))
            }
        }

        // Auto re-arm any window whose quota recovered above threshold or whose account was unpinned/disabled
        acknowledgedAlertKeys = acknowledgedAlertKeys.intersection(currentlyLowKeys)

        let nextUnack = currentlyLowKeys.subtracting(acknowledgedAlertKeys)
        if unacknowledgedAlertKeys != nextUnack {
            unacknowledgedAlertKeys = nextUnack
        }
        onMenuBarUpdate?()
    }

    func acknowledgeAlert(for providerID: String) {
        let matchingKeys = unacknowledgedAlertKeys.filter { $0.providerID == providerID }
        let hadPreview = previewAlertProviderIDs.remove(providerID) != nil
        guard !matchingKeys.isEmpty || hadPreview else { return }

        for key in matchingKeys {
            unacknowledgedAlertKeys.remove(key)
            acknowledgedAlertKeys.insert(key)
        }
        onMenuBarUpdate?()
    }

    func acknowledgeAllAlerts() {
        guard hasUnacknowledgedAlert else { return }
        // Only real low-quota keys enter acknowledgedAlertKeys (preview alerts never pollute it!)
        acknowledgedAlertKeys.formUnion(unacknowledgedAlertKeys)
        unacknowledgedAlertKeys.removeAll()
        previewAlertProviderIDs.removeAll()
        onMenuBarUpdate?()
    }

    func triggerTestAlert() {
        guard let targetID = headlineSnapshot?.id ?? visibleRingSnapshots.first?.id else { return }
        previewAlertProviderIDs.insert(targetID)
        onMenuBarUpdate?()
    }

    /// Shared horizontal peek offset when docked on left/right screen edge (zero drift between view & controller).
    var edgePeekOffsetX: CGFloat {
        guard settings.edgeAutoHideEnabled else { return 0 }
        switch settings.dockedEdge {
        case .right: return visualMode == .edgeSliver ? 0 : -6
        case .left: return visualMode == .edgeSliver ? 0 : 6
        case .none: return 0
        }
    }

    var hoveredSnapshot: ProviderQuotaSnapshot? {
        guard let id = hoveredRingProviderID else { return nil }
        return visibleRingSnapshots.first { $0.id == id }
    }

    var headlineSnapshot: ProviderQuotaSnapshot? {
        let ready = visibleRingSnapshots.filter { $0.status.isReady }
        if ready.isEmpty { return visibleRingSnapshots.first }
        return ready.min { ($0.minimumRemainingPercent ?? 100) < ($1.minimumRemainingPercent ?? 100) }
    }

    var menuBarSummaryText: String {
        guard settings.showMenuBarSummary else { return "" }
        let alertPrefix = hasUnacknowledgedAlert ? "⚠ " : ""
        let rings = visibleRingSnapshots
        let ready = rings.filter { $0.status.isReady }
        guard !ready.isEmpty else { return alertPrefix + "LQ" }
        if ready.count == 1, let only = ready.first {
            let code = compactRingCode(for: only, in: rings)
            if let fh = only.fiveHour, let wk = only.weekly {
                return "\(alertPrefix)\(code) \(fh.percentText)·周\(wk.percentText)"
            }
            return "\(alertPrefix)\(code) \(Int(min(100, max(0, only.headlinePercent)).rounded()))%"
        }
        if let lowest = headlineSnapshot {
            let code = compactRingCode(for: lowest, in: rings)
            let val = min(100, max(0, lowest.minimumRemainingPercent ?? lowest.headlinePercent))
            return "\(alertPrefix)\(code) \(Int(val.rounded()))%"
        }
        return alertPrefix + "LQ"
    }

    // MARK: - Settings Mutations & Multi-Account Ring Slot Management

    func showTransientSlotHint(_ message: String) {
        expandedSlotHint = message
        hintDismissTimer?.invalidate()
        let t = Timer(timeInterval: 2.6, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.expandedSlotHint = nil
            }
        }
        RunLoop.main.add(t, forMode: .common)
        hintDismissTimer = t
    }

    func updateSettings(disableAnimation: Bool = false, _ mutate: (inout LumaQuotaSettings) -> Void) {
        let old = settings
        var next = settings
        mutate(&next)
        next.maxConcentricRings = max(1, min(4, next.maxConcentricRings))

        // Reconcile ring pin state invariants (CRITICAL #1):
        // 1. Disabled providers must release `showInRings` so re-enabling later never silently hijacks a pinned ring!
        for idx in next.providers.indices where !next.providers[idx].isEnabled {
            next.providers[idx].showInRings = false
        }
        // 2. When `maxConcentricRings` decreases (or overflow pinned accounts exist), unpin overflow items cleanly
        //    so Expanded Card buttons & unpin-first auto-contraction stay 100% consistent!
        let nextCap = next.maxConcentricRings
        let capDecreased = nextCap < old.maxConcentricRings
        let visibleAfterMutation: [String] = {
            let pinned = next.providers.filter { $0.isEnabled && $0.showInRings }
            if next.hideUnconfiguredRings {
                let active = pinned.filter { cfg in
                    let st = snapshotsByID[cfg.id]?.status ?? .loading
                    switch st {
                    case .ready, .loading, .error: return true
                    case .idle, .notConfigured: return cachedRecordsByID[cfg.id] != nil
                    }
                }
                if !active.isEmpty {
                    return Array(active.prefix(nextCap).map(\.id))
                }
            }
            return Array(pinned.prefix(nextCap).map(\.id))
        }()
        if capDecreased || visibleAfterMutation.count >= nextCap {
            let keptIDs = Set(visibleAfterMutation)
            for idx in next.providers.indices {
                let p = next.providers[idx]
                if p.isEnabled && p.showInRings && !keptIDs.contains(p.id) {
                    // Only clear genuine overflow (keep hidden never-configured defaults untouched unless cap shrank)
                    let st = snapshotsByID[p.id]?.status ?? .loading
                    let isHiddenUnconfigured: Bool = {
                        guard next.hideUnconfiguredRings else { return false }
                        switch st {
                        case .idle, .notConfigured: return cachedRecordsByID[p.id] == nil
                        default: return false
                        }
                    }()
                    if capDecreased || !isHiddenUnconfigured {
                        next.providers[idx].showInRings = false
                    }
                }
            }
        }

        if disableAnimation {
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                settings = next
            }
        } else {
            settings = next
        }

        if old.providers.map(\.manualToken) != next.providers.map(\.manualToken) ||
            old.providers.map(\.id) != next.providers.map(\.id) {
            persistVaultTokens()
        }
        persistSettings()

        if old.launchAtLogin != next.launchAtLogin {
            let applied = updateLaunchAtLogin(next.launchAtLogin)
            if applied != next.launchAtLogin {
                settings.launchAtLogin = applied
                persistSettings()
            }
        }
        if old.edgeAutoHideEnabled != next.edgeAutoHideEnabled {
            if !next.edgeAutoHideEnabled && visualMode == .edgeSliver {
                visualMode = .compactOrb
            } else if next.edgeAutoHideEnabled && next.dockedEdge != .none && visualMode == .compactOrb && !isHoveringOrb && !isHoveringDrawer {
                visualMode = .edgeSliver
            }
        }

        // Cancel in-flight refreshes for newly disabled providers
        let disabledIDs = Set(next.providers.filter { !$0.isEnabled }.map(\.id))
        for id in disabledIDs {
            cancelInFlightRefresh(for: id)
        }

        // Only auto-refresh newly enabled providers (NEVER refresh on manualToken or customCommand keystrokes!)
        let newlyEnabledIDs = next.providers
            .filter { cfg in
                cfg.isEnabled && (old.providers.first(where: { $0.id == cfg.id })?.isEnabled == false)
            }
            .map(\.id)
        for id in newlyEnabledIDs {
            Task { await refreshProvider(id: id, force: true) }
        }

        if old.providers.map(\.themeColor) != next.providers.map(\.themeColor) ||
            old.providers.map(\.glyph) != next.providers.map(\.glyph) ||
            old.providers.map(\.name) != next.providers.map(\.name) ||
            old.providers.map(\.shortCode) != next.providers.map(\.shortCode) ||
            old.providers.map(\.accountAlias) != next.providers.map(\.accountAlias) {
            syncConfigAppearanceIntoSnapshots()
        }

        // Re-evaluate alerts synchronously whenever provider list, visibility, order, cap, or thresholds change!
        let thresholdsChanged =
            old.quotaAlertEnabled != next.quotaAlertEnabled ||
            old.weeklyAlertThreshold != next.weeklyAlertThreshold ||
            old.fiveHourAlertThreshold != next.fiveHourAlertThreshold
        let providerLayoutChanged =
            old.providers.map(\.id) != next.providers.map(\.id) ||
            old.providers.map(\.isEnabled) != next.providers.map(\.isEnabled) ||
            old.providers.map(\.showInRings) != next.providers.map(\.showInRings) ||
            old.maxConcentricRings != next.maxConcentricRings ||
            old.hideUnconfiguredRings != next.hideUnconfiguredRings

        if thresholdsChanged || providerLayoutChanged {
            evaluateQuotaAlerts(resetAcknowledgements: thresholdsChanged)
        } else {
            onMenuBarUpdate?()
        }
    }

    /// Commits buffered credential / directory / command edits for a single provider and immediately tests ONLY that provider.
    func saveCredentialsAndTest(
        providerID: String,
        manualToken: String? = nil,
        customCommand: String? = nil,
        configDir: String? = nil,
        accountID: String? = nil
    ) {
        updateSettings { s in
            guard let idx = s.providers.firstIndex(where: { $0.id == providerID }) else { return }
            if let manualToken {
                s.providers[idx].manualToken = manualToken.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let customCommand {
                s.providers[idx].customCommand = customCommand.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let configDir {
                s.providers[idx].configDir = ProviderConfig.normalizeDirectoryPath(configDir)
            }
            if let accountID {
                s.providers[idx].accountID = accountID.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        Task { await refreshProvider(id: providerID, force: true) }
    }

    /// Strict "unpin one first, then pin new one" slot control. Remaining rings automatically contract in order when unpinned.
    @discardableResult
    func toggleRingPin(id: String) -> RingPinToggleResult {
        guard let target = settings.providers.first(where: { $0.id == id }) else {
            return .unpinned
        }

        let visibleIDs = Set(visibleRingSnapshots.map(\.id))
        let isCurrentlyShownOnRing = target.isEnabled && target.showInRings && visibleIDs.contains(id)

        if isCurrentlyShownOnRing {
            updateSettings { s in
                if let idx = s.providers.firstIndex(where: { $0.id == id }) {
                    s.providers[idx].showInRings = false
                }
            }
            expandedSlotHint = nil
            return .unpinned
        }

        // Hidden purely because `hideUnconfiguredRings == true` and account has never logged in yet: inform user cleanly instead of silently unpinning!
        if target.isEnabled && target.showInRings && !isCurrentlyShownOnRing {
            showTransientSlotHint("该账号尚未登录（已自动隐藏空环），请先登录或关闭自动隐藏")
            return .hiddenUnconfigured
        }

        // Pinning a new account onto the rings: enforce ringCap (1...4) strictly against visible rings!
        let cap = ringCap
        if visibleRingSnapshots.count >= cap {
            showTransientSlotHint("已满 \(cap) 环，请先取消一个已展示的环")
            return .limitReached(cap)
        }

        // Release any hidden unconfigured default slot holding `showInRings == true` so the user's explicit pin takes effect immediately.
        let hiddenUnconfiguredIDs = settings.providers
            .filter { $0.isEnabled && $0.showInRings && !visibleIDs.contains($0.id) }
            .map(\.id)

        updateSettings { s in
            let currentPinnedCount = s.providers.filter { $0.isEnabled && $0.showInRings }.count
            var slotsToRelease = max(0, currentPinnedCount - (cap - 1))
            for hiddenID in hiddenUnconfiguredIDs where slotsToRelease > 0 {
                if let hIdx = s.providers.firstIndex(where: { $0.id == hiddenID }) {
                    s.providers[hIdx].showInRings = false
                    slotsToRelease -= 1
                }
            }
            if let idx = s.providers.firstIndex(where: { $0.id == id }) {
                s.providers[idx].isEnabled = true
                s.providers[idx].showInRings = true
            }
        }
        expandedSlotHint = nil
        return .pinned
    }

    func moveProvider(id: String, direction: Int) {
        updateSettings { s in
            guard let idx = s.providers.firstIndex(where: { $0.id == id }) else { return }
            let target = idx + direction
            guard target >= 0 && target < s.providers.count else { return }
            s.providers.swapAt(idx, target)
        }
    }

    /// Reorders an account by 1 visual step inside its Expanded Card section (pinned ring group or unpinned group).
    func moveProviderInDisplayGroup(id: String, direction: Int, pinnedGroup: Bool) {
        let groupIDs = (pinnedGroup ? pinnedCardSnapshots : unpinnedCardSnapshots).map(\.id)
        guard let pos = groupIDs.firstIndex(of: id) else { return }
        let targetPos = pos + direction
        guard targetPos >= 0 && targetPos < groupIDs.count else { return }
        let neighborID = groupIDs[targetPos]

        updateSettings { s in
            guard let idxA = s.providers.firstIndex(where: { $0.id == id }),
                  let idxB = s.providers.firstIndex(where: { $0.id == neighborID }) else { return }
            s.providers.swapAt(idxA, idxB)
        }
    }

    func canDeleteProvider(id: String) -> Bool {
        guard let cfg = settings.providers.first(where: { $0.id == id }) else { return false }
        if cfg.kind == .custom { return true }
        let sameKindCount = settings.providers.filter { $0.kind == cfg.kind }.count
        return sameKindCount >= 2 || !Self.defaultBaseIDs.contains(id)
    }

    @discardableResult
    func addAccount(
        kind: BuiltInProviderKind,
        alias: String = "",
        themeColor: BrandThemeColor? = nil,
        configDir: String? = nil,
        manualToken: String = "",
        accountID: String = "",
        customName: String = "",
        customShortCode: String = "",
        customGlyph: String = "",
        customCommand: String = ""
    ) -> ProviderConfig {
        let existingSameKind = settings.providers.filter { $0.kind == kind }
        let nextOrdinal = existingSameKind.count + 1
        let shortUUID = String(UUID().uuidString.prefix(6)).lowercased()
        let newID = "\(kind.rawValue)-\(shortUUID)"

        let cleanAlias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedAlias: String = {
            if !cleanAlias.isEmpty { return cleanAlias }
            if kind == .custom { return "" }
            return "账号 \(nextOrdinal)"
        }()

        let resolvedName: String = {
            if kind == .custom {
                let n = customName.trimmingCharacters(in: .whitespacesAndNewlines)
                return n.isEmpty ? "Custom AI" : n
            }
            return kind.displayBaseName
        }()

        let resolvedShortCode: String = {
            if kind == .custom {
                let c = customShortCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                return c.isEmpty ? String(resolvedName.prefix(3)).uppercased() : String(c.prefix(4))
            }
            return kind.defaultShortCode
        }()

        let resolvedGlyph: String = {
            if kind == .custom {
                let g = customGlyph.trimmingCharacters(in: .whitespacesAndNewlines)
                return g.isEmpty ? String(resolvedName.prefix(1)).uppercased() : String(g.prefix(2))
            }
            return kind.defaultGlyph
        }()

        let resolvedColor = themeColor ?? kind.defaultThemeColor
        let resolvedConfigDir: String = {
            if let explicit = configDir {
                return ProviderConfig.normalizeDirectoryPath(explicit)
            }
            if kind.supportsIsolatedConfigDir && !existingSameKind.isEmpty {
                return ProviderConfig.suggestedProfileDir(kind: kind, accountSlug: "\(nextOrdinal)-\(shortUUID.prefix(4))")
            }
            return ""
        }()

        // Pin onto rings automatically ONLY when there is an open visible ring slot (< ringCap)
        let canAutoPin = visibleRingSnapshots.count < ringCap
        let visibleIDs = Set(visibleRingSnapshots.map(\.id))

        let cfg = ProviderConfig(
            id: newID,
            kind: kind,
            name: resolvedName,
            shortCode: resolvedShortCode,
            glyph: resolvedGlyph,
            themeColor: resolvedColor,
            isEnabled: true,
            showInRings: canAutoPin,
            refreshSeconds: kind.defaultRefreshSeconds,
            manualToken: manualToken.trimmingCharacters(in: .whitespacesAndNewlines),
            customCommand: customCommand.trimmingCharacters(in: .whitespacesAndNewlines),
            accountAlias: resolvedAlias,
            configDir: resolvedConfigDir,
            accountID: accountID.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        updateSettings { s in
            // When adding a 2nd Antigravity account, bind the existing primary AGY account to its currently detected email & snapshot cache!
            if kind == .antigravity,
               let firstIdx = s.providers.firstIndex(where: { $0.kind == .antigravity }) {
                let firstID = s.providers[firstIdx].id
                if s.providers[firstIdx].accountID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let snap = snapshotsByID[firstID],
                   let email = snap.accountLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !email.isEmpty {
                    s.providers[firstIdx].accountID = email
                    if s.providers[firstIdx].accountAlias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        s.providers[firstIdx].accountAlias = "主账号"
                    }
                    if snap.status.isReady {
                        cachedRecordsByID[firstID] = CachedQuotaRecord(snapshot: snap)
                        SnapshotCacheVault.saveAll(cachedRecordsByID)
                    }
                }
            }

            if canAutoPin {
                let cap = max(1, min(4, s.maxConcentricRings))
                let currentPinnedCount = s.providers.filter { $0.isEnabled && $0.showInRings }.count
                var toRelease = max(0, currentPinnedCount - (cap - 1))
                for idx in s.providers.indices where toRelease > 0 {
                    let p = s.providers[idx]
                    if p.isEnabled && p.showInRings && !visibleIDs.contains(p.id) {
                        s.providers[idx].showInRings = false
                        toRelease -= 1
                    }
                }
            }
            s.providers.append(cfg)
        }

        Task { await refreshProvider(id: newID, force: true) }
        return cfg
    }

    func addCustomProvider(name: String, shortCode: String, glyph: String, color: BrandThemeColor, command: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        _ = addAccount(
            kind: .custom,
            alias: "",
            themeColor: color,
            customName: cleanName,
            customShortCode: shortCode,
            customGlyph: glyph,
            customCommand: command
        )
    }

    func removeProvider(id: String) {
        guard canDeleteProvider(id: id) else { return }
        cancelInFlightRefresh(for: id)
        snapshotsByID.removeValue(forKey: id)
        lastFetchAtByID.removeValue(forKey: id)
        backoffUntilByID.removeValue(forKey: id)
        if cachedRecordsByID.removeValue(forKey: id) != nil {
            SnapshotCacheVault.saveAll(cachedRecordsByID)
        }
        updateSettings { $0.providers.removeAll { $0.id == id } }
        evaluateQuotaAlerts(resetAcknowledgements: false)
    }

    func removeCustomProvider(id: String) {
        removeProvider(id: id)
    }

    private func syncConfigAppearanceIntoSnapshots() {
        for cfg in settings.providers {
            if let old = snapshotsByID[cfg.id] {
                let alias = cfg.accountAlias.trimmingCharacters(in: .whitespacesAndNewlines)
                snapshotsByID[cfg.id] = ProviderQuotaSnapshot(
                    id: cfg.id,
                    kind: cfg.kind,
                    name: cfg.name,
                    shortCode: cfg.shortCode,
                    glyph: cfg.glyph,
                    themeColor: cfg.themeColor,
                    status: old.status,
                    fiveHour: old.fiveHour,
                    weekly: old.weekly,
                    extraNote: old.extraNote,
                    planName: old.planName,
                    accountLabel: old.accountLabel,
                    accountAlias: alias.isEmpty ? nil : alias,
                    fetchedAt: old.fetchedAt,
                    rawDebug: old.rawDebug,
                    isRateLimited: old.isRateLimited,
                    isStale: old.isStale
                )
            }
        }
    }

    private func persistVaultTokens() {
        var tokens: [String: String] = [:]
        for cfg in settings.providers {
            let trimmed = cfg.manualToken.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                tokens[cfg.id] = trimmed
            }
        }
        CredentialVault.saveAll(tokens)
    }

    private func persistSettings() {
        // Strip manualToken before serializing into UserDefaults plist (secrets live exclusively in 0600 CredentialVault!)
        var sanitized = settings
        sanitized.providers = settings.providers.map { $0.strippingSecretsForDefaults() }
        if let data = try? JSONEncoder().encode(sanitized) {
            UserDefaults.standard.set(data, forKey: settingsKey)
        }
    }

    @discardableResult
    private func updateLaunchAtLogin(_ enabled: Bool) -> Bool {
        if #available(macOS 13.0, *) {
            do {
                if enabled { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
                return enabled
            } catch {
                return SMAppService.mainApp.status == .enabled
            }
        }
        return false
    }

    // MARK: - Concurrency-Safe Per-Provider Refresh, Unpinned Throttling & Multi-Account Staggering

    func refreshAll(force: Bool = false) async {
        let nowDate = Date()
        let ringIDs = Set(visibleRingSnapshots.map(\.id))

        let dueConfigs = settings.providers.filter { cfg in
            guard cfg.isEnabled else { return false }
            if force { return true }
            if inFlightTasksByID[cfg.id] != nil { return false }
            if let backoff = backoffUntilByID[cfg.id], nowDate < backoff { return false }
            guard let last = lastFetchAtByID[cfg.id] else { return true }
            let isPinned = ringIDs.contains(cfg.id)
            // Unpinned accounts throttle in background (>= 5m or 3x interval) to prevent 429 & save power!
            let effectiveInterval = isPinned
                ? Double(max(15, cfg.refreshSeconds))
                : Double(max(cfg.refreshSeconds * 3, 300))
            return nowDate.timeIntervalSince(last) >= effectiveInterval
        }

        if dueConfigs.isEmpty {
            evaluateQuotaAlerts(resetAcknowledgements: false)
            return
        }

        // Deduplicate Antigravity CLI invocations (all AGY configs share the single global `agy` session)
        var seenAgy = false
        var filteredDue: [ProviderConfig] = []
        for cfg in dueConfigs {
            if cfg.kind == .antigravity {
                if seenAgy { continue }
                seenAgy = true
            }
            filteredDue.append(cfg)
        }

        // Stagger same-kind requests gently (280ms apart) so multiple accounts on the same platform never burst concurrently
        var countByKind: [BuiltInProviderKind: Int] = [:]
        var scheduled: [(id: String, delayMs: UInt64)] = []
        for cfg in filteredDue {
            let ordinal = countByKind[cfg.kind, default: 0]
            countByKind[cfg.kind] = ordinal + 1
            scheduled.append((cfg.id, UInt64(ordinal) * 280))
        }

        let tasks = scheduled.map { item in
            Task { @MainActor [weak self] in
                if item.delayMs > 0 {
                    try? await Task.sleep(nanoseconds: item.delayMs * 1_000_000)
                }
                await self?.refreshProvider(id: item.id, force: force)
            }
        }
        for t in tasks {
            await t.value
        }
    }

    /// On-demand silent refresh when user opens the Expanded Card if unpinned accounts are > 60s stale.
    func refreshUnpinnedIfStale() {
        let nowDate = Date()
        let unpinnedIDs = unpinnedCardSnapshots.map(\.id)
        let staleIDs = unpinnedIDs.filter { id in
            if inFlightTasksByID[id] != nil { return false }
            if let backoff = backoffUntilByID[id], nowDate < backoff { return false }
            guard let last = lastFetchAtByID[id] else { return true }
            return nowDate.timeIntervalSince(last) >= 60
        }
        guard !staleIDs.isEmpty else { return }

        Task { @MainActor [weak self] in
            var seenAgy = false
            for (idx, id) in staleIDs.enumerated() {
                guard let self,
                      let cfg = self.settings.providers.first(where: { $0.id == id && $0.isEnabled }) else { continue }
                if cfg.kind == .antigravity {
                    if seenAgy { continue }
                    seenAgy = true
                }
                if idx > 0 {
                    try? await Task.sleep(nanoseconds: 220_000_000)
                }
                await self.refreshProvider(id: id, force: false)
            }
        }
    }

    func refreshProvider(id: String, force: Bool = false) async {
        guard let cfg = settings.providers.first(where: { $0.id == id && $0.isEnabled }) else {
            evaluateQuotaAlerts(resetAcknowledgements: false)
            return
        }

        // Skip duplicate non-forced background poll if one is already running
        if !force, inFlightTasksByID[id] != nil { return }

        // Cancel any superseded in-flight request and bump generation counter
        cancelInFlightRefresh(for: id)
        let gen = (generationByID[id] ?? 0) + 1
        generationByID[id] = gen

        let task = Task<Void, Never> { @MainActor [weak self] in
            // Execute directly inside the structured Task (blocking I/O inside providers already runs on dedicated queues)
            // so `task.cancel()` propagates immediately into URLSession.data(for:) (R2-BUG-06)!
            let provider = Self.providerImpl(for: cfg.kind)
            let snap = await provider.fetch(config: cfg, forceRefresh: force)

            guard let self else { return }
            defer {
                if self.generationByID[id] == gen {
                    self.inFlightTasksByID.removeValue(forKey: id)
                }
                self.isRefreshingAny = !self.inFlightTasksByID.isEmpty
                self.evaluateQuotaAlerts(resetAcknowledgements: false)
            }

            // Discard stale/cancelled response if superseded or if provider was disabled/removed!
            guard !Task.isCancelled,
                  self.generationByID[id] == gen,
                  let latestCfg = self.settings.providers.first(where: { $0.id == id && $0.isEnabled }) else {
                return
            }

            self.lastFetchAtByID[id] = Date()

            if snap.isRateLimited {
                self.backoffUntilByID[id] = Date().addingTimeInterval(300)
            } else {
                self.backoffUntilByID.removeValue(forKey: id)
            }

            // Special handling for multi-account Antigravity: propagate ALL outcomes (ready, error, notConfigured) across AGY slots so deduplicated polls never stall or overwrite!
            if latestCfg.kind == .antigravity {
                let agyConfigs = self.settings.providers.filter { $0.kind == .antigravity && $0.isEnabled }
                if agyConfigs.count >= 2 {
                    self.applyMultiAccountAntigravitySnapshot(snap, agyConfigs: agyConfigs)
                    return
                }
            }

            // Preserve last known good ring data during transient errors/429 so rings never blink out of existence!
            if case .error(let errMsg) = snap.status,
               let prev = self.snapshotsByID[id],
               prev.status.isReady {
                let alias = latestCfg.accountAlias.trimmingCharacters(in: .whitespacesAndNewlines)
                self.snapshotsByID[id] = ProviderQuotaSnapshot(
                    id: prev.id,
                    kind: prev.kind,
                    name: latestCfg.name,
                    shortCode: latestCfg.shortCode,
                    glyph: latestCfg.glyph,
                    themeColor: latestCfg.themeColor,
                    status: .ready,
                    fiveHour: prev.fiveHour,
                    weekly: prev.weekly,
                    extraNote: "上次缓存 · \(String(errMsg.prefix(36)))",
                    planName: prev.planName,
                    accountLabel: prev.accountLabel,
                    accountAlias: alias.isEmpty ? nil : alias,
                    fetchedAt: prev.fetchedAt,
                    rawDebug: snap.rawDebug,
                    isRateLimited: snap.isRateLimited,
                    isStale: true
                )
            } else {
                self.snapshotsByID[id] = snap
                if snap.status.isReady {
                    self.cachedRecordsByID[id] = CachedQuotaRecord(snapshot: snap)
                    SnapshotCacheVault.saveAll(self.cachedRecordsByID)
                }
            }
        }

        inFlightTasksByID[id] = task
        isRefreshingAny = !inFlightTasksByID.isEmpty
        await task.value
    }

    /// Routes a live `agy usage --json` result (ready, error, or notConfigured) across all enabled Antigravity accounts:
    /// matches by `liveEmail`, binds first unbound slot if new, preserves switched-away caches, and prevents stale `.loading` ping-pong.
    private func applyMultiAccountAntigravitySnapshot(_ liveSnap: ProviderQuotaSnapshot, agyConfigs: [ProviderConfig]) {
        let nowDate = Date()

        // Non-ready outcomes (error / notConfigured): update lastFetchAt for ALL AGY configs and preserve caches cleanly!
        guard liveSnap.status.isReady else {
            let fallbackMsg: String = {
                switch liveSnap.status {
                case .error(let msg): return "上次缓存 · \(String(msg.prefix(36)))"
                case .notConfigured: return "当前 agy 未登录 · 显示上次缓存"
                default: return "上次缓存"
                }
            }()
            for cfg in agyConfigs {
                lastFetchAtByID[cfg.id] = nowDate
                if let cached = cachedRecordsByID[cfg.id] {
                    snapshotsByID[cfg.id] = cached.toSnapshot(config: cfg, staleNote: fallbackMsg)
                } else {
                    let bound = cfg.accountID.trimmingCharacters(in: .whitespacesAndNewlines)
                    snapshotsByID[cfg.id] = ProviderUtilities.makeSnapshot(
                        config: cfg,
                        status: liveSnap.status,
                        accountLabel: bound.isEmpty ? nil : bound,
                        rawDebug: liveSnap.rawDebug,
                        isRateLimited: liveSnap.isRateLimited
                    )
                }
            }
            return
        }

        let liveEmail = (liveSnap.accountLabel ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        // Find matching bound config by email (case-insensitive), else claim first unbound AGY config.
        // If `liveEmail` is absent, ONLY attribute to an unbound config — NEVER blindly overwrite a bound account's cache!
        var matchedID: String? = nil
        if !liveEmail.isEmpty {
            matchedID = agyConfigs.first {
                $0.accountID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == liveEmail.lowercased()
            }?.id
            if matchedID == nil,
               let unbound = agyConfigs.first(where: { $0.accountID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                matchedID = unbound.id
                updateSettings(disableAnimation: true) { s in
                    if let idx = s.providers.firstIndex(where: { $0.id == unbound.id }) {
                        s.providers[idx].accountID = liveEmail
                    }
                }
            }
        } else {
            matchedID = agyConfigs.first(where: { $0.accountID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.id
        }

        var cacheDirty = false
        for cfg in agyConfigs {
            lastFetchAtByID[cfg.id] = nowDate
            let alias = cfg.accountAlias.trimmingCharacters(in: .whitespacesAndNewlines)

            if cfg.id == matchedID {
                let routed = ProviderQuotaSnapshot(
                    id: cfg.id,
                    kind: cfg.kind,
                    name: cfg.name,
                    shortCode: cfg.shortCode,
                    glyph: cfg.glyph,
                    themeColor: cfg.themeColor,
                    status: liveSnap.status,
                    fiveHour: liveSnap.fiveHour,
                    weekly: liveSnap.weekly,
                    extraNote: liveSnap.extraNote,
                    planName: liveSnap.planName,
                    accountLabel: liveEmail.isEmpty ? liveSnap.accountLabel : liveEmail,
                    accountAlias: alias.isEmpty ? nil : alias,
                    fetchedAt: liveSnap.fetchedAt,
                    rawDebug: liveSnap.rawDebug,
                    isRateLimited: liveSnap.isRateLimited,
                    isStale: false
                )
                snapshotsByID[cfg.id] = routed
                cachedRecordsByID[cfg.id] = CachedQuotaRecord(snapshot: routed)
                cacheDirty = true
            } else {
                let switchMsg = liveEmail.isEmpty
                    ? "agy 未返回当前邮箱 · 保留缓存"
                    : "已切走（当前 \(liveEmail)）· 显示上次缓存"
                if let cached = cachedRecordsByID[cfg.id] {
                    snapshotsByID[cfg.id] = cached.toSnapshot(config: cfg, staleNote: switchMsg)
                } else if let prev = snapshotsByID[cfg.id], prev.status.isReady {
                    let rec = CachedQuotaRecord(snapshot: prev)
                    cachedRecordsByID[cfg.id] = rec
                    cacheDirty = true
                    snapshotsByID[cfg.id] = rec.toSnapshot(config: cfg, staleNote: switchMsg)
                } else {
                    let bound = cfg.accountID.trimmingCharacters(in: .whitespacesAndNewlines)
                    let hint = bound.isEmpty
                        ? "请点设置“终端切号登录 agy”登录此账号后自动归档"
                        : "当前 agy 登录为 \(liveEmail.isEmpty ? "未识别邮箱" : liveEmail)，切回 \(bound) 自动同步"
                    snapshotsByID[cfg.id] = ProviderUtilities.makeSnapshot(
                        config: cfg,
                        status: .notConfigured(hint),
                        accountLabel: bound.isEmpty ? nil : bound
                    )
                }
            }
        }

        if cacheDirty {
            SnapshotCacheVault.saveAll(cachedRecordsByID)
        }
    }

    private func cancelInFlightRefresh(for id: String) {
        generationByID[id] = (generationByID[id] ?? 0) + 1
        inFlightTasksByID[id]?.cancel()
        inFlightTasksByID.removeValue(forKey: id)
        isRefreshingAny = !inFlightTasksByID.isEmpty
    }

    private nonisolated static func providerImpl(for kind: BuiltInProviderKind) -> QuotaProvider {
        switch kind {
        case .antigravity: return AntigravityProvider()
        case .claude: return ClaudeProvider()
        case .codex: return CodexProvider()
        case .opencodeGo: return OpenCodeGoProvider()
        case .custom: return CustomCommandProvider()
        }
    }

    private func startScheduler() {
        mainTimer?.invalidate()
        // Single unified 15s energy-efficient timer with 2s tolerance on .common mode
        let t = Timer(timeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                // Only mutate @Published `now` when a countdown UI is actually visible (saves idle view diffs!)
                if self.isAnyCountdownVisible {
                    self.now = Date()
                }
                await self.refreshAll(force: false)
            }
        }
        t.tolerance = 2.0
        RunLoop.main.add(t, forMode: .common)
        mainTimer = t
    }

    static func currentMemoryFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size) / 4
        let kerr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kerr == KERN_SUCCESS ? Double(info.phys_footprint) / (1024.0 * 1024.0) : 0
    }
}
