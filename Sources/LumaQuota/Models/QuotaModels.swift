import Foundation
import SwiftUI

enum BuiltInProviderKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case antigravity
    case claude
    case codex
    case opencodeGo
    case custom

    var id: String { rawValue }

    var displayBaseName: String {
        switch self {
        case .antigravity: return "Antigravity"
        case .claude: return "Claude"
        case .codex: return "GPT / Codex"
        case .opencodeGo: return "OpenCode Go"
        case .custom: return "自定义平台"
        }
    }

    var defaultShortCode: String {
        switch self {
        case .antigravity: return "AGY"
        case .claude: return "CLD"
        case .codex: return "GPT"
        case .opencodeGo: return "OCG"
        case .custom: return "CST"
        }
    }

    var defaultGlyph: String {
        switch self {
        case .antigravity: return "✦"
        case .claude: return "✳"
        case .codex: return "G"
        case .opencodeGo: return "O"
        case .custom: return "C"
        }
    }

    var defaultThemeColor: BrandThemeColor {
        switch self {
        case .antigravity: return .auroraCyan
        case .claude: return .terracottaOrange
        case .codex: return .pearlWhite
        case .opencodeGo: return .electricIndigo
        case .custom: return .emeraldGreen
        }
    }

    var defaultRefreshSeconds: Int {
        switch self {
        case .antigravity: return 30
        case .claude: return 180
        case .codex: return 180
        case .opencodeGo: return 120
        case .custom: return 60
        }
    }

    var supportsIsolatedConfigDir: Bool {
        switch self {
        case .claude, .codex, .opencodeGo: return true
        case .antigravity, .custom: return false
        }
    }
}

/// Resolved per-ring palette supporting subtle same-brand-family variations when multiple accounts of the same platform share the rings.
struct RingColorPalette: Equatable, Sendable {
    let gradientColors: [Color]
    let primaryColor: Color
    let weeklyTintColor: Color
    let isLightTrack: Bool
    /// 0 = classic pure arc; 1 = delicate inner pearl filament; 2 = reversed sheen + leading glint; 3 = refined dual sheen + leading glint
    let styleVariant: Int
}

