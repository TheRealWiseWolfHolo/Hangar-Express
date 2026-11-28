import Foundation
import Testing
@testable import Hanger_Express

@MainActor @Suite(.timeLimit(.minutes(1)))
struct AppPrivacyTests {
    let resources = TestResources()
    private func settings() -> AppPrivacySettings { AppPrivacySettings(defaults: resources.defaults) }

    @Test func previewsAreCoveredWithoutOptingIntoLockAndColdLaunchRequiresUnlockWhenEnabled() {
        let settings = settings()
        let scene = AppPrivacySceneController(settings: settings, authenticator: PendingUnlock())
        #expect(!settings.isEnabled && scene.isCovered)
        scene.setPhase(.active)
        #expect(!scene.isCovered)
        scene.setPhase(.inactive)
        #expect(scene.isCovered && !scene.isLocked)
        settings.apply(enabled: true, authorizedSceneID: scene.sceneID)
        scene.settingsChanged(); scene.setPhase(.active)
        #expect(!scene.isCovered)
        let restarted = AppPrivacySceneController(settings: settings, authenticator: PendingUnlock())
        restarted.setPhase(.active)
        #expect(restarted.isLocked && restarted.isCovered)
        #expect(restarted.isAuthenticating)
        scene.detach(); restarted.detach()
    }

    @Test func everyBackgroundAndDeviceLockRequiresUnlock() {
        let settings = settings()
        let scene = AppPrivacySceneController(settings: settings, authenticator: PendingUnlock())
        settings.apply(enabled: true, authorizedSceneID: scene.sceneID)
        scene.settingsChanged(); scene.setPhase(.active)
        #expect(!scene.isLocked)
        scene.setPhase(.background); scene.setPhase(.active)
        #expect(scene.isLocked)
        settings.apply(enabled: true, authorizedSceneID: scene.sceneID)
        scene.settingsChanged()
        scene.setProtectedDataAvailable(false)
        #expect(scene.isLocked && scene.isCovered)
        scene.setProtectedDataAvailable(true)
        #expect(scene.isLocked && scene.isAuthenticating)
        scene.detach()
    }

    @Test func systemAuthenticationInactiveTransitionDoesNotInvalidateSuccess() async throws {
        let settings = settings(), auth = PendingUnlock()
        settings.apply(enabled: true, authorizedSceneID: nil)
        let scene = AppPrivacySceneController(settings: settings, authenticator: auth)
        scene.setPhase(.active)
        try await auth.started.wait()
        let generation = scene.backgroundGeneration
        scene.setPhase(.inactive)
        #expect(scene.isCovered && scene.isAuthenticating)
        auth.finish(.success(()))
        try await settle { !scene.isAuthenticating }
        #expect(!scene.isLocked && scene.isCovered && scene.backgroundGeneration == generation)
        #expect(scene.unlockTransitionID != nil)
        scene.setPhase(.active)
        #expect(!scene.isCovered)
        #expect(auth.attempts == 1)
        scene.detach()
    }

    @Test func cancellationAndLateSuccessCannotUnlockAfterBackgroundOrDeviceLock() async throws {
        for deviceLock in [false, true] {
            let settings = settings(), auth = PendingUnlock()
            auth.ignoresCancellation = true
            settings.apply(enabled: true, authorizedSceneID: nil)
            let scene = AppPrivacySceneController(settings: settings, authenticator: auth)
            scene.setPhase(.active); try await auth.started.wait()
            if deviceLock { scene.setProtectedDataAvailable(false) } else { scene.setPhase(.background) }
            #expect(scene.isLocked && !scene.isAuthenticating)
            // Deliberately emulate an authenticator which ignores cancellation.
            auth.finish(.success(()))
            await Task.yield()
            #expect(scene.unlockTransitionID == nil)
            scene.setProtectedDataAvailable(true); scene.setPhase(.active)
            #expect(scene.isLocked && scene.isCovered)
            // Cancel before the replacement task starts.
            scene.detach()
        }
    }

