import Foundation

struct CodexProvider: QuotaProvider {
    private static let maxTailReadBytes = 256 * 1024
    private static let maxRecentSessionFiles = 5
    private static let maxLocalSessionAge: TimeInterval = 24 * 3600

    func fetch(config: ProviderConfig, forceRefresh: Bool = false) async -> ProviderQuotaSnapshot {
        // 1. Try OAuth token from manual setting or ~/.codex/auth.json
        if let auth = resolveCodexAuth(manualToken: config.manualToken) {
            let outcome = await fetchFromWhamUsage(auth: auth, config: config)
            switch outcome {
            case .snapshot(let snap):
                return snap
            case .networkFailed(let errSnap):
                // Only fall back to fresh local session telemetry on transport error — NEVER mask 401 or 429!
                if let local = await parseLatestSessionRateLimitsAsync(config: config) {
                    return local
                }
                return errSnap
            }
        }

        // 2. No OAuth token found: try fresh local ~/.codex/sessions JSONL rate_limits
        if let local = await parseLatestSessionRateLimitsAsync(config: config) {
            return local
        }

        return ProviderUtilities.makeSnapshot(
            config: config,
            status: .notConfigured("未检测到 Codex 登录凭证（~/.codex/auth.json），可点“终端登录 Codex / GPT”或填入 Token")
        )
    }

    private struct CodexAuth {
        let accessToken: String
        let accountID: String?
    }

    private enum FetchOutcome {
        case snapshot(ProviderQuotaSnapshot)
        case networkFailed(ProviderQuotaSnapshot)
    }

