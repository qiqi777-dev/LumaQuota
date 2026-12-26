import CFNetwork
import CryptoKit
import Darwin
import Foundation
import Security

protocol QuotaProvider: Sendable {
    func fetch(config: ProviderConfig, forceRefresh: Bool) async -> ProviderQuotaSnapshot
}

enum KeychainReadResult: Sendable {
    case found(String)
    case notFound
    case denied(OSStatus)
}

enum ProviderUtilities {
    struct ProcessResult: Sendable {
        let exitCode: Int32
        let stdout: String
        let stderr: String
        let timedOut: Bool
    }

    private static let maxCapturedBytes = 4 * 1024 * 1024 // 4 MB safety cap per stream
    private static let keychainQueue = DispatchQueue(label: "dev.lumaquota.app.keychain", qos: .utility)
    private static let processQueue = DispatchQueue(label: "dev.lumaquota.app.process", qos: .userInitiated, attributes: .concurrent)

    static func cleanManualToken(_ raw: String) -> String {
        var manual = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        if manual.lowercased().hasPrefix("bearer ") {
            manual = String(manual.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return manual
    }

    static func findBinary(_ name: String) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/\(name)",
            "\(home)/.local/node/bin/\(name)",
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "\(home)/.npm-global/bin/\(name)",
            "\(home)/.bun/bin/\(name)",
            "/usr/bin/\(name)"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                let candidate = "\(dir)/\(name)"
                if FileManager.default.isExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }
        return nil
    }

    static func buildEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extraPaths = [
            "\(home)/.local/bin",
            "\(home)/.local/node/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin"
        ]
        let existing = env["PATH"] ?? ""
        env["PATH"] = (extraPaths + [existing]).filter { !$0.isEmpty }.joined(separator: ":")
        env["NO_COLOR"] = "1"
        env["TERM"] = "dumb"

