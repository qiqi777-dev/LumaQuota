import AppKit
import Darwin
import Foundation

// Automated Zero-Dependency Regression Suite for LumaQuota (compiles directly against Sources/LumaQuota)
@main
struct LumaQuotaRegressionRunner {
    static var passed = 0
    static var failed = 0

    static func check(_ condition: Bool, _ name: String) {
        if condition {
            passed += 1
            print("  [PASS] \(name)")
        } else {
            failed += 1
            fputs("  [FAIL] \(name)\n", stderr)
            if ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] != nil {
                print("::error::[FAIL] \(name)")
            }
        }
    }

    static func main() async {
        print("Running LumaQuota Automated Regression Suite...")

        testAntigravityParsing()
        testClaudeParsing()
        testCodexParsing()
        testOpenCodeKeyAndParsing()
        testCustomCommandParsing()
        testMultiAccountAndResolution()
        testSettingsCompatibility()
        testScreenGeometry()
        testCredentialVaultPermissions()
        await testProcessPipeDeadlockAndOrphanReaping()
        await testURLSessionNoFDLeak()

        print("\nSummary: \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }

    static func testAntigravityParsing() {
        print("\n-- AntigravityProvider --")
        let cfg = ProviderConfig.defaultProviders[0]

        // 1. UUID id with window field should NOT swap weekly & 5h (BUG-10.1)
        let uuidJSON = """
        {
          "status": "SUCCESS",
          "command": {
            "data": {
              "groups": [{
                "name": "Gemini Models",
                "buckets": [
                  {"id": "uuid-1111", "window": "weekly", "remaining_fraction": 0.83, "reset_time": "2026-12-29T06:41:02Z"},
                  {"id": "uuid-2222", "window": "5h", "remaining_fraction": 0.56, "reset_time": "2026-12-25T11:09:37Z"}
                ]
              }]
            }
          }
        }
        """
        let snap = AntigravityProvider.parseAgyJSON(uuidJSON, config: cfg)
        check(snap?.status.isReady == true, "Parses valid agy JSON with UUID bucket IDs")
        check(abs((snap?.fiveHour?.remainingPercent ?? -1) - 56.0) < 0.01, "5h mapped to 56% despite weekly coming first")
        check(abs((snap?.weekly?.remainingPercent ?? -1) - 83.0) < 0.01, "weekly mapped to 83% despite UUID id")

        // 2. Overshoot fraction 1.02 clamps to 100%, negative clamps to 0%, utilization=1 means 99% remaining (BUG-10.2)
        check(AntigravityProvider.extractRemainingPercent(from: ["remaining_fraction": 1.02]) == 100.0, "remaining_fraction 1.02 -> 100%")
        check(AntigravityProvider.extractRemainingPercent(from: ["remaining_fraction": -0.05]) == 0.0, "remaining_fraction -0.05 -> 0%")
        check(AntigravityProvider.extractRemainingPercent(from: ["utilization": 1]) == 99.0, "utilization 1 -> 99% remaining")

        // 3. Non-SUCCESS status rejected (BUG-10.3)
        let errJSON = #"{"status": "ERROR", "groups": [{"name": "Gemini", "buckets": [{"id": "5h", "remaining_percent": 50}]}]}"#
        check(AntigravityProvider.parseAgyJSON(errJSON, config: cfg) == nil, "Rejects status != SUCCESS")

        // 4. Nested user.email extraction for multi-account Antigravity binding
        let userEmailJSON = """
        {"status":"SUCCESS","command":{"data":{"user":{"email":"nested@example.com"},"groups":[{"name":"Gemini","buckets":[{"window":"5h","remaining_fraction":0.75}]}]}}}
        """
        let userSnap = AntigravityProvider.parseAgyJSON(userEmailJSON, config: cfg)
        check(userSnap?.accountLabel == "nested@example.com", "Extracts nested user.email in Antigravity JSON")

        // 5. JSON integer 1 (100% full) and 0 (0% exhausted) MUST NOT be misclassified as Bool by Foundation NSNumber bridging!
        let fullAndZeroJSON = """
        {"status":"SUCCESS","command":{"data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","window":"weekly","remaining_fraction":0},{"id":"gemini-5h","window":"5h","remaining_fraction":1}]}]}}}
        """
        let fullSnap = AntigravityProvider.parseAgyJSON(fullAndZeroJSON, config: cfg)
        check(fullSnap?.fiveHour?.remainingPercent == 100.0, "JSON integer remaining_fraction: 1 parses cleanly as 100% (not Bool)")
        check(fullSnap?.weekly?.remainingPercent == 0.0, "JSON integer remaining_fraction: 0 parses cleanly as 0% (not Bool)")
    }

    static func testClaudeParsing() {
        print("\n-- ClaudeProvider --")
        let cfg = ProviderConfig.defaultProviders[1]
        let json: [String: Any] = [
            "five_hour": ["utilization": 38.0, "resets_at": "2026-12-25T12:00:00Z"],
            "seven_day": ["utilization": 16.0, "resets_at": "2026-12-30T00:00:00Z"],
            "seven_day_sonnet": ["utilization": 8.0]
        ]
        let snap = ClaudeProvider.parseUsageJSON(json, config: cfg)
        check(abs((snap.fiveHour?.remainingPercent ?? -1) - 62.0) < 0.01, "Claude 5h 38% used -> 62% remaining")
        check(abs((snap.weekly?.remainingPercent ?? -1) - 84.0) < 0.01, "Claude weekly 16% used -> 84% remaining")
        check(snap.extraNote?.contains("Sonnet") == true, "Claude includes Sonnet extra note")

        let pastMs = (Date().timeIntervalSince1970 - 3600) * 1000
        let expData = try! JSONSerialization.data(withJSONObject: ["claudeAiOauth": ["accessToken": "tok123", "expiresAt": pastMs]])
        let extracted = ClaudeProvider.extractOAuthToken(from: expData)
        check(extracted?.isExpired == true, "Detects expired Claude file OAuth token")
        check(ProviderUtilities.cleanManualToken("  \"Bearer abc_123\" ") == "abc_123", "Strips Bearer prefix & quotes cleanly")

        // Reject JSON booleans as numeric values (R2-BUG-03)
        let boolJSON = try! JSONSerialization.jsonObject(with: #"{"utilization": false}"#.data(using: .utf8)!) as! [String: Any]
        check(ProviderUtilities.numberValue(boolJSON["utilization"]) == nil, "Rejects JSON false (__NSCFBoolean) in numberValue")
        check(ProviderUtilities.numberValue(true) == nil && ProviderUtilities.numberValue(false) == nil, "Rejects Swift Bool true/false in numberValue")
        check(ClaudeProvider.parseWindow(boolJSON, label: "5h") == nil, "Claude parseWindow rejects boolean utilization")
    }

    static func testCodexParsing() {
        print("\n-- CodexProvider --")
        let cfg = ProviderConfig.defaultProviders[2]

        // ISO8601 reset_at support (BUG-07.3)
        let w = CodexProvider.parseCodexWindow(["used_percent": 40, "reset_at": "2026-12-26T00:00:00Z"], defaultLabel: "5h")
        check(w?.remainingPercent == 60.0 && w?.resetDate != nil, "Codex window parses ISO8601 reset_at")

        // Stale session tail rejected when reset already passed (BUG-07.2)
        let staleLine = #"{"timestamp":"2026-12-01T00:00:00Z","payload":{"rate_limits":{"primary":{"used_percent":90,"reset_after_seconds":3600}}}}"#
        let staleSnap = CodexProvider.parseSessionTail(staleLine, modDate: Date(timeIntervalSinceNow: -864000), config: cfg)
        check(staleSnap == nil, "Rejects stale local Codex session whose reset_after_seconds already elapsed")

        // Fresh session tail accepted with anchorDate = event timestamp
        let recentDate = Date().addingTimeInterval(-600)
        let iso = ISO8601DateFormatter().string(from: recentDate)
        let freshLine = "{\"timestamp\":\"\(iso)\",\"payload\":{\"rate_limits\":{\"primary\":{\"used_percent\":25,\"reset_after_seconds\":7200}}}}"
        let freshSnap = CodexProvider.parseSessionTail(freshLine, modDate: recentDate, config: cfg)
        check(freshSnap?.status.isReady == true && freshSnap?.fiveHour?.remainingPercent == 75.0, "Parses fresh local Codex session anchored to event timestamp")

        // >256KB file with multi-byte Chinese UTF-8 characters split across 256KB seek boundary (R2-BUG-04)
        let tmpDir = FileManager.default.temporaryDirectory
        let utf8File = tmpDir.appendingPathComponent("lumaquota_utf8_\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: utf8File) }
        var allOK = true
        for pad in 0..<3 {
            let prefix = String(repeating: "a", count: pad) + String(repeating: "中文测试数据行\n", count: 16000) + freshLine + "\n"
            try? prefix.write(to: utf8File, atomically: true, encoding: .utf8)
            let tail = CodexProvider.readFileTail(url: utf8File, maxBytes: 262_144)
            let parsed = tail.flatMap { CodexProvider.parseSessionTail($0, modDate: recentDate, config: cfg) }
            if parsed?.fiveHour?.remainingPercent != 75.0 { allOK = false }
        }
        check(allOK, "Reads >256KB Chinese UTF-8 JSONL tail cleanly across all 3 byte-alignment offsets (R2-BUG-04)")
    }

    static func testOpenCodeKeyAndParsing() {
        print("\n-- OpenCodeGoProvider --")
        let cfg = ProviderConfig.defaultProviders[3]

        // Must NOT steal Anthropic / OpenAI keys (BUG-09.1)
        let foreignAuth: [String: Any] = ["anthropic": ["api_key": "sk-" + "ant-fake-unit-test-only"], "api_key": "sk-" + "proj-fake-unit-test-only"]
        check(OpenCodeGoProvider.findOpenCodeKey(in: foreignAuth, insideOpenCodeScope: false) == nil, "Does NOT steal non-oc_ third-party API keys")

        // Must read nested provider.opencode.options.apiKey (BUG-09.1)
        let nestedConfig: [String: Any] = ["provider": ["opencode": ["options": ["apiKey": "oc_sk_" + "unit_test_fixture"]]]]
        check(OpenCodeGoProvider.findOpenCodeKey(in: nestedConfig, insideOpenCodeScope: false) == "oc_sk_" + "unit_test_fixture", "Reads nested provider.opencode.options.apiKey")

        // Monthly-only must NOT duplicate into weekly (BUG-09.2)
        let monthlyOnly: [String: Any] = ["usage": ["monthly": ["remainingPercent": 115.0]]]
        let snap = OpenCodeGoProvider.parseUsageJSON(monthlyOnly, config: cfg)
        check(snap.fiveHour?.remainingPercent == 100.0, "Clamps remainingPercent > 100 to 100%")
        check(snap.weekly == nil, "Monthly-only response does NOT duplicate monthly into weekly")
    }

    static func testCustomCommandParsing() {
        print("\n-- CustomCommandProvider --")
        let cfg = ProviderConfig(id: "c1", kind: .custom, name: "Custom", shortCode: "CST", glyph: "C", themeColor: .emeraldGreen, isEnabled: true, showInRings: true, refreshSeconds: 60, manualToken: "", customCommand: "")
        let snap = CustomCommandProvider.parseCustomJSON(["5h": 150, "weekly": -12], config: cfg)
        check(snap.fiveHour?.remainingPercent == 100.0 && snap.weekly?.remainingPercent == 0.0, "Clamps out-of-range custom JSON values to 0...100")
    }

    static func testMultiAccountAndResolution() {
        print("\n-- Multi-Account Isolation, Ring Variants & Resolution Scaling --")

        // 1. Directory normalization strips trailing slash & expands ~ (exact match for Claude Code SHA-256 Keychain hashing)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        check(ProviderConfig.normalizeDirectoryPath("~/.claude-work/") == "\(home)/.claude-work", "Normalizes ~ and strips trailing slash for CLAUDE_CONFIG_DIR")
        check(ProviderConfig.normalizeDirectoryPath("  /tmp/test-dir/// ") == "/tmp/test-dir", "Strips multiple trailing slashes & whitespace")

        // 2. Claude Keychain SHA-256 8-hex suffix matches exact literal path
        let svc = ClaudeProvider.keychainServiceName(forConfigDir: "/Users/demo/.claude-work")
        let expectedPrefix = "Claude Code-credentials-"
        check(svc.hasPrefix(expectedPrefix) && svc.count == expectedPrefix.count + 8, "Claude isolated Keychain service has exact 8-hex SHA-256 suffix (\(svc))")
        let svcDifferent = ClaudeProvider.keychainServiceName(forConfigDir: "/Users/demo/.claude-personal")
        check(svc != svcDifferent, "Distinct CLAUDE_CONFIG_DIR paths produce distinct Keychain services")

        // 3. Codex auth.json paste + JWT id_token email & chatgpt_account_id extraction
        let jwtHeader = Data(#"{"alg":"none"}"#.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        let jwtPayloadStr = #"{"email":"team@example.com","https://api.openai.com/auth":{"chatgpt_account_id":"acct_jwt_999"}}"#
        let jwtPayload = Data(jwtPayloadStr.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let fakeJWT = "\(jwtHeader).\(jwtPayload).sig"
        let authJSON = #"{"tokens":{"access_token":"tok_codex_1","email":"   ","id_token":"\#(fakeJWT)"}}"#
        let codexManualCfg = ProviderConfig(
            id: "codex-2", kind: .codex, name: "GPT / Codex", shortCode: "GPT", glyph: "G",
            themeColor: .pearlWhite, isEnabled: true, showInRings: true, refreshSeconds: 180,
            manualToken: authJSON, customCommand: "", accountAlias: "团队"
        )
        let parsedCodex = CodexProvider.resolveCodexAuth(config: codexManualCfg)
        check(parsedCodex?.accessToken == "tok_codex_1", "Parses access_token from pasted auth.json")
        check(parsedCodex?.accountID == "acct_jwt_999", "Extracts chatgpt_account_id from id_token JWT claims")
        check(parsedCodex?.email == "team@example.com", "Extracts account email from id_token JWT claims")

        // Explicit accountID preserved when raw manual token is provided
        let codexRawCfg = ProviderConfig(
            id: "codex-3", kind: .codex, name: "GPT / Codex", shortCode: "GPT", glyph: "G",
            themeColor: .pearlWhite, isEnabled: true, showInRings: true, refreshSeconds: 180,
            manualToken: "Bearer raw_tok_abc", customCommand: "", accountAlias: "小号", configDir: "", accountID: "acct_explicit_42"
        )
        let parsedRaw = CodexProvider.resolveCodexAuth(config: codexRawCfg)
        check(parsedRaw?.accessToken == "raw_tok_abc" && parsedRaw?.accountID == "acct_explicit_42", "Preserves explicit ChatGPT-Account-Id with manual token")

        // 4. OpenCode Go isolated configDir reads ONLY isolated directory and never leaks global auth
        let tmpProfile = FileManager.default.temporaryDirectory.appendingPathComponent("lumaquota_oc_\(UUID().uuidString)")
        let ocDir = tmpProfile.appendingPathComponent("opencode")
        try? FileManager.default.createDirectory(at: ocDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpProfile) }
        try? #"{"opencode-go":"oc_sk_isolated_test_key"}"#.write(to: ocDir.appendingPathComponent("auth.json"), atomically: true, encoding: .utf8)
        let ocIsoCfg = ProviderConfig(
            id: "oc-2", kind: .opencodeGo, name: "OpenCode Go", shortCode: "OCG", glyph: "O",
            themeColor: .electricIndigo, isEnabled: true, showInRings: true, refreshSeconds: 120,
            manualToken: "", customCommand: "", accountAlias: "副号", configDir: tmpProfile.path
        )
        check(OpenCodeGoProvider.resolveAPIKey(config: ocIsoCfg) == "oc_sk_isolated_test_key", "OpenCode Go reads isolated XDG_DATA_HOME/opencode/auth.json")
        let ocEmptyIsoCfg = ProviderConfig(
            id: "oc-3", kind: .opencodeGo, name: "OpenCode Go", shortCode: "OCG", glyph: "O",
            themeColor: .electricIndigo, isEnabled: true, showInRings: true, refreshSeconds: 120,
            manualToken: "", customCommand: "", accountAlias: "空目录", configDir: "/tmp/nonexistent_lumaquota_dir_xyz"
        )
        check(OpenCodeGoProvider.resolveAPIKey(config: ocEmptyIsoCfg) == nil, "OpenCode Go isolated dir NEVER leaks global API key when missing")

        // 5. Same-platform subtle ring variants (0 = classic pure, 1..3 = distinct same-family variants)
        let p0 = BrandThemeColor.terracottaOrange.variantPalette(variantIndex: 0)
        let p1 = BrandThemeColor.terracottaOrange.variantPalette(variantIndex: 1)
        let p2 = BrandThemeColor.terracottaOrange.variantPalette(variantIndex: 2)
        let p3 = BrandThemeColor.terracottaOrange.variantPalette(variantIndex: 3)
        check(p0.styleVariant == 0 && p0.gradientColors == BrandThemeColor.terracottaOrange.gradientColors, "Variant 0 preserves exact classic brand palette")
        check(p1.styleVariant == 1 && p2.styleVariant == 2 && p3.styleVariant == 3, "Variants 1..3 expose distinct styleVariant indices")
        check(p0.primaryColor != p1.primaryColor && p1.primaryColor != p2.primaryColor, "Sibling variants use distinct harmonious brand hues")

        // 6. Resolution / DPI adaptive scaling
        check(QuotaStore.recommendedAutoScale(logicalSize: CGSize(width: 1512, height: 982), backingScale: 2.0) == 1.0, "Retina MacBook keeps crisp 1.0x auto scale")
        check(QuotaStore.recommendedAutoScale(logicalSize: CGSize(width: 1920, height: 1080), backingScale: 1.0) == 1.06, "1x 1080p display gets crisp 1.06x CJK legibility boost")
        check(QuotaStore.recommendedAutoScale(logicalSize: CGSize(width: 2560, height: 1440), backingScale: 2.0) == 1.10, "Large 1440p logical display gets 1.10x auto scale")
        check(QuotaStore.recommendedAutoScale(logicalSize: CGSize(width: 3840, height: 2160), backingScale: 1.0) == 1.18, "Large 4K logical display gets 1.18x auto scale")

        // 7. Forward-compatible decoding for legacy LumaQuotaSettings without uiScaleMode/orbCenterDisplayMode/accountAlias
        let legacySettingsJSON = #"{"maxConcentricRings":3,"providers":[{"id":"claude","kind":"claude","name":"Claude"}]}"#.data(using: .utf8)!
        let decodedSettings = try? JSONDecoder().decode(LumaQuotaSettings.self, from: legacySettingsJSON)
        check(
            decodedSettings?.uiScaleMode == .auto
                && decodedSettings?.orbCenterDisplayMode == .lowestQuota
                && decodedSettings?.providers.first?.accountAlias == "",
            "Legacy settings JSON decodes cleanly with default uiScaleMode, orbCenterDisplayMode & accountAlias"
        )
    }

    static func testSettingsCompatibility() {
        print("\n-- Settings Forward Compatibility & Alert Keys --")
        // Minimal JSON missing newer fields must still decode cleanly (BUG-16.3)
        let minimalProviderJSON = #"{"id":"custom-old","name":"OldTool"}"#.data(using: .utf8)!
        let decodedProvider = try? JSONDecoder().decode(ProviderConfig.self, from: minimalProviderJSON)
        check(decodedProvider?.id == "custom-old" && decodedProvider?.isEnabled == true, "Forward-compatible ProviderConfig decoding")

        let k1 = QuotaAlertKey(providerID: "claude", window: .fiveHour)
        let k2 = QuotaAlertKey(providerID: "claude", window: .weekly)
        check(k1 != k2, "Alert keys distinguish 5h vs weekly independently (BUG-06.3)")

        // Weekly alert triggers <= 20%, stays dismissed across transient errors & +/-1% jitter, re-arms on genuine recovery
        let cfg = ProviderConfig.defaultProviders[0]
        let lowWeeklySnap = ProviderUtilities.makeSnapshot(
            config: cfg,
            status: .ready,
            fiveHour: QuotaWindowData(label: "5h", remainingPercent: 85, resetDate: nil, resetText: nil),
            weekly: QuotaWindowData(label: "周", remainingPercent: 18, resetDate: nil, resetText: nil)
        )
        let t1 = QuotaStore.computeAlertTransition(
            monitoredSnapshots: [lowWeeklySnap],
            quotaAlertEnabled: true,
            fiveHourThreshold: 0,
            weeklyThreshold: 20,
            previousAcknowledged: []
        )
        let wkKey = QuotaAlertKey(providerID: cfg.id, window: .weekly)
        check(t1.unacknowledged == [wkKey], "Weekly 18% <= 20% triggers unacknowledged weekly alert")

        // After user clicks to acknowledge, repeated poll at 18% MUST NOT re-trigger
        let ackSet: Set<QuotaAlertKey> = [wkKey]
        let t2 = QuotaStore.computeAlertTransition(
            monitoredSnapshots: [lowWeeklySnap],
            quotaAlertEnabled: true,
            fiveHourThreshold: 0,
            weeklyThreshold: 20,
            previousAcknowledged: ackSet
        )
        check(t2.unacknowledged.isEmpty && t2.acknowledged == ackSet, "Dismissed weekly alert stays silent on subsequent low polls")

        // Transient .loading or 20.8% boundary jitter MUST NOT wipe dismissal
        let loadingSnap = ProviderUtilities.makeSnapshot(config: cfg, status: .loading)
        let t3 = QuotaStore.computeAlertTransition(
            monitoredSnapshots: [loadingSnap],
            quotaAlertEnabled: true,
            fiveHourThreshold: 0,
            weeklyThreshold: 20,
            previousAcknowledged: ackSet
        )
        check(t3.acknowledged == ackSet && t3.unacknowledged.isEmpty, "Transient .loading preserves weekly alert dismissal")

        let jitterSnap = ProviderUtilities.makeSnapshot(
            config: cfg,
            status: .ready,
            fiveHour: QuotaWindowData(label: "5h", remainingPercent: 85, resetDate: nil, resetText: nil),
            weekly: QuotaWindowData(label: "周", remainingPercent: 20.8, resetDate: nil, resetText: nil)
        )
        let t4 = QuotaStore.computeAlertTransition(
            monitoredSnapshots: [jitterSnap],
            quotaAlertEnabled: true,
            fiveHourThreshold: 0,
            weeklyThreshold: 20,
            previousAcknowledged: ackSet
        )
        check(t4.acknowledged == ackSet && t4.unacknowledged.isEmpty, "Small boundary jitter (20.8%) within 2% hysteresis preserves dismissal")

        // Genuine recovery (100% reset) re-arms cleanly
        let recoveredSnap = ProviderUtilities.makeSnapshot(
            config: cfg,
            status: .ready,
            fiveHour: QuotaWindowData(label: "5h", remainingPercent: 100, resetDate: nil, resetText: nil),
            weekly: QuotaWindowData(label: "周", remainingPercent: 100, resetDate: nil, resetText: nil)
        )
        let t5 = QuotaStore.computeAlertTransition(
            monitoredSnapshots: [recoveredSnap],
            quotaAlertEnabled: true,
            fiveHourThreshold: 0,
            weeklyThreshold: 20,
            previousAcknowledged: ackSet
        )
        check(t5.acknowledged.isEmpty && t5.unacknowledged.isEmpty, "Genuine weekly recovery to 100% re-arms alert for next cycle")
    }

    static func testScreenGeometry() {
        print("\n-- Multi-Screen Nearest Distance --")
        let primary = NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let secondary = NSRect(x: 1920, y: 0, width: 1440, height: 900)
        let slightlyPastSecondaryRight = NSPoint(x: 3390, y: 500)
        let dPrimary = FloatingQuotaController.squaredDistance(from: slightlyPastSecondaryRight, to: primary)
        let dSecondary = FloatingQuotaController.squaredDistance(from: slightlyPastSecondaryRight, to: secondary)
        check(dSecondary < dPrimary, "Secondary display wins when dragged past its outer edge (BUG-08.2)")
    }

    static func testCredentialVaultPermissions() {
        print("\n-- CredentialVault Atomic 0600 Storage --")
        let existing = CredentialVault.loadAll()
        var temp = existing
        temp["__qa_test_key__"] = "secret_value_123"
        CredentialVault.saveAll(temp)

        let loaded = CredentialVault.loadAll()
        check(loaded["__qa_test_key__"] == "secret_value_123", "CredentialVault roundtrip save/load")

        let fileURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("LumaQuota/credentials.json")
        var st = stat()
        let statOK = stat(fileURL.path, &st) == 0
        let mode = st.st_mode & 0o777
        check(statOK && mode == 0o600, "CredentialVault file mode is strict 0600 (actual: \(String(mode, radix: 8)))")

        // Restore original vault state cleanly
        CredentialVault.saveAll(existing)
    }

    static func testProcessPipeDeadlockAndOrphanReaping() async {
        print("\n-- ProviderUtilities.runProcess (BUG-02) --")
        // Warm up /usr/bin/python3 shim once on fresh CI VMs so cold dyld cache load doesn't skew pipe timing
        _ = try? await ProviderUtilities.runProcess(executable: "/usr/bin/python3", arguments: ["-c", "pass"], timeout: 5.0)

        // 1. 85KB stderr + stdout concurrently (previously deadlocked for full timeout!)
        let start = Date()
        let res = try? await ProviderUtilities.runProcess(
            executable: "/usr/bin/python3",
            arguments: ["-c", "import sys; sys.stderr.write('E'*85000); sys.stderr.flush(); print('{\"5h\": 77}')"],
            timeout: 4.0
        )
        let elapsed = Date().timeIntervalSince(start)
        check(res?.exitCode == 0 && res?.timedOut == false && elapsed < 2.8, "85KB stderr + stdout finishes without 64KB pipe deadlock (\(String(format: "%.2fs", elapsed)))")
        check(res?.stdout.contains("77") == true, "Captures stdout cleanly alongside heavy stderr")

        // 2. Timeout kills SIGTERM-ignoring child process group cleanly (zero orphans, zero hung thread!)
        let tStart = Date()
        let tRes = try? await ProviderUtilities.runProcess(
            executable: "/bin/zsh",
            arguments: ["-c", "trap '' TERM; /bin/sleep 30 & wait"],
            timeout: 0.7
        )
        let tElapsed = Date().timeIntervalSince(tStart)
        check(tRes?.timedOut == true && tElapsed < 2.2, "Timeout escalates SIGTERM -> SIGKILL across process group cleanly (\(String(format: "%.2fs", tElapsed)))")

        // 3. Scenario A (R2-BUG-02): zsh dies to SIGTERM, grandchild ignores SIGTERM -> MUST escalate SIGKILL promptly!
        let aStart = Date()
        let aRes = try? await ProviderUtilities.runProcess(
            executable: "/bin/zsh",
            arguments: ["-c", "/usr/bin/python3 -c 'import signal,time; signal.signal(signal.SIGTERM, signal.SIG_IGN); time.sleep(5)' & wait"],
            timeout: 0.6
        )
        let aElapsed = Date().timeIntervalSince(aStart)
        check(aRes?.timedOut == true && aElapsed < 2.0, "Scenario A: SIGTERM-ignoring grandchild killed cleanly within timeout (\(String(format: "%.2fs", aElapsed)))")

        // 4. Scenario B (R2-BUG-02): leader exits 0 immediately while background child holds stdout pipe open -> MUST timeout cleanly!
        let bStart = Date()
        let bRes = try? await ProviderUtilities.runProcess(
            executable: "/bin/zsh",
            arguments: ["-c", "/bin/sleep 5 & exit 0"],
            timeout: 0.6
        )
        let bElapsed = Date().timeIntervalSince(bStart)
        check(bRes?.timedOut == true && bElapsed < 2.0, "Scenario B: background sleep after leader exit 0 enforces timeout cleanly (\(String(format: "%.2fs", bElapsed)))")
    }

    static func testURLSessionNoFDLeak() async {
        print("\n-- ProviderUtilities.performRequest FD Leak Check (BUG-03) --")
        // Spawn a tiny 1-shot Python local HTTP server for 20 requests and verify open FD count stays flat
        let serverScript = """
        import http.server, socketserver, sys
        class H(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"
            def do_GET(self):
                body = b'{"ok":true}'
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
            def log_message(self, *args): pass
        s = socketserver.TCPServer(("127.0.0.1", 0), H)
        print(s.server_address[1], flush=True)
        for _ in range(21):
            s.handle_request()
        """
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        proc.arguments = ["-c", serverScript]
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice
        try? proc.run()
        defer { proc.terminate() }

        var portStr = ""
        let fh = outPipe.fileHandleForReading
        while !portStr.contains("\n") {
            let chunk = fh.availableData
            if chunk.isEmpty { break }
            portStr += String(data: chunk, encoding: .utf8) ?? ""
        }
        guard let port = Int(portStr.trimmingCharacters(in: .whitespacesAndNewlines)),
              let url = URL(string: "http://127.0.0.1:\(port)/test") else {
            check(false, "Local test HTTP server startup")
            return
        }

        // Warm up 1 URLSession request before baselining FDs so 1-time CFNetwork/Security framework init FDs aren't miscounted as leaks
        _ = try? await ProviderUtilities.performRequest(URLRequest(url: url), timeout: 5)
        try? await Task.sleep(nanoseconds: 250_000_000)

        let beforeFDs = countOpenFDs()
        var okCount = 0
        for _ in 0..<20 {
            if let (_, resp) = try? await ProviderUtilities.performRequest(URLRequest(url: url), timeout: 5),
               (resp as? HTTPURLResponse)?.statusCode == 200 {
                okCount += 1
            }
        }
        try? await Task.sleep(nanoseconds: 350_000_000)
        let afterFDs = countOpenFDs()
        let delta = afterFDs - beforeFDs
        check(okCount == 20, "Completed 20/20 HTTP requests cleanly")
        check(delta <= 4, "Zero URLSession socket FD leak after 20 requests (before=\(beforeFDs), after=\(afterFDs), delta=\(delta))")
    }

    static func countOpenFDs() -> Int {
        (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? 0
    }
}
