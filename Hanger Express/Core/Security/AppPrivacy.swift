import Foundation
import LocalAuthentication
import Observation

@MainActor
protocol AppUnlockAuthenticating: AnyObject {
    func authenticate(reason: String) async throws
    func cancel()
}

@MainActor
final class DeviceOwnerAppUnlockAuthenticator: AppUnlockAuthenticating {
    private var context: LAContext?
    private var pending: CheckedContinuation<Void, Error>?
    private var attemptID: UUID?

    func authenticate(reason: String) async throws {
        cancel()
        try Task.checkCancellation()
        let context = LAContext(), id = UUID()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            throw SensitiveActionAuthorizationError.unavailable(AppLocalizer.string("Enable Face ID, Touch ID, or a device passcode in system settings to use App Lock."))
        }
        self.context = context; attemptID = id
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                pending = continuation
                // Let iOS try biometrics and offer its secure device-passcode fallback.
                context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, error in
                    Task { @MainActor [weak self] in
                        guard let self, self.attemptID == id, let reply = self.pending else { return }
                        self.pending = nil; self.context = nil; self.attemptID = nil
                        if success { reply.resume() }
                        else if let code = (error as? LAError)?.code,
                                [.userCancel, .systemCancel, .appCancel, .notInteractive].contains(code) {
                            reply.resume(throwing: SensitiveActionAuthorizationError.cancelled)
                        } else {
                            reply.resume(throwing: SensitiveActionAuthorizationError.failed(
                                error?.localizedDescription ?? AppLocalizer.string("Identity verification failed.")))
                        }
                    }
                }
            }
        } onCancel: { Task { @MainActor [weak self] in if self?.attemptID == id { self?.cancel() } } }
    }

    func cancel() {
        let reply = pending
        pending = nil; attemptID = nil
        context?.invalidate(); context = nil
        reply?.resume(throwing: SensitiveActionAuthorizationError.cancelled)
    }
}

@MainActor @Observable
final class AppPrivacySettings {
    nonisolated static let enabledKey = "privacy.appLock.enabled.v1"
    nonisolated static let customUnlockSpeedKey = "developer.unlockAnimation.customSpeed.v1"
    nonisolated static let unlockSpeedKey = "developer.unlockAnimation.speed.v1"
    nonisolated static let unlockSpeedRange = 0.3...2.0
    nonisolated static let unlockShipKey = "developer.unlockAnimation.ship.v1"
    nonisolated static let unlockColorKey = "developer.unlockAnimation.color.v1"
    private let defaults: UserDefaults
    private(set) var isEnabled: Bool
    private(set) var revision: UInt64 = 0
    private(set) var authorizedSceneID: UUID?
    private(set) var customUnlockSpeedEnabled: Bool
    private(set) var unlockAnimationSpeed: Double
    private(set) var unlockShip: UnlockAnimationShip
    private(set) var unlockColor: UnlockAnimationColor

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let value = defaults.object(forKey: Self.enabledKey)
        isEnabled = value as? Bool ?? (value != nil)
        customUnlockSpeedEnabled = defaults.object(forKey: Self.customUnlockSpeedKey) as? Bool ?? false
        unlockAnimationSpeed = Self.resolvedUnlockSpeed(defaults.object(forKey: Self.unlockSpeedKey) as? Double ?? 1)
        unlockShip = UnlockAnimationShip(rawValue: defaults.string(forKey: Self.unlockShipKey) ?? "") ?? .arrow
        unlockColor = UnlockAnimationColor(hex: defaults.string(forKey: Self.unlockColorKey) ?? "") ?? .white
    }

    var effectiveUnlockAnimationSpeed: Double { customUnlockSpeedEnabled ? unlockAnimationSpeed : 1 }

    func setUnlockShip(_ ship: UnlockAnimationShip) {
        unlockShip = ship
        defaults.set(ship.rawValue, forKey: Self.unlockShipKey)
    }

    func setUnlockColor(_ color: UnlockAnimationColor) {
        unlockColor = color
        defaults.set(color.hex, forKey: Self.unlockColorKey)
    }

    func setCustomUnlockSpeedEnabled(_ enabled: Bool) {
        customUnlockSpeedEnabled = enabled
        defaults.set(enabled, forKey: Self.customUnlockSpeedKey)
    }

    func setUnlockAnimationSpeed(_ speed: Double) {
        unlockAnimationSpeed = Self.resolvedUnlockSpeed(speed)
        defaults.set(unlockAnimationSpeed, forKey: Self.unlockSpeedKey)
    }

    private static func resolvedUnlockSpeed(_ speed: Double) -> Double {
        guard speed.isFinite else { return 1 }
        return min(unlockSpeedRange.upperBound, max(unlockSpeedRange.lowerBound, speed))
    }

    func apply(enabled: Bool, authorizedSceneID: UUID?) {
        defaults.set(enabled, forKey: Self.enabledKey)
        self.isEnabled = enabled
        self.authorizedSceneID = authorizedSceneID
        revision &+= 1
    }

    var locale: Locale {
        AppLanguage.resolved(from: defaults.string(forKey: AppLanguage.storageKey) ?? AppLanguage.system.rawValue).locale
    }

    func makeAuthenticator() -> any AppUnlockAuthenticating {
        #if HANGAR_BENCHMARKS
        if BenchmarkDashboardView.requestedSize != nil,
           ProcessInfo.processInfo.environment["HANGAR_PRIVACY_UI_FIXTURE"] == "1" {
            return PrivacyFixtureAuthenticator()
        }
        #endif
        return DeviceOwnerAppUnlockAuthenticator()
    }
}

