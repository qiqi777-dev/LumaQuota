import Foundation

struct OpenCodeGoProvider: QuotaProvider {
    func fetch(config: ProviderConfig, forceRefresh: Bool = false) async -> ProviderQuotaSnapshot {
        guard let apiKey = Self.resolveAPIKey(config: config) else {
            let hint = config.usesIsolatedConfigDir
                ? "该独立目录未检测到 OpenCode Go 凭证，可填入 API Key 或执行登录"
                : "未配置 OpenCode Go API Key（oc_sk_...），可在设置中填写"
            return ProviderUtilities.makeSnapshot(
                config: config,
                status: .notConfigured(hint)
            )
        }

        guard let url = URL(string: "https://opencode.ai/zen/go/v1/usage") else {
            return ProviderUtilities.makeSnapshot(config: config, status: .error("无效接口地址"))
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, resp) = try await ProviderUtilities.performRequest(req, timeout: 15)
            let raw = String(data: data, encoding: .utf8) ?? ""
            guard let http = resp as? HTTPURLResponse else {
                return ProviderUtilities.makeSnapshot(config: config, status: .error("网络响应异常"))
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                return ProviderUtilities.makeSnapshot(config: config, status: .notConfigured("OpenCode Go API Key 无效或已失效"), rawDebug: raw)
            }
            if http.statusCode == 429 {
                return ProviderUtilities.makeSnapshot(
                    config: config,
                    status: .error("触发 OpenCode 接口频率限制（429），已自动退避"),
                    rawDebug: raw,
                    isRateLimited: true
                )
            }
            guard (200..<300).contains(http.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return ProviderUtilities.makeSnapshot(config: config, status: .error("OpenCode Go 接口返回 HTTP \(http.statusCode)"), rawDebug: raw)
            }

            return Self.parseUsageJSON(json, raw: raw, config: config)
        } catch {
            return ProviderUtilities.makeSnapshot(config: config, status: .error(error.localizedDescription))
        }
    }

    static func parseUsageJSON(_ json: [String: Any], raw: String = "", config: ProviderConfig) -> ProviderQuotaSnapshot {
        let usage = (json["usage"] as? [String: Any]) ?? json
        let rolling = parseOpenCodeWindow(usage["rolling"] as? [String: Any], label: "5h")
        let weekly = parseOpenCodeWindow(usage["weekly"] as? [String: Any], label: "周")
        let monthly = parseOpenCodeWindow(usage["monthly"] as? [String: Any], label: "月")

        guard rolling != nil || weekly != nil || monthly != nil else {
            return ProviderUtilities.makeSnapshot(config: config, status: .error("未解析到 OpenCode Go 额度字段"), rawDebug: raw)
        }

        // Never duplicate monthly into BOTH fiveHour and weekly!
        let primaryWindow: QuotaWindowData?
        let secondaryWindow: QuotaWindowData?
        let extraNote: String?

        if rolling != nil || weekly != nil {
            primaryWindow = rolling
            secondaryWindow = weekly
            extraNote = monthly.map { "月度剩余 \($0.percentText)" }
        } else {
            primaryWindow = monthly
            secondaryWindow = nil
            extraNote = nil
        }

        return ProviderUtilities.makeSnapshot(
            config: config,
            status: .ready,
            fiveHour: primaryWindow,
            weekly: secondaryWindow,
            extraNote: extraNote,
            planName: "OpenCode Go",
            rawDebug: raw
        )
    }

    static func parseOpenCodeWindow(_ dict: [String: Any]?, label: String) -> QuotaWindowData? {
        guard let dict else { return nil }
        let remaining: Double?
        if let rem = ProviderUtilities.numberValue(dict["remainingPercent"] ?? dict["remaining_percent"]) {
            remaining = max(0, min(100, rem))
        } else if let used = ProviderUtilities.numberValue(dict["percent"] ?? dict["usedPercent"] ?? dict["used_percent"]) {
            remaining = max(0, min(100, 100.0 - used))
        } else {
            remaining = nil
        }
        guard let rem = remaining else { return nil }
        let resetRaw = (dict["resetsAt"] as? String) ?? (dict["resets_at"] as? String)
        return QuotaWindowData(
            label: label,
            remainingPercent: rem,
            resetDate: ResetTimeFormatter.parseISO8601(resetRaw),
            resetText: resetRaw
        )
    }

    static func resolveAPIKey(config: ProviderConfig) -> String? {
        let manual = ProviderUtilities.cleanManualToken(config.manualToken)
        if !manual.isEmpty { return manual }

        if config.usesIsolatedConfigDir {
            let dir = config.normalizedConfigDir
            let isolatedCandidates = [
                "\(dir)/opencode/auth.json",
                "\(dir)/auth.json",
                "\(dir)/opencode.json"
            ]
            for path in isolatedCandidates {
                guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                if let key = Self.findOpenCodeKey(in: json, insideOpenCodeScope: false) {
                    return key
                }
            }
            // Isolated account MUST NOT fall back to global env/default auth.json!
            return nil
        }

        if let envKey = ProcessInfo.processInfo.environment["OPENCODE_API_KEY"], !envKey.isEmpty {
            return envKey
        }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/share/opencode/auth.json",
            "\(home)/.config/opencode/auth.json",
            "\(home)/.config/opencode/opencode.json"
        ]
        for path in candidates {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            if let key = Self.findOpenCodeKey(in: json, insideOpenCodeScope: false) {
                return key
            }
        }
        return nil
    }

    /// Safely extracts an OpenCode key without stealing unrelated providers' keys (`sk-ant-...`, `sk-proj-...`).
    /// Accepts `oc_` prefixed keys anywhere, or generic `apiKey`/`key`/`token` ONLY inside an `opencode` / `opencode-go` / `zen` subtree.
    static func findOpenCodeKey(in dict: [String: Any], insideOpenCodeScope: Bool) -> String? {
        // 1. Check explicit OpenCode subtrees first (including provider.opencode.options.apiKey!)
        let openCodeBranches = ["opencode-go", "opencode", "zen"]
        for branch in openCodeBranches {
            if let s = dict[branch] as? String, !s.isEmpty {
                return s
            }
            if let sub = dict[branch] as? [String: Any],
               let found = findOpenCodeKey(in: sub, insideOpenCodeScope: true) {
                return found
            }
        }

        // 2. Traverse nested `provider` / `providers` / `options` containers
        for container in ["provider", "providers", "options"] {
            if let sub = dict[container] as? [String: Any],
               let found = findOpenCodeKey(in: sub, insideOpenCodeScope: insideOpenCodeScope) {
                return found
            }
        }

        // 3. Check key fields in current dictionary
        for keyField in ["apiKey", "api_key", "key", "token"] {
            if let s = dict[keyField] as? String {
                let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.hasPrefix("oc_") {
                    return trimmed
                }
                if insideOpenCodeScope && trimmed.count >= 12 {
                    return trimmed
                }
            }
        }

        return nil
    }
}

