import SwiftUI
import UIKit

struct RootView: View {
    let appModel: AppModel
    @State private var didCopyRefreshDebugReport = false

    var body: some View {
        ZStack {
            Group {
                if appModel.session == nil {
                    PlanningLandingView(appModel: appModel)
                } else {
                    switch appModel.loadState {
                    case .idle where appModel.startupActivity != nil:
                        Color(uiColor: .systemBackground)
                    case .idle, .loading:
                        NavigationStack {
                            VStack(spacing: 24) {
                                if !appModel.concurrentRefreshEntries.isEmpty {
                                    ConcurrentRefreshProgressStrip(entries: appModel.concurrentRefreshEntries)
                                } else {
                                    RefreshProgressCard(progress: appModel.refreshProgress ?? fallbackProgress)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding()
                            .navigationTitle("Loading")
                        }
                    case let .loaded(snapshot):
                        DashboardTabView(appModel: appModel, snapshot: snapshot)
                    case let .failed(message):
                        NavigationStack {
                            VStack(alignment: .leading, spacing: 16) {
                                Text("Refresh failed")
                                    .font(.title2.bold())
                                Text(message)
                                    .foregroundStyle(.secondary)

                                VStack(spacing: 12) {
                                    Button("Try Again") {
                                        Task {
                                            await appModel.refresh()
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)

                                    Button("Copy Logs") {
                                        copyRefreshDebugReport(errorMessage: message)
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                            .padding()
                            .navigationTitle("Connection")
                        }
                    }
                }
            }

            .id(appModel.accountContextGeneration)
        }
        .overlay(alignment: .topTrailing) {
            StartupBanner(appModel: appModel)
                .allowsHitTesting(false)
        }
        .alert("Refresh Debug Report Copied", isPresented: $didCopyRefreshDebugReport) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Review before sharing.")
        }
    }

    private var fallbackProgress: RefreshProgress {
        RefreshProgress(
            stage: .preparingSession,
            stepNumber: 1,
            stepCount: 4,
            detail: AppLocalizer.string("Starting the hangar refresh."),
            completedUnitCount: 0,
            totalUnitCount: nil
        )
    }

    private func copyRefreshDebugReport(errorMessage: String? = nil) {
        let report = RefreshDebugReportBuilder.build(
            entries: appModel.refreshDiagnostics.entries,
            scope: appModel.lastRefreshErrorScope,
            errorMessage: errorMessage ?? appModel.lastRefreshErrorMessage
        )

        guard !report.isEmpty else {
            return
        }

        DiagnosticPrivacy.copy(report)
        didCopyRefreshDebugReport = true
    }
}

private struct StartupBanner: View {
    let appModel: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Phase: Equatable {
        case loading
        case preparingInventory
        case ready

        var title: String {
            switch self {
            case .loading: AppLocalizer.string("Loading")
            case .preparingInventory: AppLocalizer.string("Preparing inventory...")
            case .ready: AppLocalizer.string("Ready")
            }
        }
    }

    private var preparingInventory: Bool {
        appModel.isPreparingInventoryPresentation && appModel.selectedTab != .account
    }

    private var phase: Phase? {
        // A full refresh already has its own detailed progress display.
        guard !appModel.refreshPresentation.isVisible, appModel.transientBanner == nil,
              appModel.lastRefreshErrorMessage == nil else { return nil }
        if let activity = appModel.startupActivity {
            return activity.isComplete && !preparingInventory ? .ready : .loading
        }
        return preparingInventory ? .preparingInventory : nil
    }

    var body: some View {
        let status = phase
        // Wait for the inventory before starting the success timer.
        let completedID = appModel.startupActivity.flatMap { $0.isComplete && !preparingInventory ? $0.id : nil }
        ZStack {
            if let status {
                pill(status)
                    .transition(reduceMotion ? .opacity : .offset(y: -12).combined(with: .opacity))
            }
        }
        // Leave the navigation controls clear without changing the content's safe area.
        .padding(.trailing, 16)
        .padding(.top, 56)
        .animation(reduceMotion || status == nil ? .easeOut(duration: 0.13) : .spring(duration: 0.26, bounce: 0.12),
                   value: status)
        .task(id: completedID) {
            guard let completedID else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, appModel.startupActivity?.id == completedID else { return }
            appModel.startupActivity = nil
        }
    }

    private func pill(_ status: Phase) -> some View {
        HStack(spacing: 9) {
            ZStack {
                if status == .ready {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.mint)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.65).combined(with: .opacity))
                } else {
                    ProgressView().controlSize(.small).tint(.cyan)
                        .transition(.opacity)
                }
            }
            .frame(width: 20, height: 20)
            Text(verbatim: status.title)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 13)
        .background(.regularMaterial, in: Capsule())
        .overlay {
            Capsule().strokeBorder((status == .ready ? Color.mint : Color.cyan).opacity(0.32))
        }
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: status.title))
        .accessibilityIdentifier(status == .ready ? "startup.ready" : "startup.loading")
    }
}
