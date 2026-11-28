import Foundation
import Observation

@MainActor @Observable
final class TranslationModelDownloadsController {
    private(set) var status: TranslationModelInstallStatus?
    private(set) var isChecking = false
    private(set) var isPreparing = false
    private(set) var message: String?
    private var generation = 0
    private let statusLoader: @MainActor () async -> TranslationModelInstallStatus

    init(statusLoader: @escaping @MainActor () async -> TranslationModelInstallStatus = {
        await OnDeviceHangarItemTranslationService.shared.translationModelStatus(for: .simplifiedChinese)
    }) {
        self.statusLoader = statusLoader
    }

    func checkStatus() async {
        guard !isChecking, !isPreparing else { return }
        generation &+= 1
        let request = generation
        isChecking = true
        let result = await statusLoader()
        guard request == generation else { return }
        isChecking = false
        guard !Task.isCancelled else { return }
        status = result
        if result == .installed { message = nil }
    }

    func beginPreparation() -> Bool {
        guard !isChecking, !isPreparing, status == .downloadRequired else { return false }
        generation &+= 1
        isPreparing = true
        message = nil
        return true
    }

    /// Preparation can return while a system download is still running. Only an
    /// installed availability result is sufficient to resume app translation.
    func prepare(using operation: () async throws -> Void) async -> Bool {
        guard isPreparing else { return false }
        let request = generation
        defer { if request == generation { isPreparing = false } }
        do {
            try await operation()
            guard request == generation, !Task.isCancelled else { return false }
            let result = await statusLoader()
            guard request == generation, !Task.isCancelled else { return false }
            status = result
            if result == .downloadRequired {
                message = "Download requested. Check status when it finishes."
            }
            return result == .installed
        } catch {
            guard request == generation, !Task.isCancelled else { return false }
            let nsError = error as NSError
            if !(error is CancellationError),
               !(nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled) {
                message = "Model download did not finish. Try again."
            }
            return false
        }
    }

    func cancel() {
        generation &+= 1
        isChecking = false
        isPreparing = false
        status = nil
        message = nil
    }

    func suspendStatus() {
        // Keep Apple's visible approval/download operation alive while a system
        // prompt makes the scene inactive. A backgrounded page uses cancel().
        guard !isPreparing else { return }
        status = nil
        message = nil
        generation &+= 1
        isChecking = false
    }
}