struct CustomCommandProvider: QuotaProvider {
    func fetch(config: ProviderConfig, forceRefresh: Bool = false) async -> ProviderQuotaSnapshot {
        let cmd = config.customCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else {
            return ProviderUtilities.makeSnapshot(
                config: config,
                status: .notConfigured("请在设置中填写输出 JSON 的自定义命令")
            )
        }

        do {
            let res = try await ProviderUtilities.runProcess(executable: "/bin/zsh", arguments: ["-lc", cmd], timeout: 12)
            if res.timedOut {
                return ProviderUtilities.makeSnapshot(config: config, status: .error("自定义脚本执行超时（12s）"))
            }
            let out = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            guard res.exitCode == 0,
                  let data = out.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                let err = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return ProviderUtilities.makeSnapshot(
                    config: config,
                    status: .error(err.isEmpty ? "自定义命令未返回合法 JSON" : String(err.prefix(120))),
                    rawDebug: out + "\n" + err
                )
            }

            return Self.parseCustomJSON(json, raw: out, config: config)
        } catch {
            return ProviderUtilities.makeSnapshot(config: config, status: .error(error.localizedDescription))
        }
    }

    static func parseCustomJSON(_ json: [String: Any], raw: String = "", config: ProviderConfig) -> ProviderQuotaSnapshot {
        let fhPct: Double? = ProviderUtilities.numberValue(json["fiveHourRemaining"] ?? json["5h"] ?? json["remaining"])
            ?? ProviderUtilities.numberValue(json["fiveHourUsed"] ?? json["5hUsed"]).map { max(0, 100 - $0) }
        let wkPct: Double? = ProviderUtilities.numberValue(json["weeklyRemaining"] ?? json["weekly"] ?? json["7d"])
            ?? ProviderUtilities.numberValue(json["weeklyUsed"] ?? json["7dUsed"]).map { max(0, 100 - $0) }

        let fhReset = (json["fiveHourReset"] as? String) ?? (json["5hReset"] as? String)
        let wkReset = (json["weeklyReset"] as? String) ?? (json["7dReset"] as? String)

        let fh = fhPct.map { QuotaWindowData(label: "5h", remainingPercent: min(100, max(0, $0)), resetDate: ResetTimeFormatter.parseISO8601(fhReset), resetText: fhReset) }
        let wk = wkPct.map { QuotaWindowData(label: "周", remainingPercent: min(100, max(0, $0)), resetDate: ResetTimeFormatter.parseISO8601(wkReset), resetText: wkReset) }

        guard fh != nil || wk != nil else {
            return ProviderUtilities.makeSnapshot(config: config, status: .error("JSON 需包含 5h 或 weekly 数值字段"), rawDebug: raw)
        }

        return ProviderUtilities.makeSnapshot(
            config: config,
            status: .ready,
            fiveHour: fh,
            weekly: wk,
            extraNote: json["note"] as? String,
            planName: (json["plan"] as? String) ?? (json["subtitle"] as? String),
            rawDebug: raw
        )
    }
}