enum BrandThemeColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case auroraCyan = "极光青蓝"
    case terracottaOrange = "陶土暖橙"
    case pearlWhite = "珍珠白银"
    case electricIndigo = "电光靛紫"
    case emeraldGreen = "翡翠绿"
    case rosePink = "玫瑰粉"
    case amberGold = "琥珀金"

    var id: String { rawValue }

    var gradientColors: [Color] {
        switch self {
        case .auroraCyan:
            return [
                Color(red: 0.16, green: 0.90, blue: 0.67),
                Color(red: 0.12, green: 0.84, blue: 0.88),
                Color(red: 0.24, green: 0.72, blue: 0.98)
            ]
        case .terracottaOrange:
            return [
                Color(red: 1.00, green: 0.60, blue: 0.30),
                Color(red: 0.98, green: 0.45, blue: 0.16),
                Color(red: 1.00, green: 0.54, blue: 0.24)
            ]
        case .pearlWhite:
            return [
                Color(red: 0.99, green: 1.00, blue: 1.00),
                Color(red: 0.84, green: 0.90, blue: 0.98),
                Color(red: 0.96, green: 0.98, blue: 1.00)
            ]
        case .electricIndigo:
            return [
                Color(red: 0.68, green: 0.56, blue: 1.00),
                Color(red: 0.48, green: 0.56, blue: 1.00),
                Color(red: 0.42, green: 0.70, blue: 1.00)
            ]
        case .emeraldGreen:
            return [
                Color(red: 0.16, green: 0.92, blue: 0.62),
                Color(red: 0.08, green: 0.78, blue: 0.56)
            ]
        case .rosePink:
            return [
                Color(red: 1.00, green: 0.42, blue: 0.62),
                Color(red: 0.96, green: 0.26, blue: 0.48)
            ]
        case .amberGold:
            return [
                Color(red: 1.00, green: 0.84, blue: 0.30),
                Color(red: 0.98, green: 0.66, blue: 0.12)
            ]
        }
    }

    var primaryColor: Color {
        gradientColors[0]
    }

    var weeklyTintColor: Color {
        gradientColors.count > 1 ? gradientColors[1] : gradientColors[0]
    }

    var contrastMarkColor: Color {
        Color(red: 0.05, green: 0.08, blue: 0.12).opacity(0.82)
    }

    var glyphTintColor: Color {
        Color(red: 0.06, green: 0.08, blue: 0.12)
    }

    /// Returns classic brand gradient for `variantIndex == 0`, and harmonious same-family hue/luminance shifts for sibling accounts (`1...3`).
    func variantPalette(variantIndex: Int) -> RingColorPalette {
        let clamped = max(0, variantIndex % 4)
        guard clamped > 0 else {
            return RingColorPalette(
                gradientColors: gradientColors,
                primaryColor: primaryColor,
                weeklyTintColor: weeklyTintColor,
                isLightTrack: self == .pearlWhite,
                styleVariant: 0
            )
        }

        let colors: [Color]
        switch (self, clamped) {
        // Aurora Cyan family: cyan-teal -> glacier sky -> mint jade -> ice aqua
        case (.auroraCyan, 1):
            colors = [
                Color(red: 0.30, green: 0.78, blue: 1.00),
                Color(red: 0.38, green: 0.64, blue: 1.00),
                Color(red: 0.24, green: 0.86, blue: 0.96)
            ]
        case (.auroraCyan, 2):
            colors = [
                Color(red: 0.14, green: 0.94, blue: 0.58),
                Color(red: 0.22, green: 0.90, blue: 0.76),
                Color(red: 0.10, green: 0.80, blue: 0.68)
            ]
        case (.auroraCyan, _):
            colors = [
                Color(red: 0.56, green: 0.93, blue: 1.00),
                Color(red: 0.34, green: 0.84, blue: 0.98),
                Color(red: 0.44, green: 0.96, blue: 0.88)
            ]

        // Terracotta Orange family: terracotta -> warm apricot gold -> coral vermilion -> soft peach
        case (.terracottaOrange, 1):
            colors = [
                Color(red: 1.00, green: 0.76, blue: 0.34),
                Color(red: 1.00, green: 0.58, blue: 0.20),
                Color(red: 1.00, green: 0.70, blue: 0.28)
            ]
        case (.terracottaOrange, 2):
            colors = [
                Color(red: 1.00, green: 0.47, blue: 0.38),
                Color(red: 0.96, green: 0.34, blue: 0.30),
                Color(red: 1.00, green: 0.54, blue: 0.36)
            ]
        case (.terracottaOrange, _):
            colors = [
                Color(red: 1.00, green: 0.68, blue: 0.52),
                Color(red: 0.98, green: 0.52, blue: 0.38),
                Color(red: 1.00, green: 0.76, blue: 0.56)
            ]

        // Pearl White family: pure pearl -> cool moonstone ice -> warm champagne platinum -> silver lilac
        case (.pearlWhite, 1):
            colors = [
                Color(red: 0.78, green: 0.91, blue: 1.00),
                Color(red: 0.62, green: 0.80, blue: 0.98),
                Color(red: 0.84, green: 0.94, blue: 1.00)
            ]
        case (.pearlWhite, 2):
            colors = [
                Color(red: 1.00, green: 0.95, blue: 0.84),
                Color(red: 0.92, green: 0.85, blue: 0.72),
                Color(red: 0.99, green: 0.93, blue: 0.80)
            ]
        case (.pearlWhite, _):
            colors = [
                Color(red: 0.88, green: 0.86, blue: 1.00),
                Color(red: 0.76, green: 0.78, blue: 0.96),
                Color(red: 0.92, green: 0.90, blue: 1.00)
            ]

        // Electric Indigo family: indigo -> bright lavender -> cobalt sky -> orchid violet
        case (.electricIndigo, 1):
            colors = [
                Color(red: 0.82, green: 0.56, blue: 1.00),
                Color(red: 0.68, green: 0.44, blue: 0.98),
                Color(red: 0.86, green: 0.62, blue: 1.00)
            ]
        case (.electricIndigo, 2):
            colors = [
                Color(red: 0.40, green: 0.68, blue: 1.00),
                Color(red: 0.32, green: 0.54, blue: 0.98),
                Color(red: 0.52, green: 0.76, blue: 1.00)
            ]
        case (.electricIndigo, _):
            colors = [
                Color(red: 0.76, green: 0.70, blue: 1.00),
                Color(red: 0.56, green: 0.64, blue: 1.00),
                Color(red: 0.70, green: 0.80, blue: 1.00)
            ]

        // Emerald Green family
        case (.emeraldGreen, 1):
            colors = [
                Color(red: 0.38, green: 0.96, blue: 0.52),
                Color(red: 0.18, green: 0.84, blue: 0.44)
            ]
        case (.emeraldGreen, 2):
            colors = [
                Color(red: 0.12, green: 0.88, blue: 0.78),
                Color(red: 0.08, green: 0.74, blue: 0.72)
            ]
        case (.emeraldGreen, _):
            colors = [
                Color(red: 0.54, green: 0.96, blue: 0.76),
                Color(red: 0.24, green: 0.86, blue: 0.66)
            ]

        // Rose Pink family
        case (.rosePink, 1):
            colors = [
                Color(red: 1.00, green: 0.56, blue: 0.76),
                Color(red: 0.94, green: 0.38, blue: 0.66)
            ]
        case (.rosePink, 2):
            colors = [
                Color(red: 1.00, green: 0.42, blue: 0.46),
                Color(red: 0.92, green: 0.24, blue: 0.36)
            ]
        case (.rosePink, _):
            colors = [
                Color(red: 0.92, green: 0.48, blue: 0.86),
                Color(red: 0.80, green: 0.32, blue: 0.74)
            ]

        // Amber Gold family
        case (.amberGold, 1):
            colors = [
                Color(red: 1.00, green: 0.92, blue: 0.46),
                Color(red: 0.96, green: 0.78, blue: 0.20)
            ]
        case (.amberGold, 2):
            colors = [
                Color(red: 1.00, green: 0.70, blue: 0.24),
                Color(red: 0.96, green: 0.52, blue: 0.12)
            ]
        case (.amberGold, _):
            colors = [
                Color(red: 1.00, green: 0.86, blue: 0.58),
                Color(red: 0.96, green: 0.70, blue: 0.34)
            ]
        }

        let ordered = clamped == 2 ? Array(colors.reversed()) : colors
        return RingColorPalette(
            gradientColors: ordered,
            primaryColor: ordered[0],
            weeklyTintColor: ordered.count > 1 ? ordered[1] : ordered[0],
            isLightTrack: self == .pearlWhite,
            styleVariant: clamped
        )
    }
}

