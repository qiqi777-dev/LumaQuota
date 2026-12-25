import Foundation

enum DockedScreenEdge: String, Codable, Equatable, Sendable {
    case none
    case left
    case right
}

enum WidgetVisualMode: Equatable {
    case edgeSliver
    case compactOrb
    case expandedCard
}

enum UIScaleMode: String, Codable, CaseIterable, Identifiable, Equatable, Sendable {
    case auto = "自动适配"
    case standard = "标准 100%"
    case comfortable = "舒适 112%"
    case large = "大字 125%"

    var id: String { rawValue }

    var fixedScale: CGFloat? {
        switch self {
        case .auto: return nil
        case .standard: return 1.0
        case .comfortable: return 1.12
        case .large: return 1.25
        }
    }
}

enum OrbCenterDisplayMode: String, Codable, CaseIterable, Identifiable, Equatable, Sendable {
    case lowestQuota = "最低额度"
    case soonestReset = "最快倒计时"
    case clock = "桌面时钟"
    case brandBadge = "品牌徽章"
    case minimalDot = "极简留白"

    var id: String { rawValue }
}

struct LumaQuotaSettings: Codable, Equatable {
    var providers: [ProviderConfig] = ProviderConfig.defaultProviders
    /// Visual cap on simultaneous concentric rings (default 4, range 1...4). Extra enabled providers appear in Expanded Card.
    var maxConcentricRings: Int = 4
    /// Auto-tuck into a sleek 14pt translucent edge sliver when placed within 16pt of the left or right screen edge.
    var edgeAutoHideEnabled: Bool = true
    /// Hide providers that are not installed/logged in on this machine from taking up empty rings.
    var hideUnconfiguredRings: Bool = true
    /// Keep floating widget above other windows.
    var alwaysOnTop: Bool = true
    /// Show concise lowest/primary summary right next to the menu bar icon.
    var showMenuBarSummary: Bool = true
    var launchAtLogin: Bool = false
    /// Adaptive multi-resolution scale mode to ensure crisp legible fonts across 1x/Retina/4K/5K/small screens.
    var uiScaleMode: UIScaleMode = .auto
    /// What to display inside the center hole of a 2–4 ring orb (switchable anytime from Settings or right-click menu).
    var orbCenterDisplayMode: OrbCenterDisplayMode = .lowestQuota

    // Quota Low-Remaining Alert Settings
    var quotaAlertEnabled: Bool = true
    /// Weekly remaining % threshold that triggers flashing alert (0 = disabled, default 20%)
    var weeklyAlertThreshold: Int = 20
    /// 5-hour remaining % threshold that triggers flashing alert (0 = disabled, default 20%)
    var fiveHourAlertThreshold: Int = 20

    // Persisted desktop anchor (immutable across expand/collapse & edge peek!)
    var anchorX: Double? = nil
    var anchorY: Double? = nil
    var anchorRight: Bool = true
    var anchorTop: Bool = true
    var dockedEdge: DockedScreenEdge = .none

    init() {}

    private enum CodingKeys: String, CodingKey {
        case providers, maxConcentricRings, edgeAutoHideEnabled, hideUnconfiguredRings
        case alwaysOnTop, showMenuBarSummary, launchAtLogin, uiScaleMode, orbCenterDisplayMode
        case quotaAlertEnabled, weeklyAlertThreshold, fiveHourAlertThreshold
        case anchorX, anchorY, anchorRight, anchorTop, dockedEdge
    }

    /// Backward-compatible decoder so existing saved preferences upgrade cleanly when new fields are added.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LumaQuotaSettings()
        self.providers = try c.decodeIfPresent([ProviderConfig].self, forKey: .providers) ?? d.providers
        self.maxConcentricRings = try c.decodeIfPresent(Int.self, forKey: .maxConcentricRings) ?? d.maxConcentricRings
        self.edgeAutoHideEnabled = try c.decodeIfPresent(Bool.self, forKey: .edgeAutoHideEnabled) ?? d.edgeAutoHideEnabled
        self.hideUnconfiguredRings = try c.decodeIfPresent(Bool.self, forKey: .hideUnconfiguredRings) ?? d.hideUnconfiguredRings
        self.alwaysOnTop = try c.decodeIfPresent(Bool.self, forKey: .alwaysOnTop) ?? d.alwaysOnTop
        self.showMenuBarSummary = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarSummary) ?? d.showMenuBarSummary
        self.launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? d.launchAtLogin
        self.uiScaleMode = try c.decodeIfPresent(UIScaleMode.self, forKey: .uiScaleMode) ?? d.uiScaleMode
        self.orbCenterDisplayMode = try c.decodeIfPresent(OrbCenterDisplayMode.self, forKey: .orbCenterDisplayMode) ?? d.orbCenterDisplayMode
        self.quotaAlertEnabled = try c.decodeIfPresent(Bool.self, forKey: .quotaAlertEnabled) ?? d.quotaAlertEnabled
        self.weeklyAlertThreshold = try c.decodeIfPresent(Int.self, forKey: .weeklyAlertThreshold) ?? d.weeklyAlertThreshold
        self.fiveHourAlertThreshold = try c.decodeIfPresent(Int.self, forKey: .fiveHourAlertThreshold) ?? d.fiveHourAlertThreshold
        self.anchorX = try c.decodeIfPresent(Double.self, forKey: .anchorX)
        self.anchorY = try c.decodeIfPresent(Double.self, forKey: .anchorY)
        self.anchorRight = try c.decodeIfPresent(Bool.self, forKey: .anchorRight) ?? d.anchorRight
        self.anchorTop = try c.decodeIfPresent(Bool.self, forKey: .anchorTop) ?? d.anchorTop
        self.dockedEdge = try c.decodeIfPresent(DockedScreenEdge.self, forKey: .dockedEdge) ?? d.dockedEdge
    }
}
