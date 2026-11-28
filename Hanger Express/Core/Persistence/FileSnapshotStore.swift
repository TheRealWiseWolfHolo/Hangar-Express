import CryptoKit
import Foundation
import UIKit

actor FileSnapshotStore: SnapshotStore {
    private let directoryURL: URL
    private let protectedDataAvailable: @Sendable () async -> Bool
    private var prepared = false

    init(fileManager: FileManager = .default, directoryURL: URL? = nil,
         protectedDataAvailable: @escaping @Sendable () async -> Bool = {
             await MainActor.run { UIApplication.shared.isProtectedDataAvailable }
         }) {
        self.directoryURL = directoryURL ?? Self.defaultDirectoryURL(fileManager: fileManager)
        self.protectedDataAvailable = protectedDataAvailable
    }

    private nonisolated struct Envelope: Codable {
        let schemaVersion: Int
        let snapshot: HangarSnapshot
    }

    func load(for session: UserSession) async throws -> HangarSnapshot? {
        let interval = PerformanceTrace.begin("SnapshotLoad")
        defer { PerformanceTrace.end("SnapshotLoad", interval) }
        try await requireProtectedData()
        do { try prepareDirectory() } catch { throw SnapshotStorageError.unavailable }
        let data: Data
        do { data = try BoundedFile.read(fileURL(for: session), maximumBytes: ResourceLimits.snapshotBytes) }
        catch where Self.isMissingFile(error) { return nil }
        catch is ResourceLimitError { throw SnapshotStorageError.corrupted }
        catch { try await requireProtectedData(); throw SnapshotStorageError.unavailable }
        do {
            try Self.validateJSON(data)
            let decoder = Self.makeDecoder()
            if let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], object["schemaVersion"] != nil {
                guard object["schemaVersion"] as? Int == 1 else { throw SnapshotStorageError.unsupportedVersion }
                return try decoder.decode(Envelope.self, from: data).snapshot
            }
            return try decoder.decode(HangarSnapshot.self, from: data)
        } catch let error as SnapshotStorageError { throw error }
        catch { throw SnapshotStorageError.corrupted }
    }

    func save(_ snapshot: HangarSnapshot, for session: UserSession) async throws {
        let interval = PerformanceTrace.begin("SnapshotSave")
        defer { PerformanceTrace.end("SnapshotSave", interval) }
        try await requireProtectedData()
        do {
            try prepareDirectory()
            try preserveUnreadableFile(for: session)
            let data = try Self.makeEncoder().encode(Envelope(schemaVersion: 1, snapshot: snapshot))
            guard data.count <= ResourceLimits.snapshotBytes else { throw SnapshotStorageError.unavailable }
            let url = fileURL(for: session)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            // Atomic replacement can reset resource flags; apply both every save.
            try protect(url)
            try pruneRecoveryCopies(for: session)
        } catch let error as SnapshotStorageError { throw error }
        catch { try await requireProtectedData(); throw SnapshotStorageError.unavailable }
    }

    func delete(for session: UserSession) async throws {
        try await requireProtectedData()
        try prepareDirectory()
        let url = fileURL(for: session)
        try removeIfPresent(url)
        let prefix = url.deletingPathExtension().lastPathComponent + ".unreadable-"
        for file in try files() where file.lastPathComponent.hasPrefix(prefix) { try removeIfPresent(file) }
    }

    func clear() async throws {
        try await requireProtectedData()
        try removeIfPresent(directoryURL)
        prepared = false
    }

    private func requireProtectedData() async throws {
        guard await protectedDataAvailable() else { throw SnapshotStorageError.protectedDataUnavailable }
    }

    private func removeIfPresent(_ url: URL) throws {
        do { try FileManager.default.removeItem(at: url) }
        catch where Self.isMissingFile(error) { return }
        catch { throw SnapshotStorageError.unavailable }
    }

    private func preserveUnreadableFile(for session: UserSession) throws {
        let url = fileURL(for: session)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        // Never duplicate an arbitrarily large old file during recovery.
        let data = try BoundedFile.read(url, maximumBytes: ResourceLimits.snapshotBytes)
        let isBounded = (try? Self.validateJSON(data)) != nil
        if isBounded, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], object["schemaVersion"] != nil {
            guard object["schemaVersion"] as? Int == 1 else { throw SnapshotStorageError.unsupportedVersion }
            if (try? Self.makeDecoder().decode(Envelope.self, from: data)) != nil { return }
        } else if isBounded, (try? Self.makeDecoder().decode(HangarSnapshot.self, from: data)) != nil { return }
        let retained = recoveryURL(for: url)
        try FileManager.default.copyItem(at: url, to: retained)
        try protect(retained)
    }

    private func prepareDirectory() throws {
        guard !prepared else { return }
        if FileManager.default.fileExists(atPath: directoryURL.path),
           try directoryURL.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true {
            throw SnapshotStorageError.unavailable
        }
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete])
        try protect(directoryURL)
        // Migrate every owned file, including recovery copies for inactive accounts.
        for source in try files() {
            try protect(source)
            let name = source.deletingPathExtension().lastPathComponent
            let parts = name.components(separatedBy: ".unreadable-")
            let oldKey = parts[0]
            guard !oldKey.hasPrefix("snapshot-"), let account = decodeLegacyName(oldKey) else { continue }
            let suffix = parts.count > 1 ? ".unreadable-" + parts.dropFirst().joined(separator: ".unreadable-") : ""
            let destination = directoryURL.appendingPathComponent(Self.fileName(for: account) + suffix + ".json")
            if FileManager.default.fileExists(atPath: destination.path) {
                // An interrupted migration or downgrade can leave both names.
                // Preserve both; a future-format legacy main file keeps its guard.
                let sourceData = try BoundedFile.read(source, maximumBytes: ResourceLimits.snapshotBytes)
                let bounded = (try? Self.validateJSON(sourceData)) != nil
                let object: [String: Any]? = bounded ? ((try? JSONSerialization.jsonObject(with: sourceData)) as? [String: Any]) : nil
                if suffix.isEmpty, let version = object?["schemaVersion"], version as? Int != 1 {
                    let retained = recoveryURL(for: destination)
                    try FileManager.default.moveItem(at: destination, to: retained)
                    try protect(retained)
                    try FileManager.default.moveItem(at: source, to: destination)
                    try protect(destination)
                } else {
                    let retained = recoveryURL(for: destination)
                    try FileManager.default.moveItem(at: source, to: retained)
                    try protect(retained)
                }
            } else {
                try FileManager.default.moveItem(at: source, to: destination)
                try protect(destination)
            }
        }
        let recoveryPrefixes = Set(try files().compactMap { file -> String? in
            let name = file.deletingPathExtension().lastPathComponent
            guard name.hasPrefix("snapshot-"), let range = name.range(of: ".unreadable-") else { return nil }
            return String(name[..<range.lowerBound]) + ".unreadable-"
        })
        for prefix in recoveryPrefixes { try pruneRecoveryCopies(prefix: prefix) }
        prepared = true
    }

    private func protect(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey])
        guard values.isSymbolicLink != true else { throw SnapshotStorageError.unavailable }
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        var excluded = URLResourceValues(); excluded.isExcludedFromBackup = true
        var mutableURL = url
        try mutableURL.setResourceValues(excluded)
    }

    private func files() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directoryURL,
            includingPropertiesForKeys: [.isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey])
            .filter { $0.pathExtension == "json" }
    }

    private func pruneRecoveryCopies(for session: UserSession) throws {
        let prefix = fileURL(for: session).deletingPathExtension().lastPathComponent + ".unreadable-"
        try pruneRecoveryCopies(prefix: prefix)
    }

    private func pruneRecoveryCopies(prefix: String) throws {
        let retained = try files().filter { $0.lastPathComponent.hasPrefix(prefix) }.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a > b
        }
        var bytes = 0
        for (index, file) in retained.enumerated() {
            let size = max(0, try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
            if index >= 2 || size > ResourceLimits.snapshotBytes - bytes { try removeIfPresent(file) }
            else { bytes += size }
        }
    }

    private func recoveryURL(for url: URL) -> URL {
        url.deletingPathExtension().appendingPathExtension("unreadable-\(UUID().uuidString).json")
    }

    private func decodeLegacyName(_ name: String) -> String? {
        var base64 = name.replacingOccurrences(of: "_", with: "/").replacingOccurrences(of: "-", with: "+")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64), let value = String(data: data, encoding: .utf8),
              !value.isEmpty, value.utf8.count <= 1_024 else { return nil }
        return value
    }

    private func fileURL(for session: UserSession) -> URL {
        directoryURL.appendingPathComponent(Self.fileName(for: session.accountKey) + ".json")
    }

    private nonisolated static func fileName(for accountKey: String) -> String {
        "snapshot-" + SHA256.hash(data: Data(accountKey.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func defaultDirectoryURL(fileManager: FileManager) -> URL {
        (fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fileManager.temporaryDirectory)
            .appendingPathComponent("HangerExpress", isDirectory: true).appendingPathComponent("Snapshots", isDirectory: true)
    }
    private nonisolated static func isMissingFile(_ error: Error) -> Bool {
        if let cocoa = error as? CocoaError, [.fileNoSuchFile, .fileReadNoSuchFile].contains(cocoa.code) { return true }
        return (error as? POSIXError)?.code == .ENOENT
    }
    private nonisolated static func validateJSON(_ data: Data) throws {
        try BoundedJSON.validate(data, maximumBytes: ResourceLimits.snapshotBytes, maximumTokens: 4_000_000)
    }
    private nonisolated static func makeEncoder() -> JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }
    private nonisolated static func makeDecoder() -> JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
}
