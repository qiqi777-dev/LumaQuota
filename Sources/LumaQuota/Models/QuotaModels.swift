import Foundation
import SwiftUI

enum BuiltInProviderKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case antigravity
    case claude
    case codex
    case opencodeGo
    case custom

    var id: String { rawValue }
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
    let fetchedAt: Date
    let rawDebug: String?
    let isRateLimited: Bool
    let isStale: Bool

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
        customCommand: String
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
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, name, shortCode, glyph, themeColor
        case isEnabled, showInRings, refreshSeconds, manualToken, customCommand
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
