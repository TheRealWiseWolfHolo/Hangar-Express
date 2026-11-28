import Foundation
import Testing
@testable import Hanger_Express

@MainActor @Suite(.timeLimit(.minutes(1)))
struct WBCCUDealsRefreshTests {
    @Test func cancellingGestureCallerDoesNotCancelScreenOwnedRefresh() async throws {
        let loader = ControlledDealsLoader()
        let model = WBCCUDealsRefreshController(loader: { try await loader.load($0) })
        let caller = Task { await model.refresh(forceRefresh: true) }
        try await waitForRequest(1, loader: loader)
        caller.cancel()
        await loader.finish(1, with: .success(Self.catalog(1)))
        await caller.value
        #expect(loadedName(model) == "Fighter 1")
        #expect(!model.isRefreshing && model.refreshErrorMessage == nil)
    }

    @Test func simultaneousRefreshesShareOneRequest() async throws {
        let loader = ControlledDealsLoader()
        let model = WBCCUDealsRefreshController(loader: { try await loader.load($0) })
        let first = Task { await model.refresh(forceRefresh: true) }
        try await waitForRequest(1, loader: loader)
        var joined = false
        let second = Task { joined = true; await model.refresh(forceRefresh: true) }
        while !joined { try Task.checkCancellation(); await Task.yield() }
        #expect(await loader.count == 1)
        await loader.finish(1, with: .success(Self.catalog(1)))
        await first.value; await second.value
        #expect(await loader.count == 1)
        #expect(loadedName(model) == "Fighter 1")
    }

    @Test func alreadyCancelledGestureCanRefreshButHiddenScreenCannotStartWork() async throws {
        let loader = ControlledDealsLoader()
        let model = WBCCUDealsRefreshController(loader: { try await loader.load($0) })
        let caller = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            #expect(Task.isCancelled)
            await model.refresh(forceRefresh: true)
        }
        try await waitForRequest(1, loader: loader)
        await loader.finish(1, with: .success(Self.catalog(1))); await caller.value
        #expect(loadedName(model) == "Fighter 1")
        #expect(await loader.startedCancelled == [false])
        model.deactivate()
        await model.refresh(forceRefresh: true)
        #expect(await loader.count == 1)
        model.activate()
        let next = Task { await model.refresh(forceRefresh: true) }
        try await waitForRequest(2, loader: loader)
        await loader.finish(2, with: .success(Self.catalog(2))); await next.value
        #expect(loadedName(model) == "Fighter 2")
    }

    @Test func leavingScreenRejectsLateResponseWithoutClearingNewRefresh() async throws {
        let loader = ControlledDealsLoader()
        let model = WBCCUDealsRefreshController(loader: { try await loader.load($0) })
        let old = Task { await model.refresh(forceRefresh: true) }
        try await waitForRequest(1, loader: loader)
        model.cancel()
        let current = Task { await model.refresh(forceRefresh: true) }
        try await waitForRequest(2, loader: loader)
        // The loader deliberately ignores cancellation, like an awaited shared flight.
        await loader.finish(1, with: .success(Self.catalog(1)))
        await old.value
        #expect(model.isRefreshing && model.catalogGeneration == nil)
        await loader.finish(2, with: .success(Self.catalog(2)))
        await current.value
        #expect(loadedName(model) == "Fighter 2" && !model.isRefreshing)
    }

    @Test func cancellationKeepsDealsRealErrorsRemainVisibleAndRetryRecovers() async throws {
        let loader = ControlledDealsLoader()
        let model = WBCCUDealsRefreshController(loader: { try await loader.load($0) })
        let first = Task { await model.refresh(forceRefresh: true) }
        try await waitForRequest(1, loader: loader)
        await loader.finish(1, with: .success(Self.catalog(1))); await first.value
        for (request, error) in [(2, CancellationError() as any Error), (3, URLError(.cancelled) as any Error)] {
            let task = Task { await model.refresh(forceRefresh: true) }
            try await waitForRequest(request, loader: loader)
            await loader.finish(request, with: .failure(error)); await task.value
            #expect(loadedName(model) == "Fighter 1")
            #expect(model.refreshErrorMessage == nil && !model.isRefreshing)
        }
        let failing = Task { await model.refresh(forceRefresh: true) }
        try await waitForRequest(4, loader: loader)
        await loader.finish(4, with: .failure(URLError(.notConnectedToInternet))); await failing.value
        #expect(loadedName(model) == "Fighter 1" && model.refreshErrorMessage != nil)
        let retry = Task { await model.refresh(forceRefresh: true) }
        try await waitForRequest(5, loader: loader)
        await loader.finish(5, with: .success(Self.catalog(5))); await retry.value
        #expect(loadedName(model) == "Fighter 5" && model.refreshErrorMessage == nil)
    }

    @Test func initialCancellationLeavesRetryAvailableAndInitialFailureIsReported() async throws {
        let loader = ControlledDealsLoader()
        let model = WBCCUDealsRefreshController(loader: { try await loader.load($0) })
        let first = Task { await model.refresh(forceRefresh: true) }
        try await waitForRequest(1, loader: loader)
        await loader.finish(1, with: .failure(CancellationError())); await first.value
        guard case .idle = model.loadState else { Issue.record("Cancelled load must leave an idle retry state"); return }
        #expect(!model.isRefreshing && model.refreshErrorMessage == nil)
        let second = Task { await model.refresh(forceRefresh: true) }
        try await waitForRequest(2, loader: loader)
        await loader.finish(2, with: .failure(URLError(.notConnectedToInternet))); await second.value
        guard case .failed = model.loadState else { Issue.record("A real initial network error must remain visible"); return }
        #expect(!model.isRefreshing)
    }

    private func waitForRequest(_ count: Int, loader: ControlledDealsLoader) async throws {
        while await loader.count < count { try Task.checkCancellation(); await Task.yield() }
    }

    private func loadedName(_ model: WBCCUDealsRefreshController) -> String? {
        guard case let .loaded(deals, _) = model.loadState else { return nil }
        return deals.first?.targetName
    }

    private static func catalog(_ version: Int) -> RSIShipCatalog {
        RSIShipCatalog(ships: [], storeUpgradeOffers: [.init(id: "deal", skuID: 1, title: "Warbond",
            targetShipID: nil, targetShipName: "Fighter \(version)", targetShipMSRPUSD: 110,
            priceUSD: 95, savingsUSD: 15, available: true, unlimitedStock: true, availableStock: nil)])
    }
}

private actor ControlledDealsLoader {
    private(set) var count = 0
    private(set) var startedCancelled: [Bool] = []
    private var pending: [Int: CheckedContinuation<RSIShipCatalog, Error>] = [:]

    func load(_ force: Bool) async throws -> RSIShipCatalog {
        count += 1
        startedCancelled.append(Task.isCancelled)
        let request = count
        return try await withCheckedThrowingContinuation { pending[request] = $0 }
    }

    func finish(_ request: Int, with result: Result<RSIShipCatalog, Error>) {
        pending.removeValue(forKey: request)?.resume(with: result)
    }
}
