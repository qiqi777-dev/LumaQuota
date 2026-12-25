import Foundation

actor ClaudeKeychainDenialCache {
    static let shared = ClaudeKeychainDenialCache()
    private var isDenied = false

    func shouldSkipKeychain(forceRefresh: Bool) -> Bool {
        if forceRefresh {
            isDenied = false
            return false
        }
        return isDenied
    }

    func markDenied() {
        isDenied = true
    }

    func clearDenied() {
        isDenied = false
    }
}

struct ClaudeProvider: QuotaProvider {
    func fetch(config: ProviderConfig, forceRefresh: Bool = false) async -> ProviderQuotaSnapshot {
        let resolved = await resolveAccessToken(manualToken: config.manualToken, forceRefresh: forceRefresh)
        let token: String
        switch resolved {
        case .token(let t):
            token = t
        case .keychainDenied:
            return ProviderUtilities.makeSnapshot(
                config: config,
                status: .notConfigured("需要钥匙串授权读取 Claude 凭证，或可在设置中手动填入 Token")
            )
        case .missing:
            return ProviderUtilities.makeSnapshot(
                config: config,
                status: .notConfigured("未检测到 Claude Code 登录凭证，可点“终端登录 Claude”或填入 Token")
            )
        }

        guard let url = URL(string: "https://api.anthropic.com/api/oauth/usage") else {
            return ProviderUtilities.makeSnapshot(config: config, status: .error("无效接口地址"))
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("claude-code/2.1.0", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, resp) = try await ProviderUtilities.performRequest(req, timeout: 15)
            let raw = String(data: data, encoding: .utf8) ?? ""
            guard let http = resp as? HTTPURLResponse else {
                return ProviderUtilities.makeSnapshot(config: config, status: .error("网络响应异常"))
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                return ProviderUtilities.makeSnapshot(config: config, status: .notConfigured("Claude Token 已过期，请重新登录 Claude Code"), rawDebug: raw)
            }
            if http.statusCode == 429 {
                return ProviderUtilities.makeSnapshot(
                    config: config,
                    status: .error("触发 Claude 接口频率限制（429），已自动降低刷新频率"),
                    rawDebug: raw,
                    isRateLimited: true
                )
            }
            guard (200..<300).contains(http.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return ProviderUtilities.makeSnapshot(config: config, status: .error("Claude 接口返回 HTTP \(http.statusCode)"), rawDebug: raw)
            }

            return Self.parseUsageJSON(json, raw: raw, config: config)
        } catch {
            return ProviderUtilities.makeSnapshot(config: config, status: .error(error.localizedDescription))
        }
    }

    static func parseUsageJSON(_ json: [String: Any], raw: String = "", config: ProviderConfig) -> ProviderQuotaSnapshot {
        let fiveHour = parseWindow(json["five_hour"] as? [String: Any], label: "5h")
        let weekly = parseWindow(json["seven_day"] as? [String: Any], label: "周")

        var extras: [String] = []
        if let sonnet = parseWindow(json["seven_day_sonnet"] as? [String: Any], label: "Sonnet") {
            extras.append("Sonnet 剩余 \(sonnet.percentText)")
        }
        if let opus = parseWindow(json["seven_day_opus"] as? [String: Any], label: "Opus") {
            extras.append("Opus 剩余 \(opus.percentText)")
        }

        guard fiveHour != nil || weekly != nil else {
            return ProviderUtilities.makeSnapshot(config: config, status: .error("未解析到 Claude 额度字段"), rawDebug: raw)
        }

        return ProviderUtilities.makeSnapshot(
            config: config,
            status: .ready,
            fiveHour: fiveHour,
            weekly: weekly,
            extraNote: extras.isEmpty ? nil : extras.joined(separator: " · "),
            planName: "Claude",
            rawDebug: raw
        )
    }

    static func parseWindow(_ obj: [String: Any]?, label: String) -> QuotaWindowData? {
        guard let obj, let usedPct = ProviderUtilities.numberValue(obj["utilization"]) else { return nil }
        let remaining = max(0, min(100, 100.0 - usedPct))
        let resetRaw = obj["resets_at"] as? String
        return QuotaWindowData(
            label: label,
            remainingPercent: remaining,
            resetDate: ResetTimeFormatter.parseISO8601(resetRaw),
            resetText: resetRaw
        )
    }

    private enum TokenLookup {
        case token(String)
        case keychainDenied
        case missing
    }

    private func resolveAccessToken(manualToken: String, forceRefresh: Bool) async -> TokenLookup {
        let manual = ProviderUtilities.cleanManualToken(manualToken)
        if !manual.isEmpty { return .token(manual) }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let credPath = "\(home)/.claude/.credentials.json"
        var expiredFileToken: String? = nil

        if let data = try? Data(contentsOf: URL(fileURLWithPath: credPath)),
           let extracted = Self.extractOAuthToken(from: data) {
            if !extracted.isExpired {
                return .token(extracted.token)
            }
            expiredFileToken = extracted.token
        }

        // Only query macOS Keychain when ~/.claude exists (and skip if user previously denied until manual forceRefresh)
        if FileManager.default.fileExists(atPath: "\(home)/.claude") {
            if await ClaudeKeychainDenialCache.shared.shouldSkipKeychain(forceRefresh: forceRefresh) {
                return expiredFileToken.map { .token($0) } ?? .keychainDenied
            }
            switch await ProviderUtilities.readKeychainSecretAsync(service: "Claude Code-credentials") {
            case .found(let secret):
                await ClaudeKeychainDenialCache.shared.clearDenied()
                if let data = secret.data(using: .utf8),
                   let extracted = Self.extractOAuthToken(from: data) {
                    return .token(extracted.token)
                }
            case .denied:
                await ClaudeKeychainDenialCache.shared.markDenied()
                return expiredFileToken.map { .token($0) } ?? .keychainDenied
            case .notFound:
                break
            }
        }

        if let expiredFileToken {
            return .token(expiredFileToken)
        }
        return .missing
    }

    static func extractOAuthToken(from data: Data, now: Date = Date()) -> (token: String, isExpired: Bool)? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let oauth = json["claudeAiOauth"] as? [String: Any],
           let tok = oauth["accessToken"] as? String, !tok.isEmpty {
            let expired = isTokenExpired(oauth["expiresAt"], now: now)
            return (tok, expired)
        }
        if let tok = (json["accessToken"] as? String) ?? (json["access_token"] as? String), !tok.isEmpty {
            let expired = isTokenExpired(json["expiresAt"] ?? json["expires_at"], now: now)
            return (tok, expired)
        }
        return nil
    }

    private static func isTokenExpired(_ raw: Any?, now: Date) -> Bool {
        guard let num = ProviderUtilities.numberValue(raw) else { return false }
        let expDate = num > 1_000_000_000_000 ? Date(timeIntervalSince1970: num / 1000.0) : Date(timeIntervalSince1970: num)
        return expDate <= now
    }
}