    @Test func cancelledAndFailedAuthenticationNeverBypassesLock() async throws {
        let settings = settings(), auth = PendingUnlock()
        settings.apply(enabled: true, authorizedSceneID: nil)
        let scene = AppPrivacySceneController(settings: settings, authenticator: auth)
        scene.setPhase(.active); try await auth.started.wait()
        auth.finish(.failure(SensitiveActionAuthorizationError.cancelled))
        try await settle { !scene.isAuthenticating }
        #expect(scene.isLocked && scene.errorMessage == nil)
        #expect(scene.unlockTransitionID == nil)
        scene.setPhase(.inactive); scene.setPhase(.active); scene.setPhase(.active)
        await Task.yield()
        #expect(auth.attempts == 1 && !scene.isAuthenticating)
        scene.unlock(); try await settle { auth.pending != nil }
        auth.finish(.failure(SensitiveActionAuthorizationError.unavailable("Unavailable fixture")))
        try await settle { !scene.isAuthenticating }
        #expect(scene.isLocked && scene.errorMessage == "Unavailable fixture")
        #expect(scene.unlockTransitionID == nil)
        scene.setPhase(.inactive); scene.setPhase(.active)
        await Task.yield()
        #expect(auth.attempts == 2 && !scene.isAuthenticating)
        scene.detach()
    }

    @Test func settingsAuthorizationAppliesOnlyToItsSceneAndDetachCancelsOnlyLocalUnlock() async throws {
        let settings = settings(), auth = PendingUnlock()
        auth.ignoresCancellation = true
        let first = AppPrivacySceneController(settings: settings, authenticator: auth)
        let second = AppPrivacySceneController(settings: settings, authenticator: PendingUnlock())
        first.setPhase(.active); second.setPhase(.active)
        settings.apply(enabled: true, authorizedSceneID: first.sceneID)
        first.settingsChanged(); second.settingsChanged()
        #expect(!first.isLocked && second.isLocked)
        #expect(!first.isAuthenticating && second.isAuthenticating)
        first.lockNow(); try await auth.started.wait()
        first.detach(); auth.finish(.success(())); await Task.yield()
        #expect(first.isLocked && second.isLocked)
        settings.apply(enabled: false, authorizedSceneID: first.sceneID)
        first.settingsChanged(); second.settingsChanged()
        #expect(!first.isLocked && !second.isLocked)
        first.detach(); second.detach()
    }

    @Test func automaticUnlockRestartsForEachBackgroundAndProtectedDataCycle() async throws {
        let settings = settings(), auth = PendingUnlock()
        settings.apply(enabled: true, authorizedSceneID: nil)
        let scene = AppPrivacySceneController(settings: settings, authenticator: auth)
        scene.setProtectedDataAvailable(false)
        scene.setPhase(.active)
        await Task.yield()
        #expect(auth.attempts == 0 && scene.isCovered && !scene.isAuthenticating)
        scene.setProtectedDataAvailable(true)
        try await settle { auth.attempts == 1 }
        auth.finish(.success(()))
        try await settle { !scene.isAuthenticating }
        #expect(!scene.isCovered)
        scene.setPhase(.background); scene.setPhase(.active)
        try await settle { auth.attempts == 2 }
        #expect(scene.isCovered)
        auth.finish(.failure(SensitiveActionAuthorizationError.cancelled))
        try await settle { !scene.isAuthenticating }
        scene.setPhase(.background); scene.setPhase(.active)
        try await settle { auth.attempts == 3 }
        auth.finish(.success(()))
        try await settle { !scene.isAuthenticating }
        #expect(!scene.isCovered)
        scene.setProtectedDataAvailable(false); scene.setProtectedDataAvailable(true)
        try await settle { auth.attempts == 4 }
        auth.finish(.success(()))
        try await settle { !scene.isAuthenticating }
        #expect(!scene.isCovered)
        scene.detach()
    }