@MainActor @Observable
final class AppPrivacySceneController {
    enum Phase { case active, inactive, background }
    let sceneID = UUID()
    let settings: AppPrivacySettings
    private let authenticator: any AppUnlockAuthenticating
    private var seenRevision: UInt64
    private var attemptID: UUID?
    private var unlockTask: Task<Void, Never>?
    private(set) var phase: Phase = .inactive
    private(set) var isLocked: Bool
    private(set) var isAuthenticating = false
    private(set) var protectedDataAvailable = true
    private(set) var backgroundGeneration: UInt64 = 0
    private(set) var errorMessage: String?
    private(set) var hasAttemptedUnlock = false
    // A presentation ticket only; never used to authorize access.
    private(set) var unlockTransitionID: UUID?
    private(set) var isUnlockTransitionInProgress = false
    @ObservationIgnored var presentationChanged: (@MainActor () -> Void)?

    init(settings: AppPrivacySettings, authenticator: (any AppUnlockAuthenticating)? = nil) {
        self.settings = settings; self.authenticator = authenticator ?? settings.makeAuthenticator()
        self.seenRevision = settings.revision
        isLocked = settings.isEnabled
    }

    var isCovered: Bool { phase != .active || isLocked || !protectedDataAvailable }
    var isActive: Bool { phase == .active }
    var canAcceptAuthentication: Bool { phase != .background && protectedDataAvailable }
    var defersTranslationAnimations: Bool { isCovered || isUnlockTransitionInProgress }

    func completeUnlockTransition(_ id: UUID) {
        guard unlockTransitionID == id, !isCovered else { return }
        isUnlockTransitionInProgress = false
    }

    func setPhase(_ phase: Phase) {
        self.phase = phase
        switch phase {
        case .inactive:
            // System authentication sheets can deactivate a scene. Cover them
            // without counting that interruption as leaving the app.
            break
        case .background:
            unlockTransitionID = nil
            isUnlockTransitionInProgress = false
            if settings.isEnabled { isLocked = true }
            hasAttemptedUnlock = false
            errorMessage = nil
            backgroundGeneration &+= 1
            cancelUnlock()
        case .active:
            settingsChanged()
        }
        presentationChanged?()
        unlockAutomaticallyIfNeeded()
    }

    func setProtectedDataAvailable(_ available: Bool) {
        protectedDataAvailable = available
        if !available {
            unlockTransitionID = nil
            isUnlockTransitionInProgress = false
            backgroundGeneration &+= 1; cancelUnlock()
            if settings.isEnabled { isLocked = true }
            hasAttemptedUnlock = false
            errorMessage = nil
        }
        presentationChanged?()
        unlockAutomaticallyIfNeeded()
    }

    func settingsChanged() {
        guard seenRevision != settings.revision else { return }
        seenRevision = settings.revision
        unlockTransitionID = nil
        isUnlockTransitionInProgress = false
        cancelUnlock()
        isLocked = settings.isEnabled && settings.authorizedSceneID != sceneID
        hasAttemptedUnlock = false
        errorMessage = nil
        presentationChanged?()
        unlockAutomaticallyIfNeeded()
    }

    func lockNow() {
        guard settings.isEnabled else { return }
        unlockTransitionID = nil
        isUnlockTransitionInProgress = false
        cancelUnlock(); isLocked = true; errorMessage = nil; hasAttemptedUnlock = false
        presentationChanged?()
        unlockAutomaticallyIfNeeded()
    }

    func unlock() {
        guard isActive, protectedDataAvailable, settings.isEnabled, isLocked, !isAuthenticating else { return }
        let id = UUID(), generation = backgroundGeneration
        attemptID = id; isAuthenticating = true; errorMessage = nil; hasAttemptedUnlock = true
        presentationChanged?()
        unlockTask = Task { [weak self] in
            guard let self else { return }
            guard !Task.isCancelled, attemptID == id else { return }
            // Activation can change before this task starts. Wait for the next
            // active notification rather than presenting into an inactive scene.
            guard isActive else {
                hasAttemptedUnlock = false
                finishUnlock(id)
                return
            }
            do {
                try await authenticator.authenticate(reason: AppLocalizer.string("Unlock Hangar Express."))
                guard !Task.isCancelled, attemptID == id, backgroundGeneration == generation,
                      canAcceptAuthentication, settings.isEnabled else { return }
                isUnlockTransitionInProgress = true
                isLocked = false
                unlockTransitionID = id
            } catch {
                guard attemptID == id else { return }
                if case SensitiveActionAuthorizationError.cancelled = error { errorMessage = nil }
                else { errorMessage = error.localizedDescription }
            }
            finishUnlock(id)
        }
    }

    func detach() {
        unlockTransitionID = nil
        isUnlockTransitionInProgress = false
        cancelUnlock()
        if settings.isEnabled { isLocked = true }
        hasAttemptedUnlock = false
        phase = .inactive
        presentationChanged = nil
    }

    private func cancelUnlock() {
        attemptID = nil; unlockTask?.cancel(); unlockTask = nil
        authenticator.cancel(); isAuthenticating = false
    }

    private func unlockAutomaticallyIfNeeded() {
        // Cancelling the system sheet must not immediately reopen it. Only a
        // new lock cycle or an explicit retry may start another attempt.
        guard !hasAttemptedUnlock else { return }
        unlock()
    }

    private func finishUnlock(_ id: UUID) {
        guard attemptID == id else { return }
        attemptID = nil; isAuthenticating = false; unlockTask = nil
        presentationChanged?()
    }
}

#if HANGAR_BENCHMARKS
@MainActor private final class PrivacyFixtureAuthenticator: AppUnlockAuthenticating {
    private var count = 0
    func authenticate(reason: String) async throws {
        count += 1
        if count == 1 { throw SensitiveActionAuthorizationError.cancelled }
    }
    func cancel() {}
}
#endif
