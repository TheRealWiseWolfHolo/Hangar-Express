import Foundation

/// Limits complete image pipelines, including data waiting to decode. Limiting
/// only network connections would still allow completed response buffers to pile up.
actor ResourceGate {
    private var available: Int
    private var queue: [UUID] = []
    private var waiters: [UUID: CheckedContinuation<Void, Error>] = [:]

    init(limit: Int) { available = max(1, limit) }

    func acquire() async throws {
        try Task.checkCancellation()
        if available > 0 { available -= 1; return }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                if Task.isCancelled { continuation.resume(throwing: CancellationError()); return }
                queue.append(id); waiters[id] = continuation
            }
        } onCancel: { Task { await self.cancel(id) } }
        if Task.isCancelled { release(); throw CancellationError() }
    }

    func release() {
        while !queue.isEmpty {
            if let waiter = waiters.removeValue(forKey: queue.removeFirst()) { waiter.resume(); return }
        }
        available += 1
    }

    private func cancel(_ id: UUID) {
        queue.removeAll { $0 == id }
        waiters.removeValue(forKey: id)?.resume(throwing: CancellationError())
    }
}