    @Test func automaticPromptDefersIfSceneBecomesInactiveBeforeTaskStarts() async throws {
        let settings = settings(), auth = PendingUnlock()
        settings.apply(enabled: true, authorizedSceneID: nil)
        let scene = AppPrivacySceneController(settings: settings, authenticator: auth)
        scene.setPhase(.active); scene.setPhase(.inactive)
        try await settle { !scene.isAuthenticating }
        #expect(auth.attempts == 0 && !scene.hasAttemptedUnlock && scene.isCovered)
        scene.setPhase(.active)
        try await settle { auth.attempts == 1 }
        scene.setPhase(.inactive); scene.setPhase(.active)
        #expect(auth.attempts == 1)
        auth.finish(.success(()))
        try await settle { !scene.isAuthenticating }
        #expect(!scene.isCovered)
        scene.detach()
    }

    @Test func persistedPreferencesAreIsolatedAndMalformedValuesFailClosed() {
        let defaults = resources.defaults
        #expect(!AppPrivacySettings(defaults: defaults).isEnabled)
        defaults.set("invalid", forKey: AppPrivacySettings.enabledKey)
        let settings = AppPrivacySettings(defaults: defaults)
        #expect(settings.isEnabled)
        settings.apply(enabled: true, authorizedSceneID: nil)
        let restored = AppPrivacySettings(defaults: defaults)
        #expect(restored.isEnabled)
        let other = TestResources()
        #expect(!AppPrivacySettings(defaults: other.defaults).isEnabled)
    }

    @Test func revealTicketRequiresSuccessfulVerificationAndIsRevokedAtSecurityBoundaries() async throws {
        let settings = settings(), auth = PendingUnlock()
        settings.apply(enabled: true, authorizedSceneID: nil)
        let scene = AppPrivacySceneController(settings: settings, authenticator: auth)
        scene.setPhase(.active)
        try await settle { auth.pending != nil }
        #expect(scene.unlockTransitionID == nil && scene.isCovered)
        auth.finish(.success(()))
        try await settle { !scene.isAuthenticating }
        let ticket = scene.unlockTransitionID
        #expect(ticket != nil && !scene.isCovered)
        // Authentication may finish while its system sheet is still inactive.
        scene.setPhase(.inactive); scene.setPhase(.active)
        #expect(scene.unlockTransitionID == ticket)
        scene.setPhase(.background)
        #expect(scene.unlockTransitionID == nil && scene.isCovered && scene.isLocked)
        scene.setPhase(.active)
        try await settle { auth.pending != nil }
        auth.finish(.success(()))
        try await settle { !scene.isAuthenticating }
        #expect(scene.unlockTransitionID != nil && scene.unlockTransitionID != ticket)
        scene.setProtectedDataAvailable(false)
        #expect(scene.unlockTransitionID == nil && scene.isCovered)
        scene.setProtectedDataAvailable(true)
        try await settle { auth.pending != nil }
        auth.finish(.success(()))
        try await settle { !scene.isAuthenticating }
        settings.apply(enabled: false, authorizedSceneID: scene.sceneID)
        scene.settingsChanged()
        #expect(scene.unlockTransitionID == nil && !scene.isCovered)
        scene.detach()
    }

    @Test func translationsWaitForTheActiveRevealToFinishAtEverySpeed() async throws {
        for speed in [0.3, 1.0, 2.0] {
            let settings = settings(), auth = PendingUnlock()
            settings.setCustomUnlockSpeedEnabled(true)
            settings.setUnlockAnimationSpeed(speed)
            settings.apply(enabled: true, authorizedSceneID: nil)
            let scene = AppPrivacySceneController(settings: settings, authenticator: auth)
            scene.setPhase(.active)
            try await settle { auth.pending != nil }
            #expect(scene.defersTranslationAnimations)
            scene.setPhase(.inactive)
            auth.finish(.success(()))
            try await settle { !scene.isAuthenticating }
            let ticket = try #require(scene.unlockTransitionID)
            #expect(scene.isUnlockTransitionInProgress && scene.defersTranslationAnimations)
            scene.completeUnlockTransition(ticket) // Native sheet still inactive.
            #expect(scene.defersTranslationAnimations)
            scene.setPhase(.active)
            #expect(!scene.isCovered && scene.defersTranslationAnimations)
            scene.completeUnlockTransition(UUID()) // Unrelated visual completion.
            #expect(scene.defersTranslationAnimations)
            scene.completeUnlockTransition(ticket)
            #expect(!scene.isUnlockTransitionInProgress && !scene.defersTranslationAnimations)
            scene.setPhase(.inactive)
            #expect(scene.defersTranslationAnimations)
            scene.setPhase(.active)
            #expect(!scene.defersTranslationAnimations)
            scene.detach()
        }
    }

