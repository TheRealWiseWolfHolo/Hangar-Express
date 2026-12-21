import SwiftUI

struct AppPrivacySettingsView: View {
    let settings: AppPrivacySettings
    @Environment(\.scenePhase) private var phase
    @Environment(\.appPrivacyScene) private var scene
    @State private var authenticator: any AppUnlockAuthenticating
    @State private var task: Task<Void, Never>?
    @State private var attemptID: UUID?
    @State private var errorMessage: String?

    init(settings: AppPrivacySettings) {
        self.settings = settings
        _authenticator = State(initialValue: settings.makeAuthenticator())
    }

    var body: some View {
        Form {
            Section {
                Toggle("Require Unlock", isOn: Binding(
                    get: { settings.isEnabled },
                    set: { requestChange(enabled: $0) }
                ))
                .disabled(attemptID != nil)
                .accessibilityIdentifier("privacy.enabled")
                if attemptID != nil { ProgressView("Verifying…") }
                if settings.isEnabled, let scene {
                    Button("Lock Now") { scene.lockNow() }
                        .accessibilityIdentifier("privacy.lockNow")
                }
            } header: { Text("App Lock") }
            footer: {
                Text("Unlock on return or restart. Uses Face ID, Touch ID, or device passcode.")
            }

            Section {
                NavigationLink {
                    UnlockShipSelectionView(settings: settings)
                } label: {
                    HStack {
                        Text("Unlock Ship")
                        Spacer()
                        Text(settings.unlockShip.title).foregroundStyle(.secondary)
                    }
                }
                .accessibilityLabel(Text("Unlock Ship"))
                .accessibilityValue(Text(settings.unlockShip.title))
                .accessibilityIdentifier("privacy.unlockShip")
                NavigationLink {
                    UnlockColorSelectionView(settings: settings)
                } label: {
                    HStack(spacing: 12) {
                        UnlockShipPreview(ship: settings.unlockShip, color: settings.unlockColor)
                            .frame(width: 28, height: 36)
                            .accessibilityHidden(true)
                        Text("Unlock Color")
                        Spacer()
                        Text(unlockColorTitle).foregroundStyle(.secondary)
                    }
                }
                .accessibilityLabel("Unlock Color")
                .accessibilityValue(unlockColorTitle)
                .accessibilityIdentifier("privacy.unlockColor")
                Toggle("Unlock Animation Speed", isOn: Binding(
                    get: { settings.customUnlockSpeedEnabled },
                    set: { settings.setCustomUnlockSpeedEnabled($0) }
                ))
                .accessibilityIdentifier("privacy.unlockSpeed.enabled")
                if settings.customUnlockSpeedEnabled {
                    HStack {
                        Text("Speed")
                        Spacer()
                        HStack(spacing: 0) {
                            Button { adjustUnlockAnimationSpeed(by: -1) } label: {
                                Image(systemName: "minus").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Slower")
                            .accessibilityIdentifier("privacy.unlockSpeed.slower")
                            .disabled(settings.unlockAnimationSpeed <= AppPrivacySettings.unlockSpeedRange.lowerBound)
                            Text(unlockAnimationSpeedLabel)
                                .monospacedDigit()
                                .frame(minWidth: 48)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("privacy.unlockSpeed.value")
                            Button { adjustUnlockAnimationSpeed(by: 1) } label: {
                                Image(systemName: "plus").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Faster")
                            .accessibilityIdentifier("privacy.unlockSpeed.faster")
                            .disabled(settings.unlockAnimationSpeed >= AppPrivacySettings.unlockSpeedRange.upperBound)
                        }
                        .buttonStyle(.borderless)
                        .background(.quaternary, in: Capsule())
                    }
                }
            } header: { Text("Unlock Animation") }
        }
        .toggleStyle(PrivacySettingsToggleStyle())
        .navigationTitle("Privacy & Security")
        .alert("App Lock", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
        .onChange(of: phase) { _, phase in if phase == .background { cancel() } }
        .onDisappear { cancel() }
    }

    private var unlockColorTitle: String {
        UnlockColorPreset.allCases.first { $0.color == settings.unlockColor }?.title
            ?? AppLocalizer.string("Custom")
    }

    private var unlockAnimationSpeedLabel: String {
        String(format: "%.1f×", settings.unlockAnimationSpeed)
    }

    private func adjustUnlockAnimationSpeed(by step: Int) {
        let tenths = Int((settings.unlockAnimationSpeed * 10).rounded())
        settings.setUnlockAnimationSpeed(Double(tenths + step) / 10)
    }

    private func requestChange(enabled: Bool) {
        guard attemptID == nil, enabled != settings.isEnabled else { return }
        let id = UUID(), generation = scene?.backgroundGeneration, revision = settings.revision
        attemptID = id
        task = Task {
            do {
                try await authenticator.authenticate(reason: AppLocalizer.string("Change App Lock settings."))
                guard !Task.isCancelled, attemptID == id, settings.revision == revision,
                      phase != .background, scene?.backgroundGeneration == generation,
                      scene?.canAcceptAuthentication != false else { finish(id); return }
                settings.apply(enabled: enabled, authorizedSceneID: scene?.sceneID)
            } catch {
                guard attemptID == id else { return }
                if case SensitiveActionAuthorizationError.cancelled = error { }
                else { errorMessage = AppLocalizer.errorDescription(error) }
            }
            finish(id)
        }
    }

    private func finish(_ id: UUID) {
        guard attemptID == id else { return }
        attemptID = nil; task = nil
    }
    private func cancel() {
        attemptID = nil; task?.cancel(); task = nil
        authenticator.cancel()
    }
}

private struct PrivacySettingsToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack {
                configuration.label
                Spacer()
                Toggle(isOn: .constant(configuration.isOn)) { EmptyView() }
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .fixedSize()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
        }
    }
}
