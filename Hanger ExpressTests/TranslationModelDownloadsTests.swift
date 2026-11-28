import Foundation
import Testing
import Translation
@testable import Hanger_Express

@MainActor @Suite(.timeLimit(.minutes(1)))
struct TranslationModelDownloadsTests {
    @Test func rechecksSystemStorageAfterModelRemoval() async {
        let storage = ModelStorageFixture(installed: true)
        let controller = TranslationModelDownloadsController { storage.installed ? .installed : .downloadRequired }
        await controller.checkStatus()
        #expect(controller.status == .installed)
        #expect(!controller.beginPreparation())
        storage.installed = false
        await controller.checkStatus()
        #expect(controller.status == .downloadRequired)
        #expect(controller.beginPreparation())
        #expect(!controller.beginPreparation())
    }

    @Test func downloadMustActuallyBeInstalledBeforeReportingReady() async {
        let controller = TranslationModelDownloadsController { .downloadRequired }
        await controller.checkStatus()
        #expect(controller.beginPreparation())
        let ready = await controller.prepare { }
        #expect(!ready)
        #expect(controller.status == .downloadRequired)
        #expect(controller.message == "Download requested. Check status when it finishes.")
        #expect(!controller.isPreparing)
    }

    @Test func successfulPreparationRechecksAndMarksReady() async {
        let storage = ModelStorageFixture(installed: false)
        let controller = TranslationModelDownloadsController { storage.installed ? .installed : .downloadRequired }
        await controller.checkStatus()
        #expect(controller.beginPreparation())
        let ready = await controller.prepare { storage.installed = true }
        #expect(ready)
        #expect(controller.status == .installed)
        #expect(controller.message == nil)
        #expect(!controller.isPreparing)
    }

    @Test func failedDownloadCanRetryAndCancellationIsSilent() async {
        let controller = TranslationModelDownloadsController { .downloadRequired }
        await controller.checkStatus()
        #expect(controller.beginPreparation())
        #expect(await !controller.prepare { throw URLError(.notConnectedToInternet) })
        #expect(controller.message == "Model download did not finish. Try again.")
        #expect(controller.beginPreparation())
        #expect(await !controller.prepare { throw CancellationError() })
        #expect(controller.message == nil)
        #expect(controller.beginPreparation())
        #expect(await !controller.prepare { throw URLError(.cancelled) })
        #expect(controller.message == nil)
    }

    @Test func leavingPageFencesLateDownloadResult() async {
        let storage = ModelStorageFixture(installed: false)
        let controller = TranslationModelDownloadsController { storage.installed ? .installed : .downloadRequired }
        await controller.checkStatus()
        #expect(controller.beginPreparation())
        let ready = await controller.prepare {
            controller.cancel()
            storage.installed = true
        }
        #expect(!ready)
        #expect(controller.status == nil)
        #expect(!controller.isPreparing)
        await controller.checkStatus()
        #expect(controller.status == .installed)
    }

    @Test(arguments: [TranslationModelInstallStatus.unavailable, .timedOut, .verificationFailed])
    func cannotDownloadWhenAvailabilityIsUnknownOrUnsupported(status: TranslationModelInstallStatus) async {
        let controller = TranslationModelDownloadsController { status }
        await controller.checkStatus()
        #expect(controller.status == status)
        #expect(!controller.beginPreparation())
        #expect(await !controller.prepare { Issue.record("Unexpected preparation") })
    }
    @Test func availableAssetsDoNotProveOfflineEngineReadiness() async {
        let result = await TranslationModelReadiness.confirmedStatus(reported: .installed) {
            throw TranslationError.notInstalled
        }
        #expect(result == .downloadRequired)
    }

    @Test func onlyASuccessfulInstalledOnlyProbeConfirmsReadiness() async {
        #expect(await TranslationModelReadiness.confirmedStatus(reported: .installed, probe: {}) == .installed)
        #expect(await TranslationModelReadiness.confirmedStatus(reported: .installed) {
            throw URLError(.unknown)
        } == .verificationFailed)
    }

    @Test(arguments: [TranslationModelInstallStatus.downloadRequired, .unavailable, .timedOut])
    func unavailableAssetsNeverStartAProbe(status: TranslationModelInstallStatus) async {
        #expect(await TranslationModelReadiness.confirmedStatus(reported: status) {
            Issue.record("Probe should not run for assets that aren't installed")
        } == status)
    }

    @Test func freshManagementChecksBypassInstalledStatusCache() async {
        let storage = ReadinessStatusSequence()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let service = OnDeviceHangarItemTranslationService(directoryURL: directory, modelStatusLoader: { locale, verify in
            #expect(locale == "zh-Hans")
            #expect(verify)
            return await storage.next()
        })
        await service.prepareCache()
        #expect(await service.translationModelStatus(for: .simplifiedChinese) == .installed)
        #expect(await service.translationModelStatus(for: .simplifiedChinese) == .downloadRequired)
    }

    @Test func returnFromAnotherAppCannotAcceptAnOldReadyResult() async {
        let loader = ControlledModelStatus()
        let controller = TranslationModelDownloadsController { await loader.load() }
        let oldCheck = Task { await controller.checkStatus() }
        await loader.waitForRequests(1)
        controller.suspendStatus()
        #expect(controller.status == nil)
        #expect(!controller.isChecking)
        let currentCheck = Task { await controller.checkStatus() }
        await loader.waitForRequests(2)
        loader.finish(1, with: .downloadRequired)
        await currentCheck.value
        loader.finish(0, with: .installed)
        await oldCheck.value
        #expect(controller.status == .downloadRequired)
        #expect(!controller.isChecking)
    }

    @Test func systemDownloadPromptInactivityDoesNotCancelPreparation() async {
        let storage = ModelStorageFixture(installed: false)
        let controller = TranslationModelDownloadsController { storage.installed ? .installed : .downloadRequired }
        await controller.checkStatus()
        #expect(controller.beginPreparation())
        let ready = await controller.prepare {
            controller.suspendStatus()
            #expect(controller.isPreparing)
            storage.installed = true
        }
        #expect(ready)
        #expect(controller.status == .installed)
    }

}

@MainActor
private final class ModelStorageFixture {
    var installed: Bool
    init(installed: Bool) { self.installed = installed }
}

private actor ReadinessStatusSequence {
    private var calls = 0
    func next() -> TranslationModelInstallStatus {
        calls += 1
        return calls == 1 ? .installed : .downloadRequired
    }
}

@MainActor
private final class ControlledModelStatus {
    private var pending: [Int: CheckedContinuation<TranslationModelInstallStatus, Never>] = [:]
    private var count = 0
    private var waiter: (count: Int, continuation: CheckedContinuation<Void, Never>)?

    func load() async -> TranslationModelInstallStatus {
        await withCheckedContinuation { continuation in
            pending[count] = continuation
            count += 1
            if let waiter, count >= waiter.count {
                self.waiter = nil
                waiter.continuation.resume()
            }
        }
    }

    func waitForRequests(_ count: Int) async {
        if self.count >= count { return }
        await withCheckedContinuation { waiter = (count, $0) }
    }

    func finish(_ index: Int, with status: TranslationModelInstallStatus) {
        pending.removeValue(forKey: index)?.resume(returning: status)
    }
}
