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

@MainActor
final class QuotaStore: ObservableObject {
    static let shared = QuotaStore()

    @Published var settings: LumaQuotaSettings
    @Published var snapshotsByID: [String: ProviderQuotaSnapshot] = [:]
    @Published var isRefreshingAny: Bool = false
    @Published var now: Date = Date()

    // Live UI Presentation State (120Hz Pure-GPU State Machine!)
    @Published var visualMode: WidgetVisualMode = .compactOrb
    @Published var orbHoverTarget: OrbHoverTarget = .none
    @Published var activeDrawerTarget: OrbHoverTarget = .none
    @Published var lastVisibleDrawerTarget: OrbHoverTarget = .centerOverview
    @Published var isHoveringOrb: Bool = false
    @Published var isHoveringDrawer: Bool = false
    @Published var isMenuBarPopoverOpen: Bool = false
    @Published var isDragging: Bool = false
    @Published var expandedCardSize: CGSize = CGSize(width: 312, height: 220)
    @Published var maxExpandedCardHeight: CGFloat = 468

    // Quota Low-Remaining Flashing Alert State (0.0% idle CPU when empty!)
    @Published var unacknowledgedAlertKeys: Set<QuotaAlertKey> = []
    @Published var previewAlertProviderIDs: Set<String> = []
    @Published var alertPulsePhase: Bool = false

    var onMenuBarUpdate: (() -> Void)?

    private let settingsKey = "dev.lumaquota.app.settings.v1"
    private var lastFetchAtByID: [String: Date] = [:]
    private var backoffUntilByID: [String: Date] = [:]
    private var acknowledgedAlertKeys: Set<QuotaAlertKey> = []
    private var inFlightTasksByID: [String: Task<Void, Never>] = [:]
    private var generationByID: [String: Int] = [:]
    private var alertPulseTimer: Timer?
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
        if migratedLegacyPlaintext {
            persistSettings() // Immediately scrub legacy plaintext tokens out of UserDefaults plist!
        }

        if settings.edgeAutoHideEnabled && settings.dockedEdge != .none {
            self.visualMode = .edgeSliver
        } else {
            self.visualMode = .compactOrb
        }