    @Test func oldRevealCompletionCannotReleaseQueuedTranslationsAfterRelocking() async throws {
        let settings = settings(), auth = PendingUnlock()
        settings.apply(enabled: true, authorizedSceneID: nil)
        let scene = AppPrivacySceneController(settings: settings, authenticator: auth)
        scene.setPhase(.active)
        try await settle { auth.pending != nil }
        auth.finish(.success(()))
        try await settle { !scene.isAuthenticating }
        let oldTicket = try #require(scene.unlockTransitionID)
        scene.setPhase(.background)
        #expect(!scene.isUnlockTransitionInProgress && scene.defersTranslationAnimations)
        scene.completeUnlockTransition(oldTicket)
        #expect(scene.defersTranslationAnimations)
        scene.setPhase(.active)
        try await settle { auth.pending != nil }
        auth.finish(.success(()))
        try await settle { !scene.isAuthenticating }
        let newTicket = try #require(scene.unlockTransitionID)
        #expect(newTicket != oldTicket)
        scene.completeUnlockTransition(oldTicket)
        #expect(scene.isUnlockTransitionInProgress && scene.defersTranslationAnimations)
        scene.setProtectedDataAvailable(false)
        #expect(!scene.isUnlockTransitionInProgress && scene.defersTranslationAnimations)
        scene.completeUnlockTransition(newTicket)
        #expect(scene.defersTranslationAnimations)
        settings.apply(enabled: false, authorizedSceneID: scene.sceneID)
        scene.settingsChanged()
        #expect(scene.defersTranslationAnimations) // Device data is still unavailable.
        scene.setProtectedDataAvailable(true)
        #expect(!scene.defersTranslationAnimations)
        scene.detach()
        #expect(scene.defersTranslationAnimations)
    }

    @Test func unlockSpeedPersistsWithoutChangingLockAuthorization() {
        let settings = settings()
        let scene = AppPrivacySceneController(settings: settings, authenticator: PendingUnlock())
        settings.apply(enabled: true, authorizedSceneID: scene.sceneID)
        scene.settingsChanged(); scene.setPhase(.active)
        let revision = settings.revision
        #expect(!settings.customUnlockSpeedEnabled && settings.effectiveUnlockAnimationSpeed == 1)
        settings.setUnlockAnimationSpeed(0.3)
        #expect(settings.effectiveUnlockAnimationSpeed == 1)
        settings.setCustomUnlockSpeedEnabled(true)
        #expect(settings.effectiveUnlockAnimationSpeed == 0.3)
        let restored = AppPrivacySettings(defaults: resources.defaults)
        #expect(restored.customUnlockSpeedEnabled && restored.unlockAnimationSpeed == 0.3)
        #expect(restored.effectiveUnlockAnimationSpeed == 0.3)
        settings.setUnlockAnimationSpeed(2)
        #expect(settings.effectiveUnlockAnimationSpeed == 2)
        settings.setCustomUnlockSpeedEnabled(false)
        #expect(settings.effectiveUnlockAnimationSpeed == 1 && settings.unlockAnimationSpeed == 2)
        scene.settingsChanged()
        #expect(settings.revision == revision && settings.authorizedSceneID == scene.sceneID)
        #expect(!scene.isCovered && !scene.isAuthenticating)
        let isolated = TestResources()
        #expect(AppPrivacySettings(defaults: isolated.defaults).effectiveUnlockAnimationSpeed == 1)
        scene.detach()
    }