    private func resolveCodexAuth(manualToken: String) -> CodexAuth? {
        let manual = ProviderUtilities.cleanManualToken(manualToken)
        if !manual.isEmpty {
            return CodexAuth(accessToken: manual, accountID: nil)
        }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let authPath = "\(home)/.codex/auth.json"
        if let data = try? Data(contentsOf: URL(fileURLWithPath: authPath)),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let tokens = json["tokens"] as? [String: Any],
               let tok = tokens["access_token"] as? String, !tok.isEmpty {
                return CodexAuth(accessToken: tok, accountID: tokens["account_id"] as? String)
            }
            if let tok = json["access_token"] as? String, !tok.isEmpty {
                return CodexAuth(accessToken: tok, accountID: json["account_id"] as? String)
            }
        }
        return nil
    }

    private func fetchFromWhamUsage(auth: CodexAuth, config: ProviderConfig) async -> FetchOutcome {
        guard let url = URL(string: "https://chatgpt.com/backend-api/wham/usage") else {
            return .snapshot(ProviderUtilities.makeSnapshot(config: config, status: .error("无效接口地址")))
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(auth.accessToken)", forHTTPHeaderField: "Authorization")
        if let acc = auth.accountID, !acc.isEmpty {
            req.setValue(acc, forHTTPHeaderField: "ChatGPT-Account-Id")
        }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("codex-cli", forHTTPHeaderField: "User-Agent")

        do {
            let (data, resp) = try await ProviderUtilities.performRequest(req, timeout: 15)
            let raw = String(data: data, encoding: .utf8) ?? ""
            guard let http = resp as? HTTPURLResponse else {
                return .networkFailed(ProviderUtilities.makeSnapshot(config: config, status: .error("网络响应异常")))
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                return .snapshot(ProviderUtilities.makeSnapshot(config: config, status: .notConfigured("Codex Token 已过期，请重新运行 codex login"), rawDebug: raw))
            }
            if http.statusCode == 429 {
                return .snapshot(ProviderUtilities.makeSnapshot(
                    config: config,
                    status: .error("触发 OpenAI 频率限制（429），已自动退避"),
                    rawDebug: raw,
                    isRateLimited: true
                ))
            }
            guard (200..<300).contains(http.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return .snapshot(ProviderUtilities.makeSnapshot(config: config, status: .error("Codex 接口返回 HTTP \(http.statusCode)"), rawDebug: raw))
            }

            return .snapshot(Self.parseWhamJSON(json, raw: raw, config: config))
        } catch {
            return .networkFailed(ProviderUtilities.makeSnapshot(config: config, status: .error(error.localizedDescription)))
        }
    }

    static func parseWhamJSON(_ json: [String: Any], raw: String = "", config: ProviderConfig, now: Date = Date()) -> ProviderQuotaSnapshot {
        let rateLimit = (json["rate_limit"] as? [String: Any]) ?? json
        let primary = parseCodexWindow(rateLimit["primary_window"] as? [String: Any], defaultLabel: "5h", anchorDate: now)
        let secondary = parseCodexWindow(rateLimit["secondary_window"] as? [String: Any], defaultLabel: "周", anchorDate: now)
        let plan = (json["plan_type"] as? String)?.capitalized

        var extraNote: String? = nil
        if let credits = json["credits"] as? [String: Any],
           let bal = ProviderUtilities.numberValue(credits["balance"]) {
            extraNote = String(format: "Credits: $%.2f", bal)
        }

        guard primary != nil || secondary != nil else {
            return ProviderUtilities.makeSnapshot(config: config, status: .error("未解析到 Codex 窗口数据"), rawDebug: raw)
        }

        return ProviderUtilities.makeSnapshot(
            config: config,
            status: .ready,
            fiveHour: primary,
            weekly: secondary,
            extraNote: extraNote,
            planName: plan.map { "ChatGPT \($0)" } ?? "Codex",
            rawDebug: raw
        )
    }

    static func parseCodexWindow(_ dict: [String: Any]?, defaultLabel: String, anchorDate: Date = Date()) -> QuotaWindowData? {
        guard let dict, let used = ProviderUtilities.numberValue(dict["used_percent"]) else { return nil }
        let remaining = max(0, min(100, 100.0 - used))
        var resetDate: Date? = nil
        if let epoch = ProviderUtilities.numberValue(dict["reset_at"] ?? dict["resets_at"]) {
            resetDate = epoch > 1_000_000_000_000 ? Date(timeIntervalSince1970: epoch / 1000.0) : Date(timeIntervalSince1970: epoch)
        } else if let iso = (dict["reset_at"] as? String) ?? (dict["resets_at"] as? String) {
            resetDate = ResetTimeFormatter.parseISO8601(iso)
        } else if let afterSec = ProviderUtilities.numberValue(dict["reset_after_seconds"]) {
            resetDate = anchorDate.addingTimeInterval(afterSec)
        }
        return QuotaWindowData(label: defaultLabel, remainingPercent: remaining, resetDate: resetDate, resetText: nil)
    }

    private func parseLatestSessionRateLimitsAsync(config: ProviderConfig) async -> ProviderQuotaSnapshot? {
        await Task.detached(priority: .utility) {
            Self.parseLatestSessionRateLimitsSync(config: config)
        }.value
    }

    private static func parseLatestSessionRateLimitsSync(config: ProviderConfig, now: Date = Date()) -> ProviderQuotaSnapshot? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let sessionsDir = URL(fileURLWithPath: "\(home)/.codex/sessions", isDirectory: true)
        guard FileManager.default.fileExists(atPath: sessionsDir.path) else { return nil }

        guard let enumerator = FileManager.default.enumerator(
            at: sessionsDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }

        var recentFiles: [(URL, Date)] = []
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            if let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
               let mod = vals.contentModificationDate,
               now.timeIntervalSince(mod) <= maxLocalSessionAge {
                recentFiles.append((url, mod))
            }
        }

        recentFiles.sort { $0.1 > $1.1 }

        for (url, modDate) in recentFiles.prefix(maxRecentSessionFiles) {
            guard let tailText = readFileTail(url: url, maxBytes: maxTailReadBytes) else { continue }
            if let snap = parseSessionTail(tailText, modDate: modDate, config: config, now: now) {
                return snap
            }
        }
        return nil
    }

    static func parseSessionTail(_ content: String, modDate: Date, config: ProviderConfig, now: Date = Date()) -> ProviderQuotaSnapshot? {
        for line in content.components(separatedBy: .newlines).reversed() where line.contains("rate_limits") {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let payload = (obj["payload"] as? [String: Any]) ?? obj as [String: Any]?,
                  let rl = payload["rate_limits"] as? [String: Any] else { continue }

            let eventTimestamp = ResetTimeFormatter.parseISO8601(obj["timestamp"] as? String)
                ?? ResetTimeFormatter.parseISO8601(payload["timestamp"] as? String)
                ?? modDate

            var primary = parseCodexWindow(rl["primary"] as? [String: Any], defaultLabel: "5h", anchorDate: eventTimestamp)
            var secondary = parseCodexWindow(rl["secondary"] as? [String: Any], defaultLabel: "周", anchorDate: eventTimestamp)

            // Reject stale windows whose reset time already passed!
            if let pReset = primary?.resetDate, pReset <= now { primary = nil }
            if let sReset = secondary?.resetDate, sReset <= now { secondary = nil }

            if primary != nil || secondary != nil {
                return ProviderUtilities.makeSnapshot(
                    config: config,
                    status: .ready,
                    fiveHour: primary,
                    weekly: secondary,
                    extraNote: "来自本地 Codex 会话遥测",
                    planName: "Codex Local"
                )
            }
        }
        return nil
    }

    static func readFileTail(url: URL, maxBytes: Int) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let endOffset = try? handle.seekToEnd() else { return nil }
        let startOffset = endOffset > UInt64(maxBytes) ? (endOffset - UInt64(maxBytes)) : 0
        try? handle.seek(toOffset: startOffset)
        guard let data = try? handle.readToEnd() else { return nil }

        // If we sought mid-file, skip the partial first line (which may split a multi-byte UTF-8 sequence!) (R2-BUG-04)
        let slice: Data
        if startOffset > 0, let nlIdx = data.firstIndex(of: 0x0A) {
            let nextIdx = data.index(after: nlIdx)
            slice = nextIdx < data.endIndex ? data[nextIdx...] : Data()
        } else {
            slice = data
        }
        return String(decoding: slice, as: UTF8.self)
    }
}