enum QuotaAlertWindow: String, Hashable, Sendable {
    case fiveHour
    case weekly
}

struct QuotaAlertKey: Hashable, Sendable {
    let providerID: String
    let window: QuotaAlertWindow
}

struct QuotaWindowData: Equatable, Sendable {
    let label: String
    let remainingPercent: Double
    let resetDate: Date?
    let resetText: String?

    init(label: String, remainingPercent: Double, resetDate: Date?, resetText: String?) {
        self.label = label
        self.remainingPercent = min(100.0, max(0.0, remainingPercent.isFinite ? remainingPercent : 0.0))
        self.resetDate = resetDate
        self.resetText = resetText
    }

    var clampedFraction: Double {
        min(1.0, max(0.0, remainingPercent / 100.0))
    }

    var percentText: String {
        "\(Int(min(100, max(0, remainingPercent)).rounded()))%"
    }
}

enum ProviderStatus: Equatable, Sendable {
    case idle
    case loading
    case ready
    case notConfigured(String)
    case error(String)

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

struct ProviderQuotaSnapshot: Identifiable, Equatable, Sendable {
    let id: String
    let kind: BuiltInProviderKind
    let name: String
    let shortCode: String
    let glyph: String
    let themeColor: BrandThemeColor
    let status: ProviderStatus

    let fiveHour: QuotaWindowData?
    let weekly: QuotaWindowData?
    let extraNote: String?
    let planName: String?
    let accountLabel: String?
    let accountAlias: String?
    let fetchedAt: Date
    let rawDebug: String?
    let isRateLimited: Bool
    let isStale: Bool

    init(
        id: String,
        kind: BuiltInProviderKind,
        name: String,
        shortCode: String,
        glyph: String,
        themeColor: BrandThemeColor,
        status: ProviderStatus,
        fiveHour: QuotaWindowData?,
        weekly: QuotaWindowData?,
        extraNote: String?,
        planName: String?,
        accountLabel: String?,
        accountAlias: String? = nil,
        fetchedAt: Date,
        rawDebug: String?,
        isRateLimited: Bool,
        isStale: Bool
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.shortCode = shortCode
        self.glyph = glyph
        self.themeColor = themeColor
        self.status = status
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.extraNote = extraNote
        self.planName = planName
        self.accountLabel = accountLabel
        self.accountAlias = accountAlias
        self.fetchedAt = fetchedAt
        self.rawDebug = rawDebug
        self.isRateLimited = isRateLimited
        self.isStale = isStale
    }

