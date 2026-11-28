import SwiftUI
import Translation

struct TranslationModelDownloadsView: View {
    let onInstalled: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var controller: TranslationModelDownloadsController
    @State private var configuration: TranslationSession.Configuration?
    // Keep the injected preparation and status loader on the same lifetime when
    // SwiftUI reconstructs this view (the system session is used in production).
    @State private var prepareOverride: (@MainActor @Sendable () async throws -> Void)?

    init(onInstalled: @escaping () -> Void) {
        self.onInstalled = onInstalled
        #if DEBUG || HANGAR_BENCHMARKS
        if BenchmarkDashboardView.requestedSize != nil,
           let scenario = ProcessInfo.processInfo.environment["HANGAR_TRANSLATION_MODEL_UI_FIXTURE"] {
            let fixture = TranslationModelDownloadFixture(scenario: scenario)
            _controller = State(initialValue: TranslationModelDownloadsController(statusLoader: { fixture.checkStatus() }))
            _prepareOverride = State(initialValue: { @MainActor @Sendable in try fixture.prepare() })
            return
        }
        #endif
        _controller = State(initialValue: TranslationModelDownloadsController())
        _prepareOverride = State(initialValue: nil)
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Languages") { Text("English → Simplified Chinese") }
                HStack {
                    Text("Model Status")
                    Spacer()
                    if controller.isPreparing || controller.isChecking {
                        ProgressView().accessibilityLabel(controller.isPreparing ? "Preparing download" : "Checking model")
                    } else {
                        if controller.status == .installed {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                                .accessibilityHidden(true)
                        }
                        Text(LocalizedStringKey(statusTitle)).foregroundStyle(.secondary)
                            .accessibilityIdentifier("translationModel.status")
                    }
                }
                if controller.status == .downloadRequired {
                    Button("Download Model", systemImage: "arrow.down.circle", action: download)
                        .accessibilityIdentifier("translationModel.download")
                        .disabled(controller.isPreparing || controller.isChecking)
                }
                Button("Check Status", systemImage: "arrow.clockwise") {
                    Task { await checkStatus() }
                }
                .accessibilityIdentifier("translationModel.check")
                .disabled(controller.isPreparing || controller.isChecking)
            } footer: {
                Text("Apple manages these shared language models. To remove them, use iOS Settings → Apps → Translate → Downloaded Languages.")
            }
            if let message = controller.message {
                Section { Text(LocalizedStringKey(message)).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Translation Model")
        .navigationBarTitleDisplayMode(.inline)
        .task { await checkStatus() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task { await checkStatus() }
            case .inactive:
                controller.suspendStatus()
            case .background:
                configuration = nil
                controller.cancel()
            @unknown default: break
            }
        }
        .translationTask(configuration) { session in
            let installed = await controller.prepare { try await session.prepareTranslation() }
            // Release the download-capable session instead of holding it for
            // the remaining lifetime of this page.
            configuration = nil
            if installed { onInstalled() }
        }
        .onDisappear {
            configuration = nil
            controller.cancel()
        }
    }

    private var statusTitle: String {
        switch controller.status {
        case .installed: "Ready Offline"
        case .downloadRequired: "Not Downloaded"
        case .unavailable: "Unavailable on This Device"
        case .timedOut, .verificationFailed: "Unable to Check"
        case nil: "Checking model"
        }
    }

    private func checkStatus() async {
        let previousStatus = controller.status
        await controller.checkStatus()
        if previousStatus == .downloadRequired, controller.status == .installed, !Task.isCancelled {
            onInstalled()
        }
    }

    private func download() {
        guard controller.beginPreparation() else { return }
        if let prepareOverride {
            Task {
                if await controller.prepare(using: prepareOverride) { onInstalled() }
            }
        } else if configuration != nil {
            configuration?.invalidate()
        } else {
            configuration = TranslationSession.Configuration(
                source: Locale.Language(identifier: "en"),
                target: Locale.Language(identifier: "zh-Hans")
            )
        }
    }
}

#if DEBUG || HANGAR_BENCHMARKS
@MainActor
private final class TranslationModelDownloadFixture {
    let scenario: String
    var status: TranslationModelInstallStatus
    private var checks = 0

    init(scenario: String) {
        self.scenario = scenario
        status = scenario == "unavailable" ? .unavailable : scenario == "removed" ? .installed : .downloadRequired
    }

    func checkStatus() -> TranslationModelInstallStatus {
        checks += 1
        if scenario == "removed", checks > 1 { status = .downloadRequired }
        return status
    }

    func prepare() throws {
        if scenario == "failed" { throw URLError(.notConnectedToInternet) }
        status = .installed
    }
}
#endif
