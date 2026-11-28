import Foundation
import Testing
@testable import Hanger_Express

extension Hanger_ExpressTests {
    @Test(arguments: [
        (AppModel.RefreshScope.hangar, SnapshotSection.hangar),
        (.buyback, .buyback), (.account, .account), (.hangarLog, .hangarLog)
    ])
    func scopedRefreshIgnoresHistoricalFailureInAnotherSection(
        scope: AppModel.RefreshScope, section: SnapshotSection
    ) async throws {
        let base = PreviewHangarRepository.sampleSnapshot
        let historicalSection: SnapshotSection = section == .hangarLog ? .hangar : .hangarLog
        let cached = SnapshotRefreshMerger.merge(base: base, outcomes: [
            historicalSection: .failure(requiresAuthentication: false)
        ], at: base.lastSyncedAt.addingTimeInterval(10))
        let refreshed = SnapshotRefreshMerger.merge(base: cached, outcomes: [section: .success(base)],
            at: cached.lastSyncedAt.addingTimeInterval(20))
        let (model, store) = refreshErrorFixture(cached: cached, refreshed: refreshed)

        await model.refresh(scope: scope)
        await model.waitForAccountOperationJobs()

        #expect(model.lastRefreshErrorMessage == nil)
        #expect(model.lastRefreshErrorScope == nil)
        #expect(model.reauthenticationPrompt == nil)
        #expect(model.snapshot?.sections[section] == refreshed.sections[section])
        #expect(model.snapshot?.sections[historicalSection] == cached.sections[historicalSection])
        let session = try #require(model.session)
        #expect(await store.load(for: session)?.sections[historicalSection] == cached.sections[historicalSection])
        #expect(model.refreshDiagnostics.entries.contains { $0.stage == "refresh.complete" })
        #expect(!model.refreshDiagnostics.entries.contains { $0.stage == "refresh.partial" })
        #expect(!model.isRefreshing)
    }

    @Test func buybackRefreshIgnoresUnrelatedAuthenticationFailure() async throws {
        let base = PreviewHangarRepository.sampleSnapshot
        let cached = SnapshotRefreshMerger.merge(base: base, outcomes: [
            .hangarLog: .failure(requiresAuthentication: true)
        ], at: base.lastSyncedAt.addingTimeInterval(10))
        let refreshed = cached.updatingBuyback(buyback: [], lastSyncedAt: cached.lastSyncedAt.addingTimeInterval(20))
        let (model, _) = refreshErrorFixture(cached: cached, refreshed: refreshed)

        await model.refresh(scope: .buyback)

        #expect(model.snapshot?.buyback.isEmpty == true)
        #expect(model.lastRefreshErrorMessage == nil)
        #expect(model.lastRefreshErrorScope == nil)
        #expect(model.reauthenticationPrompt == nil)
        #expect(model.snapshot?.sections.hangarLog == cached.sections.hangarLog)
        #expect(model.refreshDiagnostics.entries.contains { $0.stage == "refresh.complete" })
        await model.waitForAccountOperationJobs()
    }

    @Test func currentFailureDoesNotUseAnotherSectionsAuthenticationFlag() async throws {
        let base = PreviewHangarRepository.sampleSnapshot
        let cached = SnapshotRefreshMerger.merge(base: base, outcomes: [
            .hangarLog: .failure(requiresAuthentication: true)
        ], at: base.lastSyncedAt.addingTimeInterval(10))
        let refreshed = SnapshotRefreshMerger.merge(base: cached, outcomes: [
            .buyback: .failure(requiresAuthentication: false)
        ], at: cached.lastSyncedAt.addingTimeInterval(20))
        let (model, _) = refreshErrorFixture(cached: cached, refreshed: refreshed)

        await model.refresh(scope: .buyback)

        #expect(model.lastRefreshErrorMessage == partialRefreshMessage([.buyback]))
        #expect(model.lastRefreshErrorScope == .buyback)
        #expect(model.reauthenticationPrompt == nil)
        #expect(model.snapshot?.buyback == cached.buyback)
        #expect(model.refreshDiagnostics.entries.contains { $0.stage == "refresh.partial" && $0.level == .warning })
        #expect(!model.refreshDiagnostics.entries.contains { $0.stage == "refresh.complete" })
        await model.waitForAccountOperationJobs()
    }