    var displayName: String {
        let alias = (accountAlias ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return alias.isEmpty ? name : "\(name) · \(alias)"
    }

    var displayAccountHint: String? {
        let alias = (accountAlias ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let label = (accountLabel ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !label.isEmpty && label.lowercased() != alias.lowercased() {
            return label
        }
        return nil
    }

    var headlinePercent: Double {
        let raw = fiveHour?.remainingPercent ?? weekly?.remainingPercent ?? 0
        return min(100, max(0, raw))
    }

    var minimumRemainingPercent: Double? {
        let vals = [fiveHour?.remainingPercent, weekly?.remainingPercent].compactMap { $0 }
        return vals.min().map { min(100, max(0, $0)) }
    }

    var isLowQuotaAlert: Bool {
        guard status.isReady, let minVal = minimumRemainingPercent else { return false }
        return minVal < 15.0
    }
}

struct ProviderConfig: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var kind: BuiltInProviderKind
    var name: String
    var shortCode: String
    var glyph: String
    var themeColor: BrandThemeColor
    var isEnabled: Bool
    var showInRings: Bool
    var refreshSeconds: Int
    /// Stored at runtime in memory and persisted exclusively inside `0600` CredentialVault (never plaintext UserDefaults!).
    var manualToken: String
    var customCommand: String
    /// Optional nickname for distinguishing multiple accounts of the same platform (e.g. "主力", "团队", "小号").
    var accountAlias: String
    /// Optional isolated CLI config directory (CLAUDE_CONFIG_DIR / CODEX_HOME / XDG_DATA_HOME). Empty = default global CLI path.
    var configDir: String
    /// Optional account identifier: Codex `ChatGPT-Account-Id` (for manual token) or Antigravity bound Google email.
    var accountID: String

    init(
        id: String,
        kind: BuiltInProviderKind,
        name: String,
        shortCode: String,
        glyph: String,
        themeColor: BrandThemeColor,
        isEnabled: Bool,
        showInRings: Bool,
        refreshSeconds: Int,
        manualToken: String,
        customCommand: String,
        accountAlias: String = "",
        configDir: String = "",
        accountID: String = ""
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.shortCode = shortCode
        self.glyph = glyph
        self.themeColor = themeColor
        self.isEnabled = isEnabled
        self.showInRings = showInRings
        self.refreshSeconds = refreshSeconds
        self.manualToken = manualToken
        self.customCommand = customCommand
        self.accountAlias = accountAlias
        self.configDir = configDir
        self.accountID = accountID
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, name, shortCode, glyph, themeColor
        case isEnabled, showInRings, refreshSeconds, manualToken, customCommand
        case accountAlias, configDir, accountID
    }

    /// Forward-compatible decoder so future schema additions never break persisted user configs.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.kind = try c.decodeIfPresent(BuiltInProviderKind.self, forKey: .kind) ?? .custom
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? self.id
        self.shortCode = try c.decodeIfPresent(String.self, forKey: .shortCode) ?? String(self.name.prefix(3)).uppercased()
        self.glyph = try c.decodeIfPresent(String.self, forKey: .glyph) ?? String(self.name.prefix(1)).uppercased()
        self.themeColor = try c.decodeIfPresent(BrandThemeColor.self, forKey: .themeColor) ?? .auroraCyan
        self.isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.showInRings = try c.decodeIfPresent(Bool.self, forKey: .showInRings) ?? true
        self.refreshSeconds = max(15, try c.decodeIfPresent(Int.self, forKey: .refreshSeconds) ?? 120)
        self.manualToken = try c.decodeIfPresent(String.self, forKey: .manualToken) ?? ""
        self.customCommand = try c.decodeIfPresent(String.self, forKey: .customCommand) ?? ""
        self.accountAlias = try c.decodeIfPresent(String.self, forKey: .accountAlias) ?? ""
        self.configDir = try c.decodeIfPresent(String.self, forKey: .configDir) ?? ""
        self.accountID = try c.decodeIfPresent(String.self, forKey: .accountID) ?? ""
    }

    var displayTitle: String {
        let alias = accountAlias.trimmingCharacters(in: .whitespacesAndNewlines)
        return alias.isEmpty ? name : "\(name) · \(alias)"
    }

    /// Exact absolute path with leading `~` expanded and trailing `/` stripped (matches Claude Code literal SHA-256 Keychain hashing).
    var normalizedConfigDir: String {
        Self.normalizeDirectoryPath(configDir)
    }

    var usesIsolatedConfigDir: Bool {
        !normalizedConfigDir.isEmpty
    }

    static func normalizeDirectoryPath(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed == "~" {
            trimmed = FileManager.default.homeDirectoryForCurrentUser.path
        } else if trimmed.hasPrefix("~/") {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            trimmed = home + String(trimmed.dropFirst(1))
        }
        while trimmed.count > 1 && trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    static func suggestedProfileDir(kind: BuiltInProviderKind, accountSlug: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let safeSlug = accountSlug
            .lowercased()
            .filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        let folder: String
        switch kind {
        case .claude: folder = "claude-\(safeSlug.isEmpty ? "extra" : safeSlug)"
        case .codex: folder = "codex-\(safeSlug.isEmpty ? "extra" : safeSlug)"
        case .opencodeGo: folder = "opencode-\(safeSlug.isEmpty ? "extra" : safeSlug)"
        default: folder = "profile-\(safeSlug.isEmpty ? "extra" : safeSlug)"
        }
        return "\(home)/.lumaquota/profiles/\(folder)"
    }

    func strippingSecretsForDefaults() -> ProviderConfig {
        var copy = self
        copy.manualToken = ""
        return copy
    }

    static let defaultProviders: [ProviderConfig] = [
        ProviderConfig(
            id: "antigravity",
            kind: .antigravity,
            name: "Antigravity",
            shortCode: "AGY",
            glyph: "✦",
            themeColor: .auroraCyan,
            isEnabled: true,
            showInRings: true,
            refreshSeconds: 30,
            manualToken: "",
            customCommand: ""
        ),
        ProviderConfig(
            id: "claude",
            kind: .claude,
            name: "Claude",
            shortCode: "CLD",
            glyph: "✳",
            themeColor: .terracottaOrange,
            isEnabled: true,
            showInRings: true,
            refreshSeconds: 180,
            manualToken: "",
            customCommand: ""
        ),
        ProviderConfig(
            id: "codex",
            kind: .codex,
            name: "GPT / Codex",
            shortCode: "GPT",
            glyph: "G",
            themeColor: .pearlWhite,
            isEnabled: true,
            showInRings: true,
            refreshSeconds: 180,
            manualToken: "",
            customCommand: ""
        ),
        ProviderConfig(
            id: "opencode-go",
            kind: .opencodeGo,
            name: "OpenCode Go",
            shortCode: "OCG",
            glyph: "O",
            themeColor: .electricIndigo,
            isEnabled: true,
            showInRings: true,
            refreshSeconds: 120,
            manualToken: "",
            customCommand: ""
        )
    ]
}

enum ResetTimeFormatter {
    static func format(date: Date?, rawText: String?, compact: Bool = true, now: Date = Date()) -> String? {
        if let date {
            let delta = date.timeIntervalSince(now)
            if delta <= 0 { return "即将重置" }
            let totalMins = Int(delta / 60)
            let days = totalMins / (60 * 24)
            let hours = (totalMins % (60 * 24)) / 60
            let mins = totalMins % 60
            if compact {
                if days >= 1 { return "\(days)d\(hours)h" }
                if hours >= 1 { return "\(hours)h\(mins)m" }
                if mins >= 1 { return "\(mins)m" }
                return "<1m"
            } else {
                if days >= 1 { return "\(days)天\(hours)时后重置" }
                if hours >= 1 { return "\(hours)时\(mins)分后重置" }
                if mins >= 1 { return "\(mins)分后重置" }
                return "不到1分重置"
            }
        }
        if let rawText, !rawText.isEmpty { return rawText }
        return nil
    }

    static func parseISO8601(_ str: String?) -> Date? {
        guard let str else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: trimmed) { return d }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        if let d = f2.date(from: trimmed) { return d }
        return nil
    }
}
