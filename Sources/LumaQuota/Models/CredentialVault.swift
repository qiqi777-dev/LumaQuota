import Darwin
import Foundation

/// Stores user-supplied manual tokens outside plaintext UserDefaults inside a `0700` directory
/// using atomic POSIX `0600` file replacement (avoids Ad-hoc Keychain rebuild password prompts).
enum CredentialVault {
    private static var vaultDirectoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("LumaQuota", isDirectory: true)
    }

    private static var credentialsFileURL: URL {
        vaultDirectoryURL.appendingPathComponent("credentials.json")
    }

    static func loadAll() -> [String: String] {
        guard let data = try? Data(contentsOf: credentialsFileURL),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return dict
    }

    static func saveAll(_ tokens: [String: String]) {
        let filtered = tokens.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let dir = vaultDirectoryURL
        let fileManager = FileManager.default

        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        _ = chmod(dir.path, 0o700)

        let targetURL = credentialsFileURL
        if filtered.isEmpty {
            try? fileManager.removeItem(at: targetURL)
            return
        }

        guard let data = try? JSONEncoder().encode(filtered) else { return }
        let tmpPath = dir.appendingPathComponent(".credentials.\(UUID().uuidString).tmp").path

        // Create temporary file directly with strict 0600 mode before writing a single secret byte
        let fd = Darwin.open(tmpPath, O_CREAT | O_WRONLY | O_TRUNC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return }
        _ = fchmod(fd, 0o600)

        var writeOK = true
        data.withUnsafeBytes { rawBuf in
            guard let basePtr = rawBuf.baseAddress else { return }
            var remaining = rawBuf.count
            var offset = 0
            while remaining > 0 {
                let written = Darwin.write(fd, basePtr.advanced(by: offset), remaining)
                if written > 0 {
                    offset += written
                    remaining -= written
                } else if written < 0 && errno == EINTR {
                    continue
                } else {
                    writeOK = false
                    break
                }
            }
        }
        _ = Darwin.fsync(fd)
        _ = Darwin.close(fd)

        if writeOK {
            if Darwin.rename(tmpPath, targetURL.path) != 0 {
                _ = Darwin.unlink(tmpPath)
            } else {
                _ = chmod(targetURL.path, 0o600)
            }
        } else {
            _ = Darwin.unlink(tmpPath)
        }
    }
}

/// Lightweight persistence for non-secret last-known quota snapshots (used e.g. to preserve switched-away Antigravity accounts across restarts).
struct CachedQuotaRecord: Codable, Equatable, Sendable {
    struct CachedWindow: Codable, Equatable, Sendable {
        let label: String
        let remainingPercent: Double
        let resetDate: Date?
        let resetText: String?
    }

    let fiveHour: CachedWindow?
    let weekly: CachedWindow?
    let extraNote: String?
    let planName: String?
    let accountLabel: String?
    let fetchedAt: Date

    init(snapshot: ProviderQuotaSnapshot) {
        self.fiveHour = snapshot.fiveHour.map {
            CachedWindow(label: $0.label, remainingPercent: $0.remainingPercent, resetDate: $0.resetDate, resetText: $0.resetText)
        }
        self.weekly = snapshot.weekly.map {
            CachedWindow(label: $0.label, remainingPercent: $0.remainingPercent, resetDate: $0.resetDate, resetText: $0.resetText)
        }
        self.extraNote = snapshot.extraNote
        self.planName = snapshot.planName
        self.accountLabel = snapshot.accountLabel
        self.fetchedAt = snapshot.fetchedAt
    }

    func toSnapshot(config: ProviderConfig, staleNote: String) -> ProviderQuotaSnapshot {
        let fh = fiveHour.map {
            QuotaWindowData(label: $0.label, remainingPercent: $0.remainingPercent, resetDate: $0.resetDate, resetText: $0.resetText)
        }
        let wk = weekly.map {
            QuotaWindowData(label: $0.label, remainingPercent: $0.remainingPercent, resetDate: $0.resetDate, resetText: $0.resetText)
        }
        let trimmedAlias = config.accountAlias.trimmingCharacters(in: .whitespacesAndNewlines)
        return ProviderQuotaSnapshot(
            id: config.id,
            kind: config.kind,
            name: config.name,
            shortCode: config.shortCode,
            glyph: config.glyph,
            themeColor: config.themeColor,
            status: .ready,
            fiveHour: fh,
            weekly: wk,
            extraNote: staleNote,
            planName: planName,
            accountLabel: accountLabel ?? (config.accountID.isEmpty ? nil : config.accountID),
            accountAlias: trimmedAlias.isEmpty ? nil : trimmedAlias,
            fetchedAt: fetchedAt,
            rawDebug: nil,
            isRateLimited: false,
            isStale: true
        )
    }
}

enum SnapshotCacheVault {
    private static var cacheURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("LumaQuota/cached_snapshots.json")
    }

    static func loadAll() -> [String: CachedQuotaRecord] {
        guard let data = try? Data(contentsOf: cacheURL),
              let dict = try? JSONDecoder().decode([String: CachedQuotaRecord].self, from: data) else {
            return [:]
        }
        return dict
    }

    static func saveAll(_ records: [String: CachedQuotaRecord]) {
        let dir = cacheURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        if records.isEmpty {
            try? FileManager.default.removeItem(at: cacheURL)
            return
        }
        if let data = try? JSONEncoder().encode(records) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }
}