    @Test func invalidUnlockSpeedsCannotCreateUnboundedOrNonfiniteAnimations() {
        let settings = settings()
        settings.setCustomUnlockSpeedEnabled(true)
        for (value, expected) in [(0.0, 0.3), (100.0, 2.0), (Double.nan, 1.0), (Double.infinity, 1.0), (-Double.infinity, 1.0)] {
            settings.setUnlockAnimationSpeed(value)
            #expect(settings.effectiveUnlockAnimationSpeed == expected)
            resources.defaults.set(value, forKey: AppPrivacySettings.unlockSpeedKey)
            #expect(AppPrivacySettings(defaults: resources.defaults).effectiveUnlockAnimationSpeed == expected)
        }
        resources.defaults.set("invalid", forKey: AppPrivacySettings.unlockSpeedKey)
        #expect(AppPrivacySettings(defaults: resources.defaults).effectiveUnlockAnimationSpeed == 1)
    }

    @Test func shipChoicePersistsAndNeverChangesLockAuthorization() {
        let settings = settings()
        #expect(settings.unlockShip == .arrow)
        let scene = AppPrivacySceneController(settings: settings, authenticator: PendingUnlock())
        settings.apply(enabled: true, authorizedSceneID: scene.sceneID)
        scene.settingsChanged(); scene.setPhase(.active)
        let revision = settings.revision
        for ship in UnlockAnimationShip.allCases {
            settings.setUnlockShip(ship)
            scene.settingsChanged()
            #expect(AppPrivacySettings(defaults: resources.defaults).unlockShip == ship)
            #expect(settings.revision == revision && settings.authorizedSceneID == scene.sceneID)
            #expect(!scene.isCovered && !scene.isAuthenticating)
        }
        resources.defaults.set("unknown-ship", forKey: AppPrivacySettings.unlockShipKey)
        #expect(AppPrivacySettings(defaults: resources.defaults).unlockShip == .arrow)
        let isolated = TestResources()
        #expect(AppPrivacySettings(defaults: isolated.defaults).unlockShip == .arrow)
        scene.detach()
    }

    @Test func unlockColorPersistsWithoutChangingSceneAuthorization() throws {
        let settings = settings()
        #expect(settings.unlockColor == .white)
        let scene = AppPrivacySceneController(settings: settings, authenticator: PendingUnlock())
        settings.apply(enabled: true, authorizedSceneID: scene.sceneID)
        scene.settingsChanged(); scene.setPhase(.active)
        let revision = settings.revision
        let color = try #require(UnlockAnimationColor(hex: "40C9FF"))
        settings.setUnlockColor(color)
        #expect(AppPrivacySettings(defaults: resources.defaults).unlockColor == color)
        scene.settingsChanged()
        #expect(settings.revision == revision && settings.authorizedSceneID == scene.sceneID)
        #expect(!scene.isCovered && !scene.isAuthenticating)
        resources.defaults.set("invalid", forKey: AppPrivacySettings.unlockColorKey)
        #expect(AppPrivacySettings(defaults: resources.defaults).unlockColor == .white)
        #expect(AppPrivacySettings(defaults: TestResources().defaults).unlockColor == .white)
        scene.detach()
    }

    private func settle(_ condition: () -> Bool) async throws {
        // Yield to the controller's main-actor task; the suite's existing time
        // limit still catches a lost continuation or state transition.
        while !condition() { try Task.checkCancellation(); await Task.yield() }
    }
}

@MainActor private final class PendingUnlock: AppUnlockAuthenticating {
    let started = TestGate()
    var pending: CheckedContinuation<Void, Error>?
    var attempts = 0
    var ignoresCancellation = false
    func authenticate(reason: String) async throws {
        attempts += 1
        try await withCheckedThrowingContinuation { (reply: CheckedContinuation<Void, Error>) in
            pending = reply
            Task { await started.open() }
        }
    }
    func cancel() {
        if !ignoresCancellation { finish(.failure(SensitiveActionAuthorizationError.cancelled)) }
    }
    func finish(_ result: Result<Void, Error>) { let reply = pending; pending = nil; reply?.resume(with: result) }
}
