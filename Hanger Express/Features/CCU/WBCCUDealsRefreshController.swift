import Foundation
import Observation

enum WBCCUDealsLoadState {
    case idle
    case loading
    case loaded(deals: [WBCCUDeal], generatedAt: Date?)
    case failed(String)
}

/// Owns the request separately from SwiftUI's transient refresh-gesture task.
/// Only this screen's current request may publish results or errors.
@MainActor @Observable
final class WBCCUDealsRefreshController {
    private let loader: @Sendable (Bool) async throws -> RSIShipCatalog
    private var task: Task<Void, Never>?
    private var requestID: UUID?
    private var isVisible = true
    private(set) var loadState: WBCCUDealsLoadState = .loading
    private(set) var isRefreshing = false
    private(set) var refreshErrorMessage: String?
    private(set) var catalogGeneration: UUID?

    init(loader: @escaping @Sendable (Bool) async throws -> RSIShipCatalog = { forceRefresh in
        try await HostedShipCatalogStore.shared.catalog(using: HostedShipCatalogClient(), forceRefresh: forceRefresh)
    }) {
        self.loader = loader
    }

    func refresh(forceRefresh: Bool) async {
        // SwiftUI can invoke a refresh with a cancelled gesture task. Visibility,
        // not that caller's cancellation flag, owns the lifetime of this request.
        guard isVisible else { return }
        if let task { await task.value; return }
        let id = UUID()
        requestID = id
        isRefreshing = true
        refreshErrorMessage = nil
        if case .idle = loadState { loadState = .loading }
        let active = Task { @MainActor [weak self, loader] in
            defer {
                if let self, self.requestID == id {
                    self.task = nil
                    self.requestID = nil
                    self.isRefreshing = false
                }
            }
            do {
                let catalog = try await loader(forceRefresh)
                guard let self, self.requestID == id, !Task.isCancelled else { return }
                self.loadState = .loaded(deals: WBCCUDeal.makeDeals(from: catalog), generatedAt: catalog.generatedAt)
                self.catalogGeneration = id
            } catch {
                guard let self, self.requestID == id, !Task.isCancelled else { return }
                let native = error as NSError
                if error is CancellationError || (native.domain == NSURLErrorDomain && native.code == NSURLErrorCancelled) {
                    if case .loading = self.loadState { self.loadState = .idle }
                    return
                }
                if case .loaded = self.loadState {
                    self.refreshErrorMessage = AppLocalizer.errorDescription(error)
                } else {
                    self.loadState = .failed(AppLocalizer.errorDescription(error))
                }
            }
        }
        task = active
        await active.value
    }

    func dismissError() { refreshErrorMessage = nil }

    func activate() { isVisible = true }
    func deactivate() { isVisible = false; cancel() }

    func cancel() {
        requestID = nil
        task?.cancel()
        task = nil
        isRefreshing = false
        if case .loading = loadState { loadState = .idle }
    }
}
