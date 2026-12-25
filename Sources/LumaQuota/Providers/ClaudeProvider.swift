import Foundation

actor ClaudeKeychainDenialCache {
    static let shared = ClaudeKeychainDenialCache()
    private var deniedServices: Set<String> = []

    func shouldSkipKeychain(service: String, forceRefresh: Bool) -> Bool {
        if forceRefresh {
            deniedServices.remove(service)
            return false
        }
        return deniedServices.contains(service)
    }

    func markDenied(service: String) {
        deniedServices.insert(service)
    }

    func clearDenied(service: String) {
        deniedServices.remove(service)
    }
}

struct ClaudeProvider: QuotaProvider {
    struct ExtractedCredentials: Equatable, Sendable {
        let token: String
        let isExpired: Bool
        let email: String?
        let subscriptionType: String?
    }

    /// Computes Claude Code's exact macOS Keychain service name for a custom `CLAUDE_CONFIG_DIR`:
    /// `Claude Code-credentials-<first 8 hex chars of SHA-256(exact path)>`.
    static func keychainServiceName(forConfigDir exactPath: String) -> String {
        let hash8 = ProviderUtilities.sha256HexPrefix(exactPath, length: 8)
        return "Claude Code-credentials-\(hash8)"
    }

    func fetch(config: ProviderConfig, forceRefresh: Bool = false) async -> ProviderQuotaSnapshot {
        let resolved = await resolveAccessToken(config: config, forceRefresh: forceRefresh)
        let creds: ExtractedCredentials
        switch resolved {
        case .credentials(let c):
            creds = c
        case .keychainDenied:
            return ProviderUtilities.makeSnapshot(
                config: config,
                status: .notConfigured("需要钥匙串授权读取 Claude 凭证，或可在设置中手动填入 Token")
            )
        case .missing:
            let hint = config.usesIsolatedConfigDir
                ? "该独立目录尚未登录 Claude（请点击设置中的“终端登录此账号”或填入 Token）"
                : "未检测到 Claude Code 登录凭证，可点“终端登录 Claude”或填入 Token"
            return ProviderUtilities.makeSnapshot(
                config: config,
                status: .notConfigured(hint)
            )
        }

        guard let url = URL(string: "https://api.anthropic.com/api/oauth/usage") else {
            return ProviderUtilities.makeSnapshot(config: config, status: .error("无效接口地址"))
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(creds.token)", forHTTPHeaderField: "Authorization")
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
                return ProviderUtilities.makeSnapshot(
                    config: config,
                    status: .notConfigured("Claude Token 已过期，请重新登录此账号"),
                    accountLabel: creds.email,
                    rawDebug: raw
                )
            }
            if http.statusCode == 429 {
                return ProviderUtilities.makeSnapshot(
                    config: config,
                    status: .error("触发 Claude 接口频率限制（429），已自动降低刷新频率"),
                    accountLabel: creds.email,
                    rawDebug: raw,
                    isRateLimited: true
                )
            }
            guard (200..<300).contains(http.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return ProviderUtilities.makeSnapshot(config: config, status: .error("Claude 接口返回 HTTP \(http.statusCode)"), rawDebug: raw)
            }

            let planLabel: String = {
                if let sub = creds.subscriptionType, !sub.isEmpty {
                    let clean = sub.replacingOccurrences(of: "_", with: " ").capitalized
                    return clean.lowercased().hasPrefix("claude") ? clean : "Claude \(clean)"
                }
                return "Claude"
            }()

            return Self.parseUsageJSON(
                json,
                raw: raw,
                config: config,
                planName: planLabel,
                accountLabel: creds.email
            )
        } catch {
            return ProviderUtilities.makeSnapshot(config: config, status: .error(error.localizedDescription))
        }
    }

    static func parseUsageJSON(
        _ json: [String: Any],
        raw: String = "",
        config: ProviderConfig,
        planName: String = "Claude",
        accountLabel: String? = nil
    ) -> ProviderQuotaSnapshot {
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
            planName: planName,
            accountLabel: accountLabel,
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
        case credentials(ExtractedCredentials)
        case keychainDenied
        case missing
    }

    private func resolveAccessToken(config: ProviderConfig, forceRefresh: Bool) async -> TokenLookup {
        let rawManual = config.manualToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawManual.isEmpty {
            // Support pasting either a raw access token OR full `.credentials.json` content
            if rawManual.hasPrefix("{"), let data = rawManual.data(using: .utf8),
               let parsed = Self.extractOAuthCredentials(from: data) {
                return .credentials(parsed)
            }
            let manual = ProviderUtilities.cleanManualToken(rawManual)
            if !manual.isEmpty {
                return .credentials(ExtractedCredentials(token: manual, isExpired: false, email: nil, subscriptionType: nil))
            }
        }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let isCustomDir = config.usesIsolatedConfigDir
        let configDir = isCustomDir ? config.normalizedConfigDir : "\(home)/.claude"
        let credPath = "\(configDir)/.credentials.json"
        var expiredFileCreds: ExtractedCredentials? = nil

        if let data = try? Data(contentsOf: URL(fileURLWithPath: credPath)),
           let extracted = Self.extractOAuthCredentials(from: data) {
            if !extracted.isExpired {
                return .credentials(extracted)
            }
            expiredFileCreds = extracted
        }

        // Only query macOS Keychain when target config dir exists; isolate Keychain service strictly per configDir!
        if FileManager.default.fileExists(atPath: configDir) {
            let serviceCandidates: [String] = isCustomDir
                ? [Self.keychainServiceName(forConfigDir: configDir)]
                : ["Claude Code-credentials", Self.keychainServiceName(forConfigDir: configDir)]

            var sawDenied = false
            for service in serviceCandidates {
                if await ClaudeKeychainDenialCache.shared.shouldSkipKeychain(service: service, forceRefresh: forceRefresh) {
                    sawDenied = true
                    continue
                }
                switch await ProviderUtilities.readKeychainSecretAsync(service: service) {
                case .found(let secret):
                    await ClaudeKeychainDenialCache.shared.clearDenied(service: service)
                    if let data = secret.data(using: .utf8),
                       let extracted = Self.extractOAuthCredentials(from: data) {
                        return .credentials(extracted)
                    }
                case .denied:
                    await ClaudeKeychainDenialCache.shared.markDenied(service: service)
                    sawDenied = true
                case .notFound:
                    break
                }
            }

            if sawDenied {
                return expiredFileCreds.map { .credentials($0) } ?? .keychainDenied
            }
        }

        if let expiredFileCreds {
            return .credentials(expiredFileCreds)
        }
        return .missing
    }

    static func extractOAuthToken(from data: Data, now: Date = Date()) -> (token: String, isExpired: Bool)? {
        guard let c = extractOAuthCredentials(from: data, now: now) else { return nil }
        return (c.token, c.isExpired)
    }

    static func extractOAuthCredentials(from data: Data, now: Date = Date()) -> ExtractedCredentials? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let oauth = json["claudeAiOauth"] as? [String: Any],
           let tok = oauth["accessToken"] as? String, !tok.isEmpty {
            let expired = isTokenExpired(oauth["expiresAt"], now: now)
            let email = (oauth["email"] as? String) ?? (json["email"] as? String)
            let sub = oauth["subscriptionType"] as? String
            return ExtractedCredentials(token: tok, isExpired: expired, email: email, subscriptionType: sub)
        }
        if let tok = (json["accessToken"] as? String) ?? (json["access_token"] as? String), !tok.isEmpty {
            let expired = isTokenExpired(json["expiresAt"] ?? json["expires_at"], now: now)
            let email = json["email"] as? String
            let sub = json["subscriptionType"] as? String
            return ExtractedCredentials(token: tok, isExpired: expired, email: email, subscriptionType: sub)
        }
        return nil
    }

    private static func isTokenExpired(_ raw: Any?, now: Date) -> Bool {
        guard let num = ProviderUtilities.numberValue(raw) else { return false }
        let expDate = num > 1_000_000_000_000 ? Date(timeIntervalSince1970: num / 1000.0) : Date(timeIntervalSince1970: num)
        return expDate <= now
    }
}
