import Foundation
import Testing
@testable import Hanger_Express

@MainActor @Suite(.timeLimit(.minutes(1)))
struct SnapshotSecurityTests {
    let resources = TestResources()
    private var session: UserSession { BenchmarkInventory.make(pledgeCount: 100).session }
    private var snapshot: HangarSnapshot { PreviewHangarRepository.sampleSnapshot }

    @Test func lockedStoreDoesNotTouchFilesAndCoordinatorRetriesLatestState() async throws {
        let available = StorageAvailability()
        let root = resources.temporaryDirectory()
        let store = FileSnapshotStore(directoryURL: root, protectedDataAvailable: { await available.value })
        let writer = SnapshotPersistenceCoordinator(store: store)
        await available.set(false)
        for time in [1.0, 2.0] {
            let receipt = writer.submit(at(time), for: session)
            do { _ = try await receipt.value(); Issue.record("Locked save reported durable success") }
            catch { #expect(isLocked(error)) }
        }
        #expect(!FileManager.default.fileExists(atPath: root.path))
        do { _ = try await writer.load(for: session); Issue.record("Locked read accepted") }
        catch { #expect(isLocked(error)) }
        await available.set(true)
        let results = await writer.retryProtectedWrites()
        try #require(results[session.accountKey]).get()
        let restored = try await writer.load(for: session)
        #expect(restored?.lastSyncedAt == Date(timeIntervalSince1970: 2))
        #expect((await writer.retryProtectedWrites()).isEmpty)
    }

    @Test func retriesKeepDifferentAccountsSeparate() async throws {
        let available = StorageAvailability()
        let store = FileSnapshotStore(directoryURL: resources.temporaryDirectory(), protectedDataAvailable: { await available.value })
        let writer = SnapshotPersistenceCoordinator(store: store)
        let other = UserSession(handle: "Other", displayName: "Other", email: "other@example.invalid",
            authMode: .developerPreview, notes: "", credentials: nil, cookies: [], createdAt: .now)
        await available.set(false)
        for (account, time) in [(session, 1.0), (other, 2.0)] {
            do { _ = try await writer.submit(at(time), for: account).value(); Issue.record("Locked write accepted") }
            catch { #expect(isLocked(error)) }
        }
        await available.set(true)
        let results = await writer.retryProtectedWrites()
        #expect(results.count == 2)
        try #require(results[session.accountKey]).get()
        try #require(results[other.accountKey]).get()
        #expect(try await writer.load(for: session)?.lastSyncedAt == Date(timeIntervalSince1970: 1))
        #expect(try await writer.load(for: other)?.lastSyncedAt == Date(timeIntervalSince1970: 2))
    }

    @Test(arguments: [false, true])
    func pendingLockedWritesCannotResurrectDeletedData(clear: Bool) async throws {
        let available = StorageAvailability()
        let store = FileSnapshotStore(directoryURL: resources.temporaryDirectory(), protectedDataAvailable: { await available.value })
        let writer = SnapshotPersistenceCoordinator(store: store)
        await available.set(false)
        do { _ = try await writer.submit(snapshot, for: session).value(); Issue.record("Locked write accepted") }
        catch { #expect(isLocked(error)) }
        await available.set(true)
        if clear { try await writer.clear() } else { try await writer.delete(for: session) }
        #expect((await writer.retryProtectedWrites()).isEmpty)
        #expect(try await writer.load(for: session) == nil)
    }

    @Test func migrationProtectsAllAccountsAndRecoveryCopiesAndReappliesFlagsAfterReplacement() async throws {
        let root = resources.temporaryDirectory()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        let old = root.appendingPathComponent(legacyName(session.accountKey) + ".json")
        try data.write(to: old)
        let inactiveName = legacyName("other-account@example.invalid")
        try data.write(to: root.appendingPathComponent(inactiveName + ".json"))
        for i in 0..<4 {
            try Data("damaged-\(i)".utf8).write(to: root.appendingPathComponent(inactiveName + ".unreadable-\(i).json"))
        }
        let store = FileSnapshotStore(directoryURL: root, protectedDataAvailable: { true })
        #expect(try await store.load(for: session) == snapshot)
        #expect(!FileManager.default.fileExists(atPath: old.path))
        try await store.save(at(2), for: session)
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        #expect(files.count == 4) // Two main files plus two retained recoveries.
        #expect(files.allSatisfy { $0.lastPathComponent.hasPrefix("snapshot-") && !$0.lastPathComponent.contains(inactiveName) })
        for file in [root] + files {
            #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            let protection = (attributes[.protectionKey] as? FileProtectionType)?.rawValue ?? (attributes[.protectionKey] as? String)
            #if targetEnvironment(simulator)
            // Simulator filesystems may omit iOS Data Protection attributes.
            #expect(protection == nil || protection == FileProtectionType.complete.rawValue)
            #else
            #expect(protection == FileProtectionType.complete.rawValue)
            #endif
        }
    }

    @Test func futureLegacyCollisionRetainsBothAndRefusesOverwrite() async throws {
        let root = resources.temporaryDirectory()
        let store = FileSnapshotStore(directoryURL: root, protectedDataAvailable: { true })
        try await store.save(snapshot, for: session)
        let future = Data(#"{"schemaVersion":999}"#.utf8)
        let old = root.appendingPathComponent(legacyName(session.accountKey) + ".json")
        try future.write(to: old)
        let migrated = FileSnapshotStore(directoryURL: root, protectedDataAvailable: { true })
        do { _ = try await migrated.load(for: session); Issue.record("Future legacy version accepted") }
        catch { #expect(isFuture(error)) }
        do { try await migrated.save(at(3), for: session); Issue.record("Future legacy version overwritten") }
        catch { #expect(isFuture(error)) }
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        #expect(files.count == 2)
        let main = try #require(files.first { !$0.lastPathComponent.contains("unreadable-") })
        #expect(try Data(contentsOf: main) == future)
    }

    @Test func symbolicDirectoryIsRefusedAndTenThousandPledgeSnapshotFitsLimits() async throws {
        let target = resources.temporaryDirectory(), link = resources.temporaryDirectory()
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let linked = FileSnapshotStore(directoryURL: link, protectedDataAvailable: { true })
        do { try await linked.save(snapshot, for: session); Issue.record("Symbolic cache directory followed") }
        catch { #expect(error is SnapshotStorageError) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path).isEmpty)
        let large = BenchmarkInventory.make(pledgeCount: 10_000)
        let store = FileSnapshotStore(directoryURL: resources.temporaryDirectory(), protectedDataAvailable: { true })
        try await store.save(large.snapshot, for: large.session)
        #expect(try await store.load(for: large.session) == large.snapshot)
    }

    private func legacyName(_ key: String) -> String {
        Data(key.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "=", with: "")
    }
    private func at(_ time: Double) -> HangarSnapshot {
        HangarSnapshot(accountHandle: snapshot.accountHandle, lastSyncedAt: Date(timeIntervalSince1970: time),
            storeCreditUSD: snapshot.storeCreditUSD, packages: snapshot.packages, fleet: snapshot.fleet,
            buyback: snapshot.buyback, hangarLogs: snapshot.hangarLogs)
    }
    private func isLocked(_ error: Error) -> Bool {
        if case .some(.protectedDataUnavailable) = error as? SnapshotStorageError { true } else { false }
    }
    private func isFuture(_ error: Error) -> Bool {
        if case .some(.unsupportedVersion) = error as? SnapshotStorageError { true } else { false }
    }
}

private actor StorageAvailability {
    var value = true
    func set(_ value: Bool) { self.value = value }
}