    @Test func fullRefreshReportsPartialFailuresAndKeepsSuccessfulSections() async throws {
        let base = PreviewHangarRepository.sampleSnapshot
        let refreshed = SnapshotRefreshMerger.merge(base: base, outcomes: [
            .hangar: .failure(requiresAuthentication: false),
            .account: .failure(requiresAuthentication: true),
            .buyback: .success(base.updatingBuyback(buyback: [])),
            .hangarLog: .success(base)
        ], at: base.lastSyncedAt.addingTimeInterval(20))
        let (model, store) = refreshErrorFixture(cached: base, refreshed: refreshed)

        await model.refresh(scope: .full)
        await model.waitForAccountOperationJobs()

        #expect(model.lastRefreshErrorMessage == partialRefreshMessage([.hangar, .account]))
        #expect(model.lastRefreshErrorScope == .full)
        #expect(model.reauthenticationPrompt != nil)
        #expect(model.snapshot?.buyback.isEmpty == true)
        #expect(model.snapshot?.packages == base.packages)
        #expect(model.snapshot?.sections.account == refreshed.sections.account)
        let session = try #require(model.session)
        var expectedSections = refreshed.sections
        expectedSections.hangarLog = base.sections.hangarLog
        #expect(await store.load(for: session)?.sections == expectedSections)
        #expect(model.refreshDiagnostics.entries.contains { $0.stage == "refresh.partial" && $0.level == .warning })
        #expect(!model.refreshDiagnostics.entries.contains { $0.stage == "refresh.complete" })
        #expect(!model.isRefreshing)
    }

    @Test func requestedSectionAuthenticationFailureStillPromptsForSignIn() async {
        let base = PreviewHangarRepository.sampleSnapshot
        let refreshed = SnapshotRefreshMerger.merge(base: base, outcomes: [
            .buyback: .failure(requiresAuthentication: true)
        ], at: base.lastSyncedAt.addingTimeInterval(20))
        let (model, _) = refreshErrorFixture(cached: base, refreshed: refreshed)

        await model.refresh(scope: .buyback)

        #expect(model.lastRefreshErrorMessage == partialRefreshMessage([.buyback]))
        #expect(model.lastRefreshErrorScope == .buyback)
        #expect(model.reauthenticationPrompt != nil)
        #expect(model.snapshot?.sections.buyback.requiresAuthentication == true)
        await model.waitForAccountOperationJobs()
    }

    @Test func fullRefreshPreservesLogContentAgeAndIgnoresItsHistoricalAuthFailure() async {
        let base = PreviewHangarRepository.sampleSnapshot
        let cached = SnapshotRefreshMerger.merge(base: base, outcomes: [.hangarLog: .failure(requiresAuthentication: true)],
                                                at: base.lastSyncedAt.addingTimeInterval(5))
        let incoming = base.updatingHangarLogs(hangarLogs: [], lastSyncedAt: base.lastSyncedAt.addingTimeInterval(50))
        let (model, _) = refreshErrorFixture(cached: cached, refreshed: incoming)
        await model.refresh(scope: .full)
        #expect(model.snapshot?.hangarLogs == cached.hangarLogs)
        #expect(model.snapshot?.sections.hangarLog == cached.sections.hangarLog)
        #expect(model.lastRefreshErrorMessage == nil && model.reauthenticationPrompt == nil)
        #expect(model.canBeginHangarLogOpeningRefresh)
        await model.waitForAccountOperationJobs()
    }

    @Test func coldFullRefreshLeavesLogUnfetchedAndExplicitLogRefreshWorksWithoutInventory() async {
        let base = PreviewHangarRepository.sampleSnapshot
        let (model, _) = refreshErrorFixture(cached: base, refreshed: base)
        model.loadState = .idle
        await model.refresh(scope: .full)
        #expect(model.snapshot?.hangarLogs.isEmpty == true)
        #expect(model.snapshot?.sections.hangarLog.refreshedAt == nil)
        model.loadState = .idle
        await model.refresh(scope: .hangarLog)
        #expect(model.snapshot?.hangarLogs == base.hangarLogs)
        #expect(model.snapshot?.sections.hangarLog.refreshedAt != nil)
        await model.waitForAccountOperationJobs()
    }

    private func partialRefreshMessage(_ sections: [SnapshotSection]) -> String {
        AppLocalizer.format("Some sections could not refresh: %@. Previously saved data is shown where available.",
                            sections.map(\.title).joined(separator: ", "))
    }

    private func refreshErrorFixture(cached: HangarSnapshot, refreshed: HangarSnapshot) -> (AppModel, FakeSnapshotStore) {
        let session = UserSession(handle: cached.accountHandle, displayName: "Refresh fixture",
            email: "refresh@example.invalid", authMode: .rsiNativeLogin, notes: "Offline refresh fixture",
            credentials: nil, cookies: [], createdAt: Date(timeIntervalSince1970: 1))
        let repository = FakeHangarRepository(snapshot: refreshed, hangarSnapshot: refreshed,
            buybackSnapshot: refreshed, accountSnapshot: refreshed)
        repository.hangarLogOverride = { _, _, _ in refreshed }
        let store = FakeSnapshotStore(snapshot: cached)
        let model = AppModel(environment: makeTestAppEnvironment(
            sessionStore: FakeSessionStore(storedSnapshot: .init(activeSession: session, savedSessions: [session])),
            snapshotStore: store, hangarRepository: repository))
        model.session = session
        model.savedSessions = [session]
        model.loadState = .loaded(cached)
        repository.fetchOverride = { [weak model] _, _ in
            #expect(model?.isRefreshing(.full) == true)
            #expect(model?.isRefreshing(.hangarLog) == false)
            #expect(model?.canBeginHangarLogOpeningRefresh == false)
            return refreshed
        }
        return (model, store)
    }
}