        if let proxies = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] {
            // Respect HTTP proxy independently without overwriting existing user HTTP_PROXY
            if env["http_proxy"] == nil && env["HTTP_PROXY"] == nil,
               let httpEnabled = proxies[kCFNetworkProxiesHTTPEnable as String] as? Int, httpEnabled == 1,
               let host = proxies[kCFNetworkProxiesHTTPProxy as String] as? String, !host.isEmpty,
               let port = proxies[kCFNetworkProxiesHTTPPort as String] as? Int {
                let proxyURL = "http://\(host):\(port)"
                env["http_proxy"] = proxyURL
                env["HTTP_PROXY"] = proxyURL
            }

            // Respect HTTPS proxy independently
            if env["https_proxy"] == nil && env["HTTPS_PROXY"] == nil,
               let httpsEnabled = proxies[kCFNetworkProxiesHTTPSEnable as String] as? Int, httpsEnabled == 1,
               let host = proxies[kCFNetworkProxiesHTTPSProxy as String] as? String, !host.isEmpty,
               let port = proxies[kCFNetworkProxiesHTTPSPort as String] as? Int {
                let proxyURL = "http://\(host):\(port)"
                env["https_proxy"] = proxyURL
                env["HTTPS_PROXY"] = proxyURL
            }

            // Respect SOCKS5 proxy
            if env["all_proxy"] == nil && env["ALL_PROXY"] == nil,
               let socksEnabled = proxies[kCFNetworkProxiesSOCKSEnable as String] as? Int, socksEnabled == 1,
               let host = proxies[kCFNetworkProxiesSOCKSProxy as String] as? String, !host.isEmpty,
               let port = proxies[kCFNetworkProxiesSOCKSPort as String] as? Int {
                let proxyURL = "socks5://\(host):\(port)"
                env["all_proxy"] = proxyURL
                env["ALL_PROXY"] = proxyURL
            }

            // Respect macOS ExceptionsList -> NO_PROXY
            if env["no_proxy"] == nil && env["NO_PROXY"] == nil,
               let exceptions = proxies[kCFNetworkProxiesExceptionsList as String] as? [String], !exceptions.isEmpty {
                let joined = exceptions.joined(separator: ",")
                env["no_proxy"] = joined
                env["NO_PROXY"] = joined
            }
        }
        return env
    }

    /// Executes an HTTP request with an ephemeral session honoring macOS system proxies and ALWAYS invalidating on exit (zero FD leak!).
    static func performRequest(_ request: URLRequest, timeout: TimeInterval = 15) async throws -> (Data, URLResponse) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        if let proxies = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [AnyHashable: Any] {
            cfg.connectionProxyDictionary = proxies
        }
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }
        return try await session.data(for: request)
    }

    /// Spawns a child process inside its own POSIX process group (`POSIX_SPAWN_SETPGROUP`), drains stdout/stderr concurrently
    /// (zero 64KB pipe deadlock), enforces a 4MB stream memory cap, and kills the entire process group on timeout (zero orphans/zombies!).
    static func runProcess(
        executable: String,
        arguments: [String],
        timeout: TimeInterval = 12
    ) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            processQueue.async {
                do {
                    let result = try runProcessSync(executable: executable, arguments: arguments, timeout: timeout)
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private final class ProcessRunState: @unchecked Sendable {
        let lock = NSLock()
        var leaderReaped = false
        var didTimeout = false
        var stopReading = false
        var outData = Data()
        var errData = Data()

        var shouldStopReading: Bool {
            lock.lock()
            let v = stopReading
            lock.unlock()
            return v
        }
    }

    private static func runProcessSync(
        executable: String,
        arguments: [String],
        timeout: TimeInterval
    ) throws -> ProcessResult {
        var outPipe: [Int32] = [-1, -1]
        var errPipe: [Int32] = [-1, -1]
        guard Darwin.pipe(&outPipe) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSLocalizedDescriptionKey: "创建 stdout 管道失败"])
        }
        guard Darwin.pipe(&errPipe) == 0 else {
            _ = Darwin.close(outPipe[0]); _ = Darwin.close(outPipe[1])
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSLocalizedDescriptionKey: "创建 stderr 管道失败"])
        }

        // Mark all pipe ends FD_CLOEXEC so no extra copies leak into children
        for fd in [outPipe[0], outPipe[1], errPipe[0], errPipe[1]] {
            let flags = Darwin.fcntl(fd, F_GETFD)
            if flags >= 0 {
                _ = Darwin.fcntl(fd, F_SETFD, flags | FD_CLOEXEC)
            }
        }

        var fileActions: posix_spawn_file_actions_t? = nil
        posix_spawn_file_actions_init(&fileActions)
        defer { posix_spawn_file_actions_destroy(&fileActions) }
        posix_spawn_file_actions_addopen(&fileActions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&fileActions, outPipe[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&fileActions, errPipe[1], STDERR_FILENO)

        var attr: posix_spawnattr_t? = nil
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        let spawnFlags = Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT)
        posix_spawnattr_setflags(&attr, spawnFlags)
        posix_spawnattr_setpgroup(&attr, 0) // Child becomes leader of its own process group

        let argvStrings = [executable] + arguments
        var cArgs: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) }
        cArgs.append(nil)
        defer { cArgs.forEach { if let p = $0 { free(p) } } }

        let envDict = buildEnvironment()
        var cEnv: [UnsafeMutablePointer<CChar>?] = envDict.map { strdup("\($0.key)=\($0.value)") }
        cEnv.append(nil)
        defer { cEnv.forEach { if let p = $0 { free(p) } } }

        var rawPid: pid_t = 0
        let spawnErr = posix_spawn(&rawPid, executable, &fileActions, &attr, &cArgs, &cEnv)

        // Close parent's write ends immediately; on spawn failure close read ends too
        _ = Darwin.close(outPipe[1])
        _ = Darwin.close(errPipe[1])
        if spawnErr != 0 {
            _ = Darwin.close(outPipe[0])
            _ = Darwin.close(errPipe[0])
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(spawnErr),
                userInfo: [NSLocalizedDescriptionKey: "启动进程失败: \(String(cString: strerror(spawnErr)))"]
            )
        }

        let childPID = rawPid
        let outReadFD = outPipe[0]
        let errReadFD = errPipe[0]
        let state = ProcessRunState()
        let effectiveTimeout = max(0.5, timeout)
        let deadline = DispatchTime.now() + effectiveTimeout

        // Start timeout watchdog strictly AFTER posix_spawn succeeded
        let timer = DispatchSource.makeTimerSource(queue: processQueue)
        timer.schedule(deadline: deadline)
        timer.setEventHandler {
            state.lock.lock()
            let alreadyReaped = state.leaderReaped
            if !alreadyReaped {
                state.didTimeout = true
            }
            state.lock.unlock()

            guard !alreadyReaped else { return }
            _ = Darwin.kill(-childPID, SIGTERM)

            processQueue.asyncAfter(deadline: .now() + 0.20) {
                state.lock.lock()
                let nowReaped = state.leaderReaped
                state.lock.unlock()
                if !nowReaped {
                    _ = Darwin.kill(-childPID, SIGKILL)
                }
            }
        }
        timer.resume()

        // Concurrently drain BOTH stdout and stderr using poll(2) so readers can never hang forever (R2-BUG-02)
        let readGroup = DispatchGroup()

        readGroup.enter()
        processQueue.async {
            let captured = drainFD(outReadFD, maxBytes: maxCapturedBytes, state: state)
            _ = Darwin.close(outReadFD)
            state.lock.lock()
            state.outData = captured
            state.lock.unlock()
            readGroup.leave()
        }

        readGroup.enter()
        processQueue.async {
            let captured = drainFD(errReadFD, maxBytes: maxCapturedBytes, state: state)
            _ = Darwin.close(errReadFD)
            state.lock.lock()
            state.errData = captured
            state.lock.unlock()
            readGroup.leave()
        }

        // Wait for process group leader exit (with EINTR retry)
        var waitStatus: Int32 = 0
        while true {
            let r = Darwin.waitpid(childPID, &waitStatus, 0)
            if r < 0 && errno == EINTR {
                continue
            }
            break
        }

        state.lock.lock()
        state.leaderReaped = true
        var timedOutSnapshot = state.didTimeout
        state.lock.unlock()
        timer.cancel()

        // Enforce timeout & process-group cleanup on any surviving grandchildren still holding pipe write FDs!
        if timedOutSnapshot {
            // Leader died from SIGTERM; give grandchildren up to 150ms to close pipes before escalating SIGKILL across group!
            if readGroup.wait(timeout: .now() + 0.15) == .timedOut {
                _ = Darwin.kill(-childPID, SIGKILL)
                if readGroup.wait(timeout: .now() + 0.25) == .timedOut {
                    state.lock.lock()
                    state.stopReading = true
                    state.lock.unlock()
                    readGroup.wait()
                }
            }
        } else {
            // Leader exited normally (e.g. `sleep 4 & exit 0`): bound pipe draining by original deadline!
            if readGroup.wait(timeout: deadline) == .timedOut {
                timedOutSnapshot = true
                _ = Darwin.kill(-childPID, SIGTERM)
                if readGroup.wait(timeout: .now() + 0.20) == .timedOut {
                    _ = Darwin.kill(-childPID, SIGKILL)
                    if readGroup.wait(timeout: .now() + 0.25) == .timedOut {
                        state.lock.lock()
                        state.stopReading = true
                        state.lock.unlock()
                        readGroup.wait()
                    }
                }
            }
        }

        state.lock.lock()
        let outData = state.outData
        let errData = state.errData
        state.lock.unlock()

        let exitCode: Int32
        let signalBits = waitStatus & 0x7F
        if signalBits == 0 {
            exitCode = (waitStatus >> 8) & 0xFF
        } else {
            exitCode = 128 + signalBits
        }

        return ProcessResult(
            exitCode: exitCode,
            stdout: String(data: outData, encoding: .utf8) ?? "",
            stderr: String(data: errData, encoding: .utf8) ?? "",
            timedOut: timedOutSnapshot
        )
    }

    private static func drainFD(_ fd: Int32, maxBytes: Int, state: ProcessRunState) -> Data {
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 16384)
        var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)

        while !state.shouldStopReading {
            pfd.revents = 0
            let ready = Darwin.poll(&pfd, 1, 50)
            if ready == 0 {
                continue // 50ms timeout -> recheck stopReading
            }
            if ready < 0 {
                if errno == EINTR { continue }
                break
            }
            if (pfd.revents & Int16(POLLIN)) != 0 {
                let n = Darwin.read(fd, &buffer, buffer.count)
                if n > 0 {
                    if result.count < maxBytes {
                        let take = min(n, maxBytes - result.count)
                        result.append(contentsOf: buffer[0..<take])
                    }
                } else if n < 0 && errno == EINTR {
                    continue
                } else {
                    break // EOF or read error
                }
            } else if (pfd.revents & Int16(POLLHUP | POLLERR | POLLNVAL)) != 0 {
                break
            }
        }
        return result
    }

    /// Reads a generic macOS Keychain secret on a dedicated non-cooperative GCD queue so modal prompts never block Swift Concurrency.
    static func readKeychainSecretAsync(service: String) async -> KeychainReadResult {
        await withCheckedContinuation { continuation in
            keychainQueue.async {
                let query: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: service,
                    kSecReturnData as String: true,
                    kSecMatchLimit as String: kSecMatchLimitOne
                ]
                var item: CFTypeRef?
                let status = SecItemCopyMatching(query as CFDictionary, &item)
                if status == errSecSuccess,
                   let data = item as? Data,
                   let str = String(data: data, encoding: .utf8),
                   !str.isEmpty {
                    continuation.resume(returning: .found(str))
                } else if status == errSecItemNotFound {
                    continuation.resume(returning: .notFound)
                } else if status == errSecUserCanceled || status == errSecAuthFailed || status == errSecInteractionNotAllowed {
                    continuation.resume(returning: .denied(status))
                } else {
                    continuation.resume(returning: .notFound)
                }
            }
        }
    }

    static func numberValue(_ any: Any?) -> Double? {
        guard let any else { return nil }
        // CRITICAL: Check exact Swift `Bool.self` (NEVER `any is Bool`, because in Swift Foundation
        // JSONSerialization `__NSCFNumber(0)` and `__NSCFNumber(1)` bridge to `Bool` -> `is Bool == true`!),
        // and check `CFBooleanGetTypeID()` on `NSNumber` so JSON `true`/`false` are still strictly rejected!
        if type(of: any) == Bool.self { return nil }
        if let n = any as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            return n.doubleValue
        }
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let s = any as? String {
            let cleaned = s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "%", with: "")
            return Double(cleaned)
        }
        return nil
    }

    static func sha256HexPrefix(_ input: String, length: Int = 8) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(max(0, length)))
    }

    /// Decodes an unverified JWT payload segment (Base64URL) to extract non-security display metadata such as account email.
    static func decodeJWTPayload(_ jwt: String) -> [String: Any]? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var base64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return json
    }

    static func makeSnapshot(
        config: ProviderConfig,
        status: ProviderStatus,
        fiveHour: QuotaWindowData? = nil,
        weekly: QuotaWindowData? = nil,
        extraNote: String? = nil,
        planName: String? = nil,
        accountLabel: String? = nil,
        rawDebug: String? = nil,
        isRateLimited: Bool = false,
        isStale: Bool = false
    ) -> ProviderQuotaSnapshot {
        let trimmedAlias = config.accountAlias.trimmingCharacters(in: .whitespacesAndNewlines)
        return ProviderQuotaSnapshot(
            id: config.id,
            kind: config.kind,
            name: config.name,
            shortCode: config.shortCode,
            glyph: config.glyph,
            themeColor: config.themeColor,
            status: status,
            fiveHour: fiveHour,
            weekly: weekly,
            extraNote: extraNote,
            planName: planName,
            accountLabel: accountLabel ?? (config.accountID.contains("@") ? config.accountID : nil),
            accountAlias: trimmedAlias.isEmpty ? nil : trimmedAlias,
            fetchedAt: Date(),
            rawDebug: rawDebug,
            isRateLimited: isRateLimited,
            isStale: isStale
        )
    }
}
