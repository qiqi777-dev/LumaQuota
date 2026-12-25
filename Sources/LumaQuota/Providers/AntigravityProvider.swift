import Foundation

struct AntigravityProvider: QuotaProvider {
    func fetch(config: ProviderConfig, forceRefresh: Bool = false) async -> ProviderQuotaSnapshot {
        guard let agyPath = ProviderUtilities.findBinary("agy") else {
            return ProviderUtilities.makeSnapshot(
                config: config,
                status: .notConfigured("未检测到 agy CLI（~/.local/bin/agy）")
            )
        }

        do {
            let res = try await ProviderUtilities.runProcess(executable: agyPath, arguments: ["usage", "--json"], timeout: 15)
            let combined = [res.stdout, res.stderr]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")

            if res.timedOut {
                return ProviderUtilities.makeSnapshot(config: config, status: .error("agy usage 查询超时"), rawDebug: combined)
            }

            // Parse valid JSON FIRST before applying stderr/stdout login keyword heuristics
            if res.exitCode == 0, let parsed = Self.parseAgyJSON(res.stdout, config: config) {
                return parsed
            }

            let lower = combined.lowercased()
            if lower.contains("please sign in") || lower.contains("not signed in") || lower.contains("agy login") || lower.contains("unauthenticated") {
                return ProviderUtilities.makeSnapshot(
                    config: config,
                    status: .notConfigured("尚未登录 agy（请点设置中的“终端登录 agy”或运行 agy login）"),
                    rawDebug: combined
                )
            }

            return ProviderUtilities.makeSnapshot(
                config: config,
                status: .error(combined.isEmpty ? "agy usage 返回异常 (\(res.exitCode))" : String(combined.prefix(120))),
                rawDebug: combined
            )
        } catch {
            return ProviderUtilities.makeSnapshot(config: config, status: .error(error.localizedDescription))
        }
    }

    static func parseAgyJSON(_ raw: String, config: ProviderConfig) -> ProviderQuotaSnapshot? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        if let status = root["status"] as? String, status.uppercased() != "SUCCESS" {
            return nil
        }

        let command = root["command"] as? [String: Any]
        let dataObj = (command?["data"] as? [String: Any]) ?? root

        let planName = extractString(in: [dataObj, command ?? [:], root], keys: ["plan", "plan_name", "planName", "tier", "tier_name"])
        let account = extractString(in: [dataObj, command ?? [:], root], keys: ["email", "user_email", "account_email", "account", "user"])
        let creditsNote = extractCredits(in: [dataObj, command ?? [:], root])

        let groups = (dataObj["groups"] as? [[String: Any]]) ?? []
        guard !groups.isEmpty else { return nil }

        let primaryGroup = groups.first { g in
            let name = (g["name"] as? String ?? "").lowercased()
            let is3p = name.contains("claude") || name.contains("gpt") || name.contains("third")
            return !is3p && name.contains("gemini")
        } ?? groups.first!

        var fiveHour: QuotaWindowData?
        var weekly: QuotaWindowData?

        let buckets = (primaryGroup["buckets"] as? [[String: Any]]) ?? (primaryGroup["limits"] as? [[String: Any]]) ?? []
        for bucket in buckets {
            guard let pct = extractRemainingPercent(from: bucket) else { continue }
            // Check window explicitly first, then combine all descriptor fields (avoids `??` short-circuiting on UUID id!)
            let windowTag = (bucket["window"] as? String ?? "").lowercased()
            let combinedTag = [bucket["window"], bucket["name"], bucket["id"]]
                .compactMap { $0 as? String }
                .joined(separator: " ")
                .lowercased()
            let descriptor = windowTag.isEmpty ? combinedTag : "\(windowTag) \(combinedTag)"

            let resetRaw = (bucket["reset_time"] as? String) ?? (bucket["resets_at"] as? String) ?? (bucket["reset_at"] as? String)
            let resetDate = ResetTimeFormatter.parseISO8601(resetRaw)

            if descriptor.contains("5h") || descriptor.contains("five") || descriptor.contains("5-hour") || descriptor.contains("session") {
                fiveHour = QuotaWindowData(label: "5h", remainingPercent: pct, resetDate: resetDate, resetText: resetRaw)
            } else if descriptor.contains("week") || descriptor.contains("7d") || descriptor.contains("seven") {
                weekly = QuotaWindowData(label: "周", remainingPercent: pct, resetDate: resetDate, resetText: resetRaw)
            } else if fiveHour == nil {
                fiveHour = QuotaWindowData(label: "5h", remainingPercent: pct, resetDate: resetDate, resetText: resetRaw)
            } else if weekly == nil {
                weekly = QuotaWindowData(label: "周", remainingPercent: pct, resetDate: resetDate, resetText: resetRaw)
            }
        }

        guard fiveHour != nil || weekly != nil else { return nil }

        return ProviderUtilities.makeSnapshot(
            config: config,
            status: .ready,
            fiveHour: fiveHour,
            weekly: weekly,
            extraNote: creditsNote,
            planName: planName,
            accountLabel: account,
            rawDebug: trimmed
        )
    }

    static func extractRemainingPercent(from dict: [String: Any]) -> Double? {
        for k in ["remaining_fraction", "remainingFraction", "fraction_remaining"] {
            if let f = ProviderUtilities.numberValue(dict[k]) {
                // Explicit fraction fields represent 0...1 (even slight float overshoot like 1.02 clamps to 100%, never drops to 1%!)
                let pct = f <= 1.5 ? f * 100.0 : f
                return min(100.0, max(0.0, pct))
            }
        }
        for k in ["remaining_percent", "remainingPercent", "remaining_percentage", "remaining_pct", "percent_remaining"] {
            if let p = ProviderUtilities.numberValue(dict[k]) {
                return min(100.0, max(0.0, p))
            }
        }
        for k in ["used_fraction", "usedFraction"] {
            if let f = ProviderUtilities.numberValue(dict[k]) {
                let used = f <= 1.5 ? f * 100.0 : f
                return min(100.0, max(0.0, 100.0 - used))
            }
        }
        for k in ["used_percent", "usedPercent", "utilization"] {
            if let u = ProviderUtilities.numberValue(dict[k]) {
                // Treat utilization as 0...100 percentage directly (avoids misreading 1% used as 100% used)
                return min(100.0, max(0.0, 100.0 - u))
            }
        }
        return nil
    }

    private static func extractString(in dicts: [[String: Any]], keys: [String]) -> String? {
        for d in dicts {
            for k in keys {
                if let s = d[k] as? String, !s.trimmingCharacters(in: .whitespaces).isEmpty {
                    return s
                }
                if let sub = d[k] as? [String: Any] {
                    if let s = (sub["name"] as? String) ?? (sub["display_name"] as? String) ?? (sub["email"] as? String), !s.isEmpty {
                        return s
                    }
                }
            }
        }
        return nil
    }

    private static func extractCredits(in dicts: [[String: Any]]) -> String? {
        for d in dicts {
            for k in ["ai_credits", "aiCredits", "credits"] {
                if let sub = d[k] as? [String: Any],
                   let bal = ProviderUtilities.numberValue(sub["remaining"] ?? sub["balance"] ?? sub["available"]) {
                    return "AI Credits: \(Int(bal))"
                }
                if let num = ProviderUtilities.numberValue(d[k]) {
                    return "AI Credits: \(Int(num))"
                }
            }
        }
        return nil
    }
}
