import Foundation
import Translation

nonisolated enum TranslationModelReadiness {
    /// Availability alone is not proof that an installed-only session can run.
    /// The probe must not request downloads or read the app's translation cache.
    static func confirmedStatus(
        reported: TranslationModelInstallStatus,
        probe: @Sendable () async throws -> Void
    ) async -> TranslationModelInstallStatus {
        guard reported == .installed else { return reported }
        do {
            try await probe()
            return Task.isCancelled ? .verificationFailed : .installed
        } catch TranslationError.notInstalled {
            return .downloadRequired
        } catch TranslationError.unsupportedSourceLanguage {
            return .unavailable
        } catch TranslationError.unsupportedTargetLanguage {
            return .unavailable
        } catch TranslationError.unsupportedLanguagePairing {
            return .unavailable
        } catch {
            // A busy or failing engine doesn't establish whether assets exist.
            return .verificationFailed
        }
    }

    static func probe(source: Locale.Language, target: Locale.Language) async throws {
        let session = TranslationSession(installedSource: source, target: target)
        defer { session.cancel() }
        guard await session.isReady else { throw TranslationError.notInstalled }
        try Task.checkCancellation()
        // Fixed synthetic text only. No user data, cache lookup or download UI.
        let response = try await session.translate("This is an offline translation check.")
        guard !response.targetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TranslationError.internalError
        }
    }
}