        startScheduler()
        Task { await refreshAll(force: true) }
    }

    // MARK: - Computed Ring & Card Data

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
    /// NOTE: `hideUnconfiguredRings` hides `.notConfigured`/`.idle`, NEVER transient `.error`!
    var visibleRingSnapshots: [ProviderQuotaSnapshot] {
        let cap = max(1, min(4, settings.maxConcentricRings))
        let enabledInOrder = settings.providers.filter { $0.isEnabled && $0.showInRings }
        let mapped = enabledInOrder.map { cfg in
            snapshotsByID[cfg.id] ?? ProviderUtilities.makeSnapshot(config: cfg, status: .loading)
        }

        if settings.hideUnconfiguredRings {
            let active = mapped.filter { snap in
                switch snap.status {
                case .ready, .loading, .error: return true
                case .idle, .notConfigured: return false
                }
            }
            if !active.isEmpty {
                return Array(active.prefix(cap))
            }
        }
        return Array(mapped.prefix(cap))
    }

    /// Real 1-based ring order index for a provider (nil if currently not on the concentric orb).
    func activeRingIndex(for providerID: String) -> Int? {
        visibleRingSnapshots.firstIndex { $0.id == providerID }
    }

    /// Sleek Apple-Watch-proportioned growing diameter: 1 = 88pt, 2 = 94pt, 3 = 104pt, 4 = 114pt!
    var orbDiameter: CGFloat {
        let count = max(1, min(4, visibleRingSnapshots.count))
        switch count {
        case 1: return 88
        case 2: return 94
        case 3: return 104
        default: return 114
        }
    }

    /// Balanced vertical sliver height evenly divided by active ring count.
    var edgeSliverHeight: CGFloat {
        let count = max(1, min(4, visibleRingSnapshots.count))
        switch count {
        case 1: return 56
        case 2: return 64
        case 3: return 70
        default: return 76
        }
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
            syncAlertPulseTimer()
            onMenuBarUpdate?()
            return
        }

        // Monitor all enabled providers consistently with Expanded Card badges!
        let enabledSnapshots = activeCardSnapshots
        let enabledIDs = Set(enabledSnapshots.map(\.id))
        previewAlertProviderIDs = previewAlertProviderIDs.intersection(enabledIDs)

        var currentlyLowKeys = Set<QuotaAlertKey>()
        for snap in enabledSnapshots {
            let state = alertState(for: snap)
            if state.fiveHourLow {
                currentlyLowKeys.insert(QuotaAlertKey(providerID: snap.id, window: .fiveHour))
            }
            if state.weeklyLow {
                currentlyLowKeys.insert(QuotaAlertKey(providerID: snap.id, window: .weekly))
            }
        }

        // Auto re-arm any window whose quota recovered above threshold or whose provider was disabled/removed
        acknowledgedAlertKeys = acknowledgedAlertKeys.intersection(currentlyLowKeys)

        let nextUnack = currentlyLowKeys.subtracting(acknowledgedAlertKeys)
        if unacknowledgedAlertKeys != nextUnack {
            unacknowledgedAlertKeys = nextUnack
        }
        syncAlertPulseTimer()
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
        syncAlertPulseTimer()
        onMenuBarUpdate?()
    }

    func acknowledgeAllAlerts() {
        guard hasUnacknowledgedAlert else { return }
        // Only real low-quota keys enter acknowledgedAlertKeys (preview alerts never pollute it!)
        acknowledgedAlertKeys.formUnion(unacknowledgedAlertKeys)
        unacknowledgedAlertKeys.removeAll()
        previewAlertProviderIDs.removeAll()
        syncAlertPulseTimer()
        onMenuBarUpdate?()
    }

    func triggerTestAlert() {
        let targetID: String?
        if let lowest = headlineSnapshot {
            targetID = lowest.id
        } else if let first = visibleRingSnapshots.first ?? activeCardSnapshots.first {
            targetID = first.id
        } else {
            targetID = nil
        }
        guard let targetID else { return }
        previewAlertProviderIDs.insert(targetID)
        syncAlertPulseTimer()
        onMenuBarUpdate?()
    }

    private func syncAlertPulseTimer() {
        if !hasUnacknowledgedAlert {
            alertPulseTimer?.invalidate()
            alertPulseTimer = nil
            if alertPulsePhase {
                alertPulsePhase = false
            }
        } else if alertPulseTimer == nil {
            alertPulsePhase = true
            let t = Timer(timeInterval: 0.72, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if !self.hasUnacknowledgedAlert {
                        self.syncAlertPulseTimer()
                    } else {
                        self.alertPulsePhase.toggle()
                    }
                }
            }
            t.tolerance = 0.08
            RunLoop.main.add(t, forMode: .common)
            alertPulseTimer = t
        }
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
        let ready = visibleRingSnapshots.filter { $0.status.isReady }
        guard !ready.isEmpty else { return alertPrefix + "LQ" }
        if ready.count == 1, let only = ready.first {
            if let fh = only.fiveHour, let wk = only.weekly {
                return "\(alertPrefix)\(only.shortCode) \(fh.percentText)·周\(wk.percentText)"
            }
            return "\(alertPrefix)\(only.shortCode) \(Int(min(100, max(0, only.headlinePercent)).rounded()))%"
        }
        if let lowest = headlineSnapshot {
            let val = min(100, max(0, lowest.minimumRemainingPercent ?? lowest.headlinePercent))
            return "\(alertPrefix)\(lowest.shortCode) \(Int(val.rounded()))%"
        }
        return alertPrefix + "LQ"
    }

    // MARK: - Settings Mutations

    func updateSettings(disableAnimation: Bool = false, _ mutate: (inout LumaQuotaSettings) -> Void) {
        let old = settings
        var next = settings
        mutate(&next)
        next.maxConcentricRings = max(1, min(4, next.maxConcentricRings))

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

        // Cancel in-flight refreshes & clear stale snapshots for newly disabled providers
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
            old.providers.map(\.shortCode) != next.providers.map(\.shortCode) {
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

    /// Commits buffered Token / Custom Command edits for a single provider and immediately tests ONLY that provider.
    func saveCredentialsAndTest(providerID: String, manualToken: String? = nil, customCommand: String? = nil) {
        updateSettings { s in
            guard let idx = s.providers.firstIndex(where: { $0.id == providerID }) else { return }
            if let manualToken {
                s.providers[idx].manualToken = manualToken.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let customCommand {
                s.providers[idx].customCommand = customCommand.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        Task { await refreshProvider(id: providerID, force: true) }
    }

    func moveProvider(id: String, direction: Int) {
        updateSettings { s in
            guard let idx = s.providers.firstIndex(where: { $0.id == id }) else { return }
            let target = idx + direction
            guard target >= 0 && target < s.providers.count else { return }
            s.providers.swapAt(idx, target)
        }
    }

    func addCustomProvider(name: String, shortCode: String, glyph: String, color: BrandThemeColor, command: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        let code = shortCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let g = glyph.trimmingCharacters(in: .whitespacesAndNewlines)
        let newID = "custom-\(UUID().uuidString.prefix(8))"
        let cfg = ProviderConfig(
            id: newID,
            kind: .custom,
            name: cleanName,
            shortCode: code.isEmpty ? String(cleanName.prefix(3)).uppercased() : String(code.prefix(4)),
            glyph: g.isEmpty ? String(cleanName.prefix(1)).uppercased() : String(g.prefix(2)),
            themeColor: color,
            isEnabled: true,
            showInRings: true,
            refreshSeconds: 60,
            manualToken: "",
            customCommand: command.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        updateSettings { $0.providers.append(cfg) }
        Task { await refreshProvider(id: newID, force: true) }
    }

    func removeCustomProvider(id: String) {
        cancelInFlightRefresh(for: id)
        snapshotsByID.removeValue(forKey: id)
        lastFetchAtByID.removeValue(forKey: id)
        backoffUntilByID.removeValue(forKey: id)
        updateSettings { $0.providers.removeAll { $0.id == id && $0.kind == .custom } }
        evaluateQuotaAlerts(resetAcknowledgements: false)
    }

    private func syncConfigAppearanceIntoSnapshots() {
        for cfg in settings.providers {
            if let old = snapshotsByID[cfg.id] {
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

    // MARK: - Concurrency-Safe Per-Provider Refresh & Rate-Limit Backoff

    func refreshAll(force: Bool = false) async {
        let nowDate = Date()
        let dueConfigs = settings.providers.filter { cfg in
            guard cfg.isEnabled else { return false }
            if force { return true }
            if inFlightTasksByID[cfg.id] != nil { return false }
            if let backoff = backoffUntilByID[cfg.id], nowDate < backoff { return false }
            guard let last = lastFetchAtByID[cfg.id] else { return true }
            return nowDate.timeIntervalSince(last) >= Double(max(15, cfg.refreshSeconds))
        }

        if dueConfigs.isEmpty {
            evaluateQuotaAlerts(resetAcknowledgements: false)
            return
        }

        let dueIDs = dueConfigs.map(\.id)
        let tasks = dueIDs.map { id in
            Task { @MainActor [weak self] in
                await self?.refreshProvider(id: id, force: force)
            }
        }
        for t in tasks {
            await t.value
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
                  self.settings.providers.contains(where: { $0.id == id && $0.isEnabled }) else {
                return
            }

            self.lastFetchAtByID[id] = Date()

            if snap.isRateLimited {
                self.backoffUntilByID[id] = Date().addingTimeInterval(300)
            } else {
                self.backoffUntilByID.removeValue(forKey: id)
            }

            // Preserve last known good ring data during transient errors/429 so rings never blink out of existence!
            if case .error(let errMsg) = snap.status,
               let prev = self.snapshotsByID[id],
               prev.status.isReady {
                self.snapshotsByID[id] = ProviderQuotaSnapshot(
                    id: prev.id,
                    kind: prev.kind,
                    name: cfg.name,
                    shortCode: cfg.shortCode,
                    glyph: cfg.glyph,
                    themeColor: cfg.themeColor,
                    status: .ready,
                    fiveHour: prev.fiveHour,
                    weekly: prev.weekly,
                    extraNote: "上次缓存 · \(String(errMsg.prefix(36)))",
                    planName: prev.planName,
                    accountLabel: prev.accountLabel,
                    fetchedAt: prev.fetchedAt,
                    rawDebug: snap.rawDebug,
                    isRateLimited: snap.isRateLimited,
                    isStale: true
                )
            } else {
                self.snapshotsByID[id] = snap
            }
        }

        inFlightTasksByID[id] = task
        isRefreshingAny = !inFlightTasksByID.isEmpty
        await task.value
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
