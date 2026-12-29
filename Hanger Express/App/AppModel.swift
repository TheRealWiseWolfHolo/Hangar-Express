import Foundation
import Observation

private nonisolated enum ItemTranslationDictionaryLoadResult: Sendable {
    case loaded(HangarItemTranslationDictionary)
    case unavailable
    case timedOut

    var dictionary: HangarItemTranslationDictionary? {
        switch self {
        case let .loaded(dictionary):
            return dictionary
        case .unavailable, .timedOut:
            return nil
        }
    }
}

enum SyncPreferences {
    enum InventoryAutoRefreshInterval: String, CaseIterable, Identifiable {
        case everyLaunch
        case oneDay
        case threeDays
        case sevenDays
        case thirtyDays
        case never

        var id: Self { self }

        var title: String {
            switch self {
            case .everyLaunch:
                return AppLocalizer.string("Every Time I Open the App")
            case .oneDay:
                return AppLocalizer.string("1 Day")
            case .threeDays:
                return AppLocalizer.string("3 Days")
            case .sevenDays:
                return AppLocalizer.string("7 Days")
            case .thirtyDays:
                return AppLocalizer.string("30 Days")
            case .never:
                return AppLocalizer.string("Never")
            }
        }

        var refreshInterval: TimeInterval? {
            switch self {
            case .everyLaunch:
                return 0
            case .oneDay:
                return 24 * 60 * 60
            case .threeDays:
                return 3 * 24 * 60 * 60
            case .sevenDays:
                return 7 * 24 * 60 * 60
            case .thirtyDays:
                return 30 * 24 * 60 * 60
            case .never:
                return nil
            }
        }
    }

    static let workerCountKey = "sync.workerCount"
    static let workerCountWasCustomizedKey = "sync.workerCount.wasCustomized"
    static let inventoryAutoRefreshIntervalKey = "sync.inventoryAutoRefreshInterval"
    static let defaultWorkerCount = ProSubscriptionConfiguration.standardRefreshWorkerLimit
    static let earlyAccessDefaultWorkerCount = 5
    static let defaultInventoryAutoRefreshInterval = InventoryAutoRefreshInterval.sevenDays
    static let minWorkerCount = 1
    static let maxWorkerCount = ProSubscriptionConfiguration.proRefreshWorkerLimit

    static func maxWorkerCount(isPro: Bool) -> Int {
        ProSubscriptionConfiguration.refreshWorkerLimit(isPro: isPro)
    }

    static func constrainedWorkerCount(_ count: Int, isPro: Bool) -> Int {
        min(
            max(count, minWorkerCount),
            maxWorkerCount(isPro: isPro)
        )
    }

    static func resolvedWorkerCount(
        configuredCount: Int,
        isPro: Bool,
        wasCustomized: Bool
    ) -> Int {
        // Older settings screens saved the former default of two on appearance.
        let usesDefault = configuredCount <= 0
            || (!wasCustomized && configuredCount == defaultWorkerCount)
        let preferredCount = usesDefault
            ? (isPro ? earlyAccessDefaultWorkerCount : defaultWorkerCount)
            : configuredCount
        return constrainedWorkerCount(preferredCount, isPro: isPro)
    }

    static func resolvedInventoryAutoRefreshInterval(
        from rawValue: String?
    ) -> InventoryAutoRefreshInterval {
        guard let rawValue else {
            return defaultInventoryAutoRefreshInterval
        }

        return InventoryAutoRefreshInterval(rawValue: rawValue) ?? defaultInventoryAutoRefreshInterval
    }

    static func shouldAutoRefreshInventory(
        lastRefreshAt: Date?,
        interval: InventoryAutoRefreshInterval,
        now: Date = .now
    ) -> Bool {
        guard let refreshInterval = interval.refreshInterval else {
            return false
        }

        guard let lastRefreshAt else {
            return true
        }

        return now.timeIntervalSince(lastRefreshAt) >= refreshInterval
    }
}

enum DisplayPreferences {
    static let compositeUpgradeThumbnailModeKey = "display.compositeUpgradeThumbnails"
    static let compositeUpgradeThumbnailsEnabledByDefault = true
    static let hangarUpgradedShipDisplayModeKey = "display.hangarUpgradedShipDisplayMode"
    static let hangarUpgradedShipDisplayEnabledByDefault = true
    static let hangarGiftedHighlightKey = "display.hangarGiftedHighlight"
    static let hangarGiftedHighlightEnabledByDefault = true
    static let hangarUpgradedHighlightKey = "display.hangarUpgradedHighlight"
    static let hangarUpgradedHighlightEnabledByDefault = true
    static let earlyAccessBadgeKey = "display.earlyAccessBadge"
    static let earlyAccessBadgeEnabledByDefault = true
    static let sharePictureAutoCopiesDebugLogKey = "display.sharePictureAutoCopiesDebugLog"
    static let sharePictureAutoCopiesDebugLogEnabledByDefault = false
    static let hangarBulkSelectionKey = "display.hangarBulkSelection"
    static let hangarBulkSelectionEnabledByDefault = false
}

@MainActor
private final class RefreshProgressDisplayRelay {
    private static let displayCadenceNanoseconds: UInt64 = 500_000_000
    private static let regressionTolerance = 0.0001

    private struct ProgressKey: Hashable {
        let rawValue: String

        init(_ progress: RefreshProgress) {
            rawValue = progress.trackerID.map { "tracker:\($0)" } ?? "single"
        }
    }

    private let apply: (RefreshProgress) -> Void
    private var pendingProgress: [ProgressKey: RefreshProgress] = [:]
    private var pendingProgressKeys: [ProgressKey] = []
    private var displayedFractions: [ProgressKey: Double] = [:]
    private var displayTask: Task<Void, Never>?
    private var isCancelled = false

    init(apply: @escaping (RefreshProgress) -> Void) {
        self.apply = apply
    }

    func submit(_ progress: RefreshProgress) {
        guard !isCancelled else {
            return
        }

        let key = ProgressKey(progress)
        guard shouldAccept(progress, for: key) else {
            return
        }

        if pendingProgress[key] == nil {
            pendingProgressKeys.append(key)
        }
        pendingProgress[key] = progress

        guard displayTask == nil else {
            return
        }

        displayTask = Task { [weak self] in
            await self?.drain()
        }
    }

    func cancel() {
        isCancelled = true
        pendingProgress.removeAll()
        pendingProgressKeys.removeAll()
        displayedFractions.removeAll()
        displayTask?.cancel()
        displayTask = nil
    }

    private func drain() async {
        while !Task.isCancelled {
            guard !pendingProgress.isEmpty, !isCancelled else {
                displayTask = nil
                return
            }

            let progressBatch = pendingProgressKeys.compactMap { key -> (ProgressKey, RefreshProgress)? in
                guard let progress = pendingProgress[key] else {
                    return nil
                }

                return (key, progress)
            }
            pendingProgress.removeAll(keepingCapacity: true)
            pendingProgressKeys.removeAll(keepingCapacity: true)

            for (key, progress) in progressBatch {
                if let displayFraction = progress.displayFractionCompleted {
                    displayedFractions[key] = max(displayedFractions[key] ?? displayFraction, displayFraction)
                }
                apply(progress)
            }

            try? await Task.sleep(nanoseconds: Self.displayCadenceNanoseconds)
        }
    }

    private func shouldAccept(_ progress: RefreshProgress, for key: ProgressKey) -> Bool {
        guard let incomingFraction = progress.displayFractionCompleted else {
            return true
        }

        if let pendingFraction = pendingProgress[key]?.displayFractionCompleted,
           pendingFraction - incomingFraction > Self.regressionTolerance {
            return false
        }

        if let displayedFraction = displayedFractions[key],
           displayedFraction - incomingFraction > Self.regressionTolerance {
            return false
        }

        return true
    }
}

@MainActor
@Observable
final class AppModel {
    struct AuthenticationDraft {
        let loginIdentifier: String
        let password: String
        let notice: String?
    }

    struct ReauthenticationPrompt: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    struct ItemTranslationMethodPrompt: Identifiable {
        enum Reason: Equatable {
            case languageSelection
            case appUpdate
        }

        let id = UUID()
        let language: HangarItemLanguage
        let currentMode: HangarItemTranslationMissMode
        let reason: Reason
    }

    struct ItemTranslationPreprocessPrompt: Identifiable {
        enum Reason {
            case missingCache
            case cacheCleared
        }

        let id = UUID()
        let language: HangarItemLanguage
        let reason: Reason

        var title: String {
            switch language {
            case .original:
                switch reason {
                case .missingCache:
                    return AppLocalizer.string("Pre-process Hangar Item Translations?")
                case .cacheCleared:
                    return AppLocalizer.string("Rebuild Hangar Item Translations?")
                }
            case .simplifiedChinese:
                switch reason {
                case .missingCache:
                    return "预处理机库物品翻译？"
                case .cacheCleared:
                    return "重建机库物品翻译？"
                }
            }
        }

        var message: String {
            switch language {
            case .original:
                switch reason {
                case .missingCache:
                    return AppLocalizer.string("Hangar Express could not find a saved translation cache for your selected hangar item language. Pre-process now to translate this hangar in the background and keep browsing smooth.")
                case .cacheCleared:
                    return AppLocalizer.string("Translation cache was cleared. Rebuild the translation cache now to keep browsing smooth.")
                }
            case .simplifiedChinese:
                switch reason {
                case .missingCache:
                    return "未找到当前机库物品语言的已保存翻译缓存。现在预处理可在后台翻译此机库，并保持浏览流畅。"
                case .cacheCleared:
                    return "翻译缓存已清除。现在重建翻译缓存可保持浏览流畅。"
                }
            }
        }

        var primaryActionTitle: String {
            switch language {
            case .original:
                switch reason {
                case .missingCache:
                    return AppLocalizer.string("Pre-process")
                case .cacheCleared:
                    return AppLocalizer.string("Rebuild")
                }
            case .simplifiedChinese:
                switch reason {
                case .missingCache:
                    return "预处理"
                case .cacheCleared:
                    return "重建"
                }
            }
        }

        var secondaryActionTitle: String {
            switch language {
            case .original:
                return AppLocalizer.string("Later")
            case .simplifiedChinese:
                return "稍后"
            }
        }
    }

    struct ItemTranslationPreloadProgress: Equatable {
        enum Phase: Equatable {
            case preparing
            case translating
            case finished
            case downloadRequired
            case unavailable
            case failed
            case timedOut
        }

        let language: HangarItemLanguage
        let phase: Phase
        let completedUnitCount: Int
        let totalUnitCount: Int

        var title: String {
            switch language {
            case .original:
                return englishTitle
            case .simplifiedChinese:
                return simplifiedChineseTitle
            }
        }

        var detail: String {
            switch language {
            case .original:
                return englishDetail
            case .simplifiedChinese:
                return simplifiedChineseDetail
            }
        }

        var fractionCompleted: Double? {
            guard totalUnitCount > 0 else {
                return nil
            }

            let boundedCompletedCount = min(max(completedUnitCount, 0), totalUnitCount)
            return Double(boundedCompletedCount) / Double(totalUnitCount)
        }

        var isTerminal: Bool {
            switch phase {
            case .finished, .downloadRequired, .unavailable, .failed, .timedOut:
                return true
            case .preparing, .translating:
                return false
            }
        }

        var showsCancelAction: Bool {
            switch phase {
            case .downloadRequired, .unavailable, .failed, .timedOut:
                return true
            case .preparing, .translating, .finished:
                return false
            }
        }

        var showsDownloadModelAction: Bool {
            phase == .downloadRequired
        }

        var downloadModelActionTitle: String {
            switch language {
            case .original:
                return "Download Translation Model"
            case .simplifiedChinese:
                return "下载翻译模型"
            }
        }

        var cancelActionTitle: String {
            switch language {
            case .original:
                return AppLocalizer.string("Cancel")
            case .simplifiedChinese:
                return "取消"
            }
        }

        private var englishTitle: String {
            switch phase {
            case .preparing:
                return "Preparing Hangar Item Translations"
            case .translating:
                return "Pre-processing Hangar Item Translations"
            case .finished:
                return "Hangar Item Translations Ready"
            case .downloadRequired:
                return "Translation Model Required"
            case .unavailable:
                return "Translation Model Unavailable"
            case .failed:
                return "Hangar Item Translation Failed"
            case .timedOut:
                return "Hangar Item Translation Timed Out"
            }
        }

        private var simplifiedChineseTitle: String {
            switch phase {
            case .preparing:
                return "正在准备机库物品翻译"
            case .translating:
                return "正在预处理机库物品翻译"
            case .finished:
                return "机库物品翻译已准备好"
            case .downloadRequired:
                return "需要下载翻译模型"
            case .unavailable:
                return "翻译模型不可用"
            case .failed:
                return "机库物品翻译失败"
            case .timedOut:
                return "机库物品翻译超时"
            }
        }

        private var englishDetail: String {
            switch phase {
            case .preparing:
                return "Checking the saved cache and on-device translation model."
            case .translating:
                return "Processed \(completedUnitCount) of \(totalUnitCount) items."
            case .finished:
                if totalUnitCount > 0 {
                    return "Processed \(completedUnitCount) of \(totalUnitCount) items."
                }
                return "No new translations were needed."
            case .downloadRequired:
                return "Download the English to Chinese on-device translation model to pre-process hangar item translations."
            case .unavailable:
                return "The English to Chinese on-device translation model is not available on this device."
            case .failed:
                return "Unable to finish pre-processing. You can try again later."
            case .timedOut:
                return "The translation preparation stopped responding. Try again after the on-device translation model is available."
            }
        }

        private var simplifiedChineseDetail: String {
            switch phase {
            case .preparing:
                return "正在检查已保存缓存和本机翻译模型。"
            case .translating:
                return "已处理 \(completedUnitCount) / \(totalUnitCount) 项。"
            case .finished:
                if totalUnitCount > 0 {
                    return "已处理 \(completedUnitCount) / \(totalUnitCount) 项。"
                }
                return "没有新的翻译需要处理。"
            case .downloadRequired:
                return "下载英语到简体中文的本机翻译模型后，即可预处理机库物品翻译。"
            case .unavailable:
                return "此设备暂不支持英语到简体中文的本机翻译模型。"
            case .failed:
                return "无法完成预处理。稍后可以再试。"
            case .timedOut:
                return "翻译准备没有响应。请确认本机翻译模型可用后再试。"
            }
        }
    }

    struct CloudItemTranslationUploadProgress: Equatable {
        enum Phase: Equatable {
            case uploading
            case interrupted
        }

        let phase: Phase
        let completedCount: Int
        let totalCount: Int

        var fractionComplete: Double {
            guard totalCount > 0 else {
                return 0
            }
            return Double(min(max(completedCount, 0), totalCount)) / Double(totalCount)
        }
    }

    struct ItemTranslationPreloadLogEntry: Identifiable, Equatable {
        let id = UUID()
        let occurredAt: Date
        let message: String
    }

    struct StartupActivity: Identifiable, Equatable {
        enum Kind { case launch, resume }

        let id = UUID()
        let kind: Kind
        var isComplete = false
    }

    struct ConcurrentRefreshEntry: Identifiable, Hashable {
        enum Area: String, Hashable, CaseIterable {
            case hangar
            case buyback
            case account

            var title: String {
                switch self {
                case .hangar:
                    return AppLocalizer.string("Hangar")
                case .buyback:
                    return AppLocalizer.string("Buy Back")
                case .account:
                    return AppLocalizer.string("Account")
                }
            }

            var syncReadyMessage: String {
                switch self {
                case .hangar:
                    return AppLocalizer.string("Hangar sync is ready.")
                case .buyback:
                    return AppLocalizer.string("Buyback sync is ready.")
                case .account:
                    return AppLocalizer.string("Account sync is ready.")
                }
            }
        }

        let area: Area
        let progress: RefreshProgress
        let isComplete: Bool

        var id: Area { area }
    }

    struct TransientBanner: Identifiable, Equatable {
        enum Style: Equatable {
            case success
        }

        let id = UUID()
        let title: String
        let message: String
        let style: Style
    }

    enum Tab: Hashable {
        case hangar
        case fleet
        case buyback
        case account
    }

    enum RefreshScope: Hashable {
        case full
        case hangar
        case buyback
        case hangarLog
        case account

        var snapshotSections: [SnapshotSection] {
            switch self {
            case .full: [.hangar, .buyback, .account]
            case .hangar: [.hangar]
            case .buyback: [.buyback]
            case .hangarLog: [.hangarLog]
            case .account: [.account]
            }
        }

        var errorSubject: String {
            switch self {
            case .full:
                return AppLocalizer.string("the full account snapshot")
            case .hangar:
                return AppLocalizer.string("the hangar and fleet data")
            case .buyback:
                return AppLocalizer.string("the buy-back data")
            case .hangarLog:
                return AppLocalizer.string("the hangar log")
            case .account:
                return AppLocalizer.string("the account overview")
            }
        }
    }

    enum LoadState {
        case idle
        case loading
        case loaded(HangarSnapshot)
        case failed(String)
    }

    enum RefreshIndicatorStyle {
        case standardCard
        case compactTopLeading
        case updateWarning
    }

    @Observable
    final class RefreshPresentation {
        var progress: RefreshProgress?
        var concurrentEntries: [ConcurrentRefreshEntry] = []
        var indicatorStyle: RefreshIndicatorStyle = .standardCard

        var isVisible: Bool {
            indicatorStyle == .updateWarning || progress != nil || !concurrentEntries.isEmpty
        }
    }

    var selectedTab: Tab = .hangar
    var session: UserSession?
    var savedSessions: [UserSession] = []
    @ObservationIgnored private var snapshotRevision: UInt64 = 0
    private var hangarLogContentEpoch: UInt64 = 0
    private var hangarLogPreviewEpoch: UInt64 = 0
    var loadState: LoadState = .idle {
        didSet {
            snapshotRevision &+= 1
            let previousLogs: [HangarLogEntry]?
            if case .loaded(let previous) = oldValue { previousLogs = previous.hangarLogs } else { previousLogs = nil }
            if previousLogs != snapshot?.hangarLogs { hangarLogContentEpoch &+= 1 }
            prepareInventoryPresentation(previous: oldValue)
        }
    }
    @ObservationIgnored let inventorySearchBuilder = InventorySearchBuilder()
    private(set) var inventoryPresentation: InventoryPresentation?
    @ObservationIgnored private let inventoryPresentationBuilder = InventoryPresentationBuilder()
    @ObservationIgnored private var inventoryPresentationTask: Task<Void, Never>?
    private var requestedInventoryPresentationKey: InventoryPresentationKey?
    @ObservationIgnored private var inventoryContentEpoch: UInt64 = 0

    var readyInventoryPresentation: InventoryPresentation? {
        guard inventoryPresentation?.key == requestedInventoryPresentationKey else { return nil }
        return inventoryPresentation
    }
    var isPreparingInventoryPresentation: Bool { snapshot != nil && readyInventoryPresentation == nil }

    private func prepareInventoryPresentation(previous: LoadState) {
        guard let snapshot, let session else {
            inventoryPresentationTask?.cancel(); inventoryPresentationTask = nil
            requestedInventoryPresentationKey = nil; inventoryPresentation = nil
            return
        }
        let old: HangarSnapshot?
        if case .loaded(let value) = previous { old = value } else { old = nil }
        // Buffer identity makes unchanged-section comparisons cheap. The content
        // check also protects fixtures/legacy callers that reuse a revision.
        if old?.packages != snapshot.packages || old?.fleet != snapshot.fleet || old?.buyback != snapshot.buyback {
            inventoryContentEpoch &+= 1
        }
        let key = InventoryPresentationKey(accountID: session.id, hangarRevision: snapshot.sections.hangar.contentRevision,
            buybackRevision: snapshot.sections.buyback.contentRevision, contentEpoch: inventoryContentEpoch)
        if inventoryPresentation?.key == key || (requestedInventoryPresentationKey == key && inventoryPresentationTask != nil) { return }
        inventoryPresentationTask?.cancel()
        requestedInventoryPresentationKey = key
        guard let owner = try? accountOperations.begin(session: session, mutation: false) else { return }
        let jobID = UUID()
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.accountOperations.finish(owner, session: session, succeeded: true)
                self.accountOperations.finishedJob(jobID)
                if self.requestedInventoryPresentationKey == key { self.inventoryPresentationTask = nil }
            }
            do {
                let presentation = try await self.inventoryPresentationBuilder.build(snapshot: snapshot, key: key)
                guard !Task.isCancelled, self.currentAccountOperationIsValid(owner), self.requestedInventoryPresentationKey == key else { return }
                self.inventoryPresentation = presentation
            } catch { /* Cancelled/obsolete presentation work never commits. */ }
        }
        inventoryPresentationTask = task
        accountOperations.track(owner, id: jobID) { task.cancel() }
    }

    var lastRefreshAt: Date?
    var lastRefreshErrorMessage: String?
    var sessionStorageErrorMessage: String?
    var snapshotStorageErrorMessage: String?
    var lastRefreshErrorScope: RefreshScope?
    var activeRefreshScope: RefreshScope?
    let refreshPresentation = RefreshPresentation()
    var hangarFleetImageReloadToken = UUID()
    var buybackImageReloadToken = UUID()
    var accountImageReloadToken = UUID()
    var authenticationFlowID = UUID()
    var reauthenticationPrompt: ReauthenticationPrompt?
    var isShowingTranslationModelDownloads = false
    var itemTranslationMethodPrompt: ItemTranslationMethodPrompt?
    var itemTranslationPreprocessPrompt: ItemTranslationPreprocessPrompt?
    var itemTranslationPreloadProgress: ItemTranslationPreloadProgress?
    var cloudItemTranslationUploadProgress: CloudItemTranslationUploadProgress?
    var itemTranslationPreloadLogEntries: [ItemTranslationPreloadLogEntry] = []
    var itemTranslationDictionaryRefreshGeneration = 0
    private var hangarLogRefreshPreviewLogs: [HangarLogEntry] = [] {
        didSet { if oldValue != hangarLogRefreshPreviewLogs { hangarLogPreviewEpoch &+= 1 } }
    }
    var previewsTranslationLoadingBar = false
    var startupActivity: StartupActivity?
    var transientBanner: TransientBanner?

    let authService: any AuthenticationServicing
    let recaptchaBroker: RecaptchaBroker
    let authIPRegionChecker: any AuthenticationIPRegionChecking
    let authDiagnostics: AuthenticationDiagnosticsStore
    let refreshDiagnostics: RefreshDiagnosticsStore
    let subscriptionStore: SubscriptionStore
    let privacySettings: AppPrivacySettings

    private let accountOperations: AccountOperationCoordinator
    private var pendingRewardRefresh: (accountID: UUID, generation: UInt64)?
    private var accountTransitionInProgress = false
    private var refreshOperationID: UUID?
    private var postRefreshImageTask: Task<Void, Never>?
    private let sessionStore: any SessionStore
    private let snapshotPersistence: SnapshotPersistenceCoordinator
    private let imageCache: any RemoteImageCaching
    private let hangarRepository: any HangarRepository
    private let sensitiveActionAuthorizer: any SensitiveActionAuthorizing
    private let userDefaults: UserDefaults
    private let responseCache: URLCache
    private let shipCatalogStore: HostedShipCatalogStore
    private let shipDetailCatalogStore: HostedShipDetailCatalogStore
    private var hasBootstrapped = false
    @ObservationIgnored private var needsResume = false
    private var pendingAuthenticationDraft: AuthenticationDraft?
    private var reconciliationOwner: AccountOperationOwner?
    private var silentHangarActionReconciliationTask: Task<Void, Never>?
    private var silentHangarActionReconciliationGeneration = 0
    private var completedRefreshPresentationDismissalTask: Task<Void, Never>?
    private var suppressesRefreshProgressUntilNextRefresh = false
    private var itemTranslationPreloadTask: Task<Void, Never>?
    private var itemTranslationPreloadProgressDismissalTask: Task<Void, Never>?
    private var itemTranslationPreloadStallTask: Task<Void, Never>?
    private var itemTranslationPreloadGeneration = 0
    private var silentItemTranslationDictionaryRefreshTask: Task<Void, Never>?
    private var silentItemTranslationDictionaryRefreshGeneration = 0
    private var lastSilentItemTranslationDictionaryRefreshStartedAt: Date?
    private var suspendedItemTranslationAutoPreloadLanguages: Set<HangarItemLanguage> = []
    private var dismissedItemTranslationPreprocessLanguages: Set<HangarItemLanguage> = []
    private var pendingUpgradeItemTranslationMethodPrompt: ItemTranslationMethodPrompt?

    private enum ItemTranslationPreloadPresentation {
        case visible
        case silent
    }

    private static let lastLaunchedVersionDefaultsKey = "app.lastLaunchedVersion"
    private static let itemTranslationMethodAcknowledgedVersionDefaultsKey = "hangar.itemTranslation.methodAcknowledgedVersion"
    private static let meltRequestTimeoutSeconds = 20
    private static let giftRequestTimeoutSeconds = 20
    private static let upgradeRequestTimeoutSeconds = 20
    private static let upgradeTargetLookupTimeoutSeconds = 20
    private static let characterRepairRequestTimeoutSeconds = 25
    private static let characterRepairReasonMaximumLength = 1_024
    private static let defaultCharacterRepairReason = "My character is broken and needs repair."
    private static let characterRepairCooldownDuration: TimeInterval = 60 * 60
    private static let characterRepairCooldownDefaultsKeyPrefix = "account.characterRepair.cooldownUntil"
    private static let buybackCheckoutPreparationTimeoutSeconds = 30
    private static let wbccuCheckoutPreparationBaseTimeoutSeconds = 60
    private static let limitedShipCartInsertionTimeoutSeconds = 30
    private static let authorizedDevicesRequestTimeoutSeconds = 20
    private static let actionCompletionBannerDurationNanoseconds: UInt64 = 2_000_000_000
    private static let postRefreshImageInvalidationDelayNanoseconds: UInt64 = 250_000_000
    private static let itemTranslationPreloadPreparingTimeoutNanoseconds: UInt64 = 35_000_000_000
    private static let itemTranslationPreloadTranslatingTimeoutNanoseconds: UInt64 = 60_000_000_000
    private static let itemTranslationDictionaryLoadTimeoutNanoseconds: UInt64 = 12_000_000_000
    private static let silentItemTranslationDictionaryRefreshCoalescingInterval: TimeInterval = 5
    private static let itemTranslationPreloadMaximumLogEntries = 80
    private static let itemTranslationPendingPreloadLanguageDefaultsKey = "hangar.itemTranslation.pendingPreloadLanguage"
    private static let versionUpdateNoteKeysByShortVersion: [String: [String]] = [
        "1.1.4": [
            "Pull down a little in Hangar, Fleet, Buy Back, or Account to see the exact time of the last refresh and how long ago it was.",
            "Pull farther and release to refresh. Hangar and Fleet update together. Buy Back refreshes on its own. On Account, the same gesture runs Full Refresh.",
            "Sort Hangar items by date or price in either direction. Newest First is the default, and the app remembers your choice.",
            "The CCU calculator remembers your last five ships per account. Eligible ships appear first in both pickers. Tap Clear to erase the history.",
            "Searching for 600i now shows Touring and Explorer once each. Older CCUs still match the correct variant.",
            "Dragonfly Star Kitten Edition and Dragonfly Black now show separate details, prices, and store availability.",
            "Fleet now credits the RSI Ship Matrix for loadout data. We removed SPViewer from ship details and Special Thanks.",
            "Pull down in Event Rewards to check for new daily gift calendars. New calendars can now appear without an app update.",
            "Fixed an issue that could leave the Luminalia calendar stuck on the loading screen. Active events open faster and show saved claims while they load.",
            "Active events appear first. Open a past event to review matching Hangar gifts and claims RSI confirmed on this device. Past events are read-only.",
            "A single loading banner appears when you open or return to the app. “Ready” stays for one second. If loading fails, the message tells you whether it happened on startup or resume.",
            "After an update, inventory refreshes once even if automatic refresh is set to Never. You can keep browsing until the warning clears automatically.",
            "Pledge summaries now display special characters correctly. Cloud translation skips incomplete names, placeholders, and item counts.",
            "Read these notes again in Settings → Help & Feedback → What’s New."
        ],
        "1.1.3": [
            "Go to Account → Tools → Event Rewards to claim Luminalia 2956 gifts. Pick a day or use Claim All to collect every available gift.",
            "Review the browser automation risks on first use. Confirm your RSI account and selected days before each claim.",
            "See each claimed gift’s picture and name, open its details right away, and return to the same spot in the calendar.",
            "After you claim one or more gifts, your Hangar refreshes once when you close Event Rewards.",
            "Sort your Fleet by manufacturer, MSRP, or function. The app remembers your choice between launches.",
            "Added missing Simplified Chinese translations for Hangar actions, the Hangar Log, ship details, checkout, settings, feedback, permissions, and sign-in errors."
        ],
        "1.1.2": [
            "Protect your account with stronger sign-in, checkout, and saved-data security. App previews hide your account details.",
            "Turn on App Lock in Settings to unlock with Face ID, Touch ID, or your device passcode.",
            "Choose a ship and color for the unlock animation, and adjust its speed in Privacy & Security settings.",
            "Send feedback from Settings. You can choose whether to include device information, diagnostic logs, and screenshots, and review them before sending.",
            "Open Buy Back items to see their contents and available prices before checkout. Upgrade details show the source and target ships, with estimates clearly labeled.",
            "Improved checkout support for Alipay and WeChat Pay, including opening supported payment apps. You can also open the RSI cart in your browser.",
            "Fixed WBCCU refresh and improved checkout cart preparation. Check your cart and prices before paying.",
            "The CCU calculator now excludes all copies of the same upgrade together and shows available Chinese ship names.",
            "Manage the English-to-Chinese offline translation model in Settings and check its availability.",
            "Your account profile uses your RSI dashboard name and organization. Hangar Log refreshes when you open it.",
            "Fixed misleading refresh errors and made screens simpler and easier to read."
        ],
        "1.1.1": [
            "Upgrade target selection and confirmation now have Chinese text and show available Hangar item translations.",
            "Early Access refresh now defaults to five parallel workers; Standard stays at two.",
            "Gift and Apply Upgrade are available again for eligible Hangar pledges after RSI's page update.",
            "The CCU calculator is easier to use, with clearer ship choices and expandable cost details.",
            "Idris-M no longer appears in the CCU calculator because it cannot be upgraded.",
            "Early Access: browse referral reward pictures in Tools, switch between the new and legacy ladders, and tap reached rewards to see matching Hangar items.",
            "Tap Star Citizen or Squadron 42 on your profile to see which Hangar packages include game access."
        ],
        "1.1.0": [
            "Your profile now shows your access to Star Citizen and Squadron 42.",
            "Hide the keyboard without losing your search results. Tap the search box to type again, or tap X to close search.",
            "Paste email verification codes with one tap. Picture verification codes stay visible while you type.",
            "Hangar share pictures now use the same item names and language as your Hangar list.",
            "Chinese names use consistent quotation marks. Translation animations are smoother, and Buy Back counts line up correctly.",
            "Fixed missing ship details for renamed Constellation ships, including the Phoenix Emerald.",
            "Search and browsing are smoother in large hangars. Unchanged pictures stay visible during refresh.",
            "See when each part of your account was last refreshed. If part of a refresh fails, your saved information stays available.",
            "More reliable account saving and switching, with clearer messages when information cannot be saved.",
            "Hangar Log waits until you stop scrolling or typing before showing new updates.",
            "Connection problems are easier to investigate with more detailed support logs."
        ],
        "1.0.8": [
            "Request an RSI character repair from Hangar Express when your account is eligible.",
            "The CCU calculator feels smoother when choosing ships.",
            "Hangar and Fleet images appear sooner while you scroll.",
            "Hangar Log opens right away and starts showing entries in small groups as they load.",
            "Hangar Log refreshes should feel smoother and less likely to freeze the app.",
            "Sign-in now follows RSI's launcher-style authentication flow for better regional reliability.",
            "Added read-only sign-in, which keeps your password out of Hangar Express and disables password-confirmed actions for that account.",
            "Redesigned sign-in with compact saved-account cards, account avatars, and clearer security information.",
            "Refined sign-in labels and added complete Simplified Chinese localization for password-security popups.",
            "Authentication notices now appear beside sign-in controls and can copy diagnostic logs for support.",
            "CCU calculations and Hangar share pictures can now be saved directly to Photos, and CCU chains can also be shared as images.",
            "Item Language now clearly labels untranslated item names as English.",
            "English and Chinese dates now use consistent numeric formats.",
            "Settings now loads Early Access renewal details automatically."
        ],
        "1.0.7": [
            "Added Character Reset, allowing eligible users to request an RSI character repair from within Hangar Express.",
            "Improved Simplified Chinese localization across app flows.",
            "Resolved visual inconsistencies across multiple screens for a more consistent interface.",
            "Fixed Buyback CCU value calculation in CCU calculator."
        ]
    ]

    init(environment: AppEnvironment) {
        accountOperations = AccountOperationCoordinator(defaults: environment.userDefaults)
        sessionStore = environment.sessionStore
        snapshotPersistence = SnapshotPersistenceCoordinator(store: environment.snapshotStore)
        imageCache = environment.imageCache
        hangarRepository = environment.hangarRepository
        sensitiveActionAuthorizer = environment.sensitiveActionAuthorizer
        authService = environment.authService
        recaptchaBroker = environment.recaptchaBroker
        authIPRegionChecker = environment.authIPRegionChecker
        authDiagnostics = environment.authDiagnostics
        refreshDiagnostics = environment.refreshDiagnostics
        subscriptionStore = environment.subscriptionStore
        userDefaults = environment.userDefaults
        privacySettings = AppPrivacySettings(defaults: environment.userDefaults)
        responseCache = environment.responseCache
        shipCatalogStore = environment.shipCatalogStore
        shipDetailCatalogStore = environment.shipDetailCatalogStore
    }

    var snapshot: HangarSnapshot? {
        guard case let .loaded(snapshot) = loadState else {
            return nil
        }

        return snapshot
    }

    var hangarLogPresentationKey: HangarLogPresentationKey {
        HangarLogPresentationKey(accountID: session?.id, accountContextID: authenticationFlowID,
            hasSnapshot: snapshot != nil, logContentEpoch: hangarLogContentEpoch,
            previewEpoch: hangarLogPreviewEpoch,
            usesPreview: isRefreshing(.hangarLog) && !hangarLogRefreshPreviewLogs.isEmpty,
            inventoryLookupID: readyInventoryPresentation?.hangarLogLookup.identity,
            isPro: isPro, hangarLogEntryLimit: hangarLogEntryLimit,
            imageReloadToken: hangarFleetImageReloadToken)
    }

    var hangarLogPresentationLogs: [HangarLogEntry] {
        guard snapshot != nil else { return [] }
        if isRefreshing(.hangarLog), !hangarLogRefreshPreviewLogs.isEmpty { return hangarLogRefreshPreviewLogs }
        return snapshot?.hangarLogs ?? []
    }

    var isRefreshing: Bool {
        activeRefreshScope != nil
    }

    var refreshProgress: RefreshProgress? {
        get { refreshPresentation.progress }
        set { refreshPresentation.progress = newValue }
    }

    var concurrentRefreshEntries: [ConcurrentRefreshEntry] {
        get { refreshPresentation.concurrentEntries }
        set { refreshPresentation.concurrentEntries = newValue }
    }

    var refreshIndicatorStyle: RefreshIndicatorStyle {
        get { refreshPresentation.indicatorStyle }
        set { refreshPresentation.indicatorStyle = newValue }
    }

    var isPro: Bool {
        subscriptionStore.isPro
    }

    var refreshWorkerLimit: Int {
        SyncPreferences.maxWorkerCount(isPro: isPro)
    }

    var hangarLogEntryLimit: Int {
        ProSubscriptionConfiguration.hangarLogEntryLimit(isPro: isPro)
    }

    var allowsMultiAccountSwitching: Bool {
        isPro
    }

    var compositeUpgradeThumbnailsEnabled: Bool {
        userDefaults.object(forKey: DisplayPreferences.compositeUpgradeThumbnailModeKey) as? Bool
            ?? DisplayPreferences.compositeUpgradeThumbnailsEnabledByDefault
    }

    var showsUpgradedShipInHangar: Bool {
        userDefaults.object(forKey: DisplayPreferences.hangarUpgradedShipDisplayModeKey) as? Bool
            ?? DisplayPreferences.hangarUpgradedShipDisplayEnabledByDefault
    }

    var canBeginHangarLogOpeningRefresh: Bool {
        session != nil && refreshOperationID == nil && !isRefreshing && !accountOperations.hasMutation
    }

    func isRefreshing(_ scope: RefreshScope) -> Bool {
        guard let activeRefreshScope else {
            return false
        }

        if activeRefreshScope == .full {
            return scope != .hangarLog
        }

        return activeRefreshScope == scope
    }

    func requestItemTranslationPreprocessingForCurrentSnapshot() {
        guard let snapshot else {
            return
        }

        requestItemTranslationPreload(
            for: snapshot,
            promptsWhenCacheIsMissing: false,
            presentation: .visible
        )
    }

    func selectItemTranslationMissMode(_ mode: HangarItemTranslationMissMode) {
        itemTranslationMethodPrompt = nil
        pendingUpgradeItemTranslationMethodPrompt = nil
        userDefaults.set(mode.rawValue, forKey: HangarItemTranslationMissMode.storageKey)
        if let currentVersion = currentAppVersionIdentifier() {
            userDefaults.set(
                currentVersion,
                forKey: Self.itemTranslationMethodAcknowledgedVersionDefaultsKey
            )
        }
        itemTranslationPreprocessPrompt = nil

        guard let snapshot else {
            return
        }

        requestItemTranslationPreload(
            for: snapshot,
            promptsWhenCacheIsMissing: mode == .onDevice,
            presentation: .visible
        )
    }

    func didRefreshHostedItemTranslationDictionary() {
        itemTranslationDictionaryRefreshGeneration &+= 1
    }

    func beginItemTranslationPreprocessing() {
        if let language = itemTranslationPreprocessPrompt?.language {
            dismissedItemTranslationPreprocessLanguages.insert(language)
        }
        itemTranslationPreprocessPrompt = nil

        guard let snapshot else {
            return
        }

        scheduleItemTranslationPreload(for: snapshot, presentation: .visible)
    }

    func requestItemTranslationModelDownload() {
        guard currentHangarItemTranslationMissMode == .onDevice,
              currentHangarItemLanguage == .simplifiedChinese else { return }
        isShowingTranslationModelDownloads = true
    }

    func didInstallItemTranslationModel() {
        guard currentHangarItemTranslationMissMode == .onDevice,
              currentHangarItemLanguage == .simplifiedChinese,
              let snapshot else { return }
        itemTranslationPreprocessPrompt = nil
        scheduleItemTranslationPreload(for: snapshot, presentation: .visible)
    }

    func dismissItemTranslationPreprocessPrompt() {
        if let language = itemTranslationPreprocessPrompt?.language {
            dismissedItemTranslationPreprocessLanguages.insert(language)
        }
        itemTranslationPreprocessPrompt = nil
    }

    func cancelItemTranslationPreload() {
        if let language = itemTranslationPreloadProgress?.language {
            clearPendingItemTranslationPreload(for: language)
        }
        appendItemTranslationPreloadLog("User cancelled translation preload.")
        itemTranslationPreloadTask?.cancel()
        itemTranslationPreloadTask = nil
        itemTranslationPreloadGeneration &+= 1
        itemTranslationPreloadStallTask?.cancel()
        itemTranslationPreloadStallTask = nil
        itemTranslationPreloadProgressDismissalTask?.cancel()
        itemTranslationPreloadProgressDismissalTask = nil
        itemTranslationPreloadProgress = nil
        resetItemTranslationPreloadLogs()
    }

    var quickLoginSessions: [UserSession] {
        let liveSessions = savedSessions.filter { $0.authMode != .developerPreview }
        guard allowsMultiAccountSwitching else {
            return Array(liveSessions.prefix(1))
        }

        return liveSessions
    }

    func prepareSubscriptions() async {
        await subscriptionStore.start()
    }

    func reportPremiumTranslationOccurrencesIfNeeded() async {
        let currentPreload = itemTranslationPreloadTask
        await currentPreload?.value
        guard isPro,
              currentHangarItemTranslationMissMode == .cloudReview,
              let snapshot else {
            return
        }
        requestItemTranslationPreload(
            for: snapshot,
            promptsWhenCacheIsMissing: false
        )
    }

    func bootstrap() async {
        guard !hasBootstrapped else {
            return
        }

        hasBootstrapped = true
        let activity = StartupActivity(kind: .launch)
        startupActivity = activity
        authDiagnostics.record(
            stage: "app.bootstrap",
            summary: "Bootstrapping the app and restoring saved RSI sessions."
        )
        let generation = accountOperations.generation
        defer { finishStartup(activity) }
        do {
            let stored = try await sessionStore.loadSnapshot()
            guard generation == accountOperations.generation else { return }
            applyStoredSessions(stored, resetContent: true)
            // Restoring the initial account invalidates old account work, including its banner.
            startupActivity = activity
        } catch {
            guard generation == accountOperations.generation else { return }
            hasBootstrapped = false
            presentSessionStorageError(error)
            return
        }
        let afterUpdate = detectAppUpdateIfNeeded()
        scheduleSilentItemTranslationDictionaryRefreshIfNeeded()
        await reconcileLaunchState(afterUpdate: afterUpdate)
        if let prompt = pendingUpgradeItemTranslationMethodPrompt {
            pendingUpgradeItemTranslationMethodPrompt = nil
            itemTranslationMethodPrompt = prompt
        }
    }

    private func startupErrorMessage(_ message: String) -> String {
        guard let activity = startupActivity, !activity.isComplete else { return message }
        let context = activity.kind == .launch
            ? AppLocalizer.string("Error while opening the app")
            : AppLocalizer.string("Error while resuming the app")
        return context + "\n" + message
    }

    func finishStartup(_ activity: StartupActivity) {
        guard startupActivity?.id == activity.id else { return }
        guard !Task.isCancelled, session != nil, snapshot != nil, !isRefreshing,
              lastRefreshErrorMessage == nil, sessionStorageErrorMessage == nil,
              snapshotStorageErrorMessage == nil, reauthenticationPrompt == nil else {
            startupActivity = nil
            return
        }
        startupActivity?.isComplete = true
    }

    func enablePreviewSession() async {
        guard beginAccountTransition() else { return }
        defer { accountTransitionInProgress = false }
        let preview = UserSession.preview
        guard await persistSession(preview, resetContent: true) else { return }
        accountTransitionInProgress = false
        await refresh(scope: .full)
    }

    func completeAuthentication(_ session: UserSession, expectedFlowID: UUID? = nil) async {
        if let expectedFlowID, expectedFlowID != authenticationFlowID { return }
        guard beginAccountTransition() else { return }
        defer { accountTransitionInProgress = false }
        guard await persistSession(session, resetContent: true) else { return }
        reauthenticationPrompt = nil
        pendingAuthenticationDraft = nil
        authDiagnostics.record(
            stage: "auth.complete",
            summary: "Authentication completed. Starting a full refresh for the signed-in account.",
            detail: "displayName=\(session.displayName), cookieCount=\(session.cookies.count)"
        )
        accountTransitionInProgress = false
        await refresh(scope: .full)
    }

    func clearSession() async {
        guard beginAccountTransition() else { return }
        defer { accountTransitionInProgress = false }
        await authService.cancelPendingAuthentication()
        authDiagnostics.record(
            stage: "auth.clear-session",
            summary: "Clearing the active RSI session and local snapshot state."
        )
        guard await changeStoredSessions(resetContent: true, operation: { try await self.sessionStore.clear() }) else { return }
        reauthenticationPrompt = nil
        pendingAuthenticationDraft = nil
        await clearSnapshotStorage()
        selectedTab = .hangar
    }

    func clearSavedKeychainContent() async {
        guard beginAccountTransition() else { return }
        defer { accountTransitionInProgress = false }
        await authService.cancelPendingAuthentication()
        authDiagnostics.record(
            stage: "auth.clear-keychain",
            summary: "Removing all saved RSI accounts, cookies, and credentials from Keychain.",
            level: .warning
        )
        guard await changeStoredSessions(resetContent: true, operation: { try await self.sessionStore.clear() }) else { return }
        reauthenticationPrompt = nil
        pendingAuthenticationDraft = nil
        rewardHistory.clear()
        CCUShipHistory.clearAll(in: userDefaults)
        authenticationFlowID = UUID()
        selectedTab = .hangar
    }

    func beginAddingAccount() async {
        let savedLiveSessionCount = savedSessions.filter { $0.authMode != .developerPreview }.count
        guard allowsMultiAccountSwitching || savedLiveSessionCount == 0 else {
            await subscriptionStore.purchasePro()
            return
        }

        guard beginAccountTransition() else { return }
        defer { accountTransitionInProgress = false }
        await authService.cancelPendingAuthentication()
        authDiagnostics.record(
            stage: "auth.add-account",
            summary: "Opening a fresh sign-in flow for a new or replacement RSI account."
        )
        reauthenticationPrompt = nil
        pendingAuthenticationDraft = nil
        session = nil
        lastRefreshAt = nil
        loadState = .idle
        refreshProgress = nil
        concurrentRefreshEntries = []
        lastRefreshErrorMessage = nil
        lastRefreshErrorScope = nil
        activeRefreshScope = nil
    }

    func switchAccount(to id: UserSession.ID) async {
        guard session?.id != id else {
            return
        }

        guard allowsMultiAccountSwitching || savedSessions.first?.id == id else {
            await subscriptionStore.purchasePro()
            return
        }

        guard beginAccountTransition() else { return }
        defer { accountTransitionInProgress = false }
        await authService.cancelPendingAuthentication()
        authDiagnostics.record(
            stage: "auth.switch-account",
            summary: "Switching to another saved RSI account."
        )
        guard await changeStoredSessions(resetContent: true, operation: { try await self.sessionStore.selectSession(id: id) }) else { return }
        reauthenticationPrompt = nil
        pendingAuthenticationDraft = nil

        accountTransitionInProgress = false
        if let session {
            let generation = accountOperations.generation
            let restoredSnapshot = await restoreCachedSnapshot(for: session)
            guard generation == accountOperations.generation, self.session?.id == session.id else { return }
            if !restoredSnapshot {
                await refresh(scope: .full)
            }
        }
    }

    func removeSavedAccount(id: UserSession.ID) async {
        let wasActiveSession = session?.id == id
        let removedSession = savedSessions.first(where: { $0.id == id })
        guard beginAccountTransition(invalidate: wasActiveSession) else { return }
        defer { accountTransitionInProgress = false }
        await authService.cancelPendingAuthentication()
        authDiagnostics.record(
            stage: "auth.remove-saved-account",
            summary: "Removing a saved RSI account from local storage.",
            detail: "wasActive=\(wasActiveSession)",
            level: .warning
        )
        guard await changeStoredSessions(resetContent: wasActiveSession, operation: { try await self.sessionStore.deleteSession(id: id) }) else { return }
        if let removedSession {
            rewardHistory.remove(account: removedSession.accountKey)
            ccuShipHistory(for: removedSession).clear()
            do { try await snapshotPersistence.delete(for: removedSession) }
            catch { snapshotStorageErrorMessage = AppLocalizer.errorDescription(error) }
        }
        if wasActiveSession {
            reauthenticationPrompt = nil
        }

        accountTransitionInProgress = false
        if wasActiveSession, let session {
            let generation = accountOperations.generation
            let restoredSnapshot = await restoreCachedSnapshot(for: session)
            guard generation == accountOperations.generation, self.session?.id == session.id else { return }
            if !restoredSnapshot {
                await refresh(scope: .full)
            }
        }
    }

    func openSavedAccount(id: UserSession.ID) async {
        guard let savedSession = savedSessions.first(where: { $0.id == id }) else {
            return
        }

        if !allowsMultiAccountSwitching,
           session?.id != id,
           savedSessions.first?.id != id {
            await subscriptionStore.purchasePro()
            return
        }

        if savedSession.cookies.isEmpty {
            authDiagnostics.record(
                stage: "auth.saved-account",
                summary: "The selected saved account does not have reusable RSI cookies and needs a fresh sign-in.",
                detail: "displayName=\(savedSession.displayName)",
                level: .warning
            )
            await transitionToAuthentication(
                using: savedSession,
                notice: AppLocalizer.string("This saved RSI account needs a fresh sign-in before live refresh can continue.")
            )
            return
        }

        authDiagnostics.record(
            stage: "auth.saved-account",
            summary: "Opening a saved RSI account with stored cookies.",
            detail: "displayName=\(savedSession.displayName), cookieCount=\(savedSession.cookies.count)"
        )
        await switchAccount(to: id)
    }

    func refresh(scope: RefreshScope = .full, affectedPledgeIDs: [Int]? = nil,
                 indicatorStyle: RefreshIndicatorStyle = .standardCard) async {
        guard session != nil, refreshOperationID == nil else { return }
        let reservation = UUID()
        let generation = accountOperations.generation
        refreshOperationID = reservation
        defer {
            if refreshOperationID == reservation { refreshOperationID = nil }
            if Task.isCancelled && generation == accountOperations.generation {
                refreshOperationID = nil
                clearRefreshPresentation()
                if case .loading = loadState { loadState = .idle }
            }
        }
        let inherited = AccountOperationContext.owner
        if accountOperations.hasMutation && inherited?.mutation != true {
            guard accountOperations.isReconciling else { return }
            cancelSilentHangarActionReconciliation()
        }
        do {
            try await withOwnedAccountOperation(mutation: false) {
                guard let owner = AccountOperationContext.owner else { return }
                self.refreshOperationID = owner.id
                defer {
                    if self.refreshOperationID == owner.id {
                        if Task.isCancelled && self.accountOperations.isCurrent(owner, session: self.session) {
                            self.clearRefreshPresentation()
                            if case .loading = self.loadState { self.loadState = .idle }
                        }
                        self.refreshOperationID = nil
                    }
                }
                await self.performRefresh(scope: scope, affectedPledgeIDs: affectedPledgeIDs, indicatorStyle: indicatorStyle)
            }
        } catch { /* Cancelled/obsolete reads never surface account errors. */ }
    }

    private func performRefresh(
        scope: RefreshScope,
        affectedPledgeIDs: [Int]?,
        indicatorStyle: RefreshIndicatorStyle
    ) async {
        cancelSilentHangarActionReconciliation()

        guard let session else {
            loadState = .idle
            return
        }

        guard !isRefreshing else {
            return
        }

        let performanceInterval = PerformanceTrace.begin("Refresh")
        defer { PerformanceTrace.end("Refresh", performanceInterval) }
        let existingSnapshot = snapshot
        let recoveryStamp = accountOperations.recoveryReadStamp(session)
        let resolvedScope = existingSnapshot == nil && scope != .hangarLog ? RefreshScope.full : scope
        #if DEBUG || HANGAR_BENCHMARKS
        let networkProfileID = PerformanceNetworkMetrics.shared.begin(scope: String(describing: resolvedScope))
        defer {
            if let networkProfileID {
                PerformanceNetworkMetrics.shared.end(networkProfileID, visibleError: lastRefreshErrorMessage != nil)
            }
        }
        #endif
        if resolvedScope == .hangarLog {
            hangarLogRefreshPreviewLogs = existingSnapshot?.hangarLogs ?? []
        } else {
            hangarLogRefreshPreviewLogs = []
        }

        if resolvedScope == .full || resolvedScope == .hangar {
            await shipCatalogStore.invalidateFreshness()
            await shipDetailCatalogStore.invalidateFreshness()
        }
        guard currentAccountOperationIsValid else { return }

        postRefreshImageTask?.cancel()
        if existingSnapshot == nil {
            loadState = .loading
        }
        lastRefreshErrorMessage = nil
        lastRefreshErrorScope = nil

        activeRefreshScope = resolvedScope
        prepareRefreshPresentationForNewRefresh()
        refreshIndicatorStyle = indicatorStyle
        concurrentRefreshEntries = initialConcurrentRefreshEntries(for: session, scope: resolvedScope)
        refreshProgress = concurrentRefreshEntries.isEmpty ? initialProgress(for: session, scope: resolvedScope) : nil
        beginRefreshDiagnostics(for: resolvedScope, session: session)
        let owner = AccountOperationContext.owner
        let progressRelay = RefreshProgressDisplayRelay { [weak self] progress in
            guard let self, self.currentAccountOperationIsValid(owner) else { return }
            self.applyIncomingRefreshProgress(progress)
        }
        defer {
            progressRelay.cancel()
        }

        do {
            let snapshot: HangarSnapshot
            if resolvedScope == .full, session.authMode != .developerPreview {
                refreshProgress = nil
                snapshot = try await refreshFullSnapshotConcurrently(
                    for: session,
                    existingSnapshot: existingSnapshot,
                    progressRelay: progressRelay
                )
            } else {
                let hangarLogBatchHandler = hangarLogBatchHandler(
                    for: resolvedScope,
                    fallbackSnapshot: existingSnapshot
                )
                snapshot = try await refreshedSnapshot(
                    for: session,
                    existingSnapshot: existingSnapshot,
                    scope: resolvedScope,
                    affectedPledgeIDs: affectedPledgeIDs,
                    hangarLogBatchHandler: hangarLogBatchHandler
                ) { progress in
                    progressRelay.submit(progress)
                }
            }

            try requireCurrentAccountOperation()
            let currentFailures = resolvedScope.snapshotSections.filter { snapshot.sections[$0].failedAt != nil }
            let failedSectionNames = currentFailures.map(\.title).joined(separator: ", ")
            completeVisibleRefresh(
                snapshot,
                diagnosticsStage: currentFailures.isEmpty ? "refresh.complete" : "refresh.partial",
                diagnosticsSummary: currentFailures.isEmpty
                    ? "\(refreshScopeDisplayName(resolvedScope)) refresh finished successfully."
                    : "\(refreshScopeDisplayName(resolvedScope)) refresh finished with failed sections: \(failedSectionNames). Previously saved data is shown where available.",
                diagnosticsLevel: currentFailures.isEmpty ? .info : .warning
            )
            if !currentFailures.isEmpty {
                lastRefreshErrorMessage = startupErrorMessage(
                    AppLocalizer.format("Some sections could not refresh: %@. Previously saved data is shown where available.", failedSectionNames)
                )
                lastRefreshErrorScope = resolvedScope
                if currentFailures.contains(where: { snapshot.sections[$0].requiresAuthentication }) {
                    reauthenticationPrompt = ReauthenticationPrompt(
                        title: AppLocalizer.string("Sign In Again"),
                        message: startupErrorMessage(AppLocalizer.string("Your saved RSI session expired. Sign in again to continue refreshing live data."))
                    )
                }
            }
            requestItemTranslationPreload(for: snapshot, promptsWhenCacheIsMissing: true)
            persistSnapshotInBackground(snapshot, for: session)
            await persistResolvedAccountIdentityIfNeeded(from: snapshot, baseSession: session)
            guard currentAccountOperationIsValid else { return }
            if (resolvedScope == .full || resolvedScope == .hangar), snapshot.sections.hangar.failedAt == nil {
                accountOperations.recordRecoveryRead(session, stamp: recoveryStamp)
            }
            schedulePostRefreshImageInvalidation(
                for: resolvedScope,
                previousSnapshot: existingSnapshot,
                refreshedSnapshot: snapshot
            )
            return
        } catch {
            guard currentAccountOperationIsValid else { return }
            if error is CancellationError { clearRefreshPresentation(); return }
            if await handleReauthenticationIfNeeded(
                for: error,
                session: session,
                existingSnapshot: existingSnapshot
            ) {
                if currentAccountOperationIsValid { clearRefreshPresentation() }
                return
            }

            let message = startupErrorMessage(AppLocalizer.format(
                "Unable to refresh %@. %@",
                resolvedScope.errorSubject,
                AppLocalizer.errorDescription(error)
            ))
            let partialHangarLogSnapshot = resolvedScope == .hangarLog
                ? partialHangarLogRefreshSnapshot(fallbackSnapshot: existingSnapshot)
                : nil
            let fallbackSnapshot = resolvedScope == .hangarLog
                ? (partialHangarLogSnapshot ?? snapshot ?? existingSnapshot)
                : existingSnapshot
            if let fallbackSnapshot {
                var states = fallbackSnapshot.sections
                for section in resolvedScope.snapshotSections { states[section].failedAt = .now }
                let retained = fallbackSnapshot.replacingSections(states)
                loadState = .loaded(retained)
                persistSnapshotInBackground(retained, for: session)
                presentRefreshError(message, scope: resolvedScope, error: error)
            } else {
                presentRefreshError(message, scope: resolvedScope, error: error)
                loadState = .failed(message)
            }
        }

        if currentAccountOperationIsValid { clearRefreshPresentation() }
    }

    private func completeVisibleRefresh(
        _ snapshot: HangarSnapshot,
        diagnosticsStage: String,
        diagnosticsSummary: String,
        diagnosticsLevel: RefreshDiagnosticsStore.Entry.Level = .info
    ) {
        lastRefreshAt = snapshot.lastSyncedAt
        loadState = .loaded(snapshot)
        lastRefreshErrorMessage = nil
        lastRefreshErrorScope = nil
        clearRefreshPresentation()
        refreshDiagnostics.record(
            stage: diagnosticsStage,
            summary: diagnosticsSummary,
            level: diagnosticsLevel
        )
    }

    private func partialHangarLogRefreshSnapshot(fallbackSnapshot: HangarSnapshot?) -> HangarSnapshot? {
        guard !hangarLogRefreshPreviewLogs.isEmpty,
              let baseSnapshot = snapshot ?? fallbackSnapshot else {
            return nil
        }

        return baseSnapshot.updatingHangarLogs(
            hangarLogs: hangarLogRefreshPreviewLogs,
            lastSyncedAt: baseSnapshot.lastSyncedAt
        )
    }

    private func hangarLogBatchHandler(
        for scope: RefreshScope,
        fallbackSnapshot: HangarSnapshot?
    ) -> HangarLogBatchHandler? {
        guard scope == .hangarLog else {
            return nil
        }

        let owner = AccountOperationContext.owner
        return { [weak self] hangarLogs in
            guard let self, self.currentAccountOperationIsValid(owner),
                  !hangarLogs.isEmpty else {
                return
            }

            self.hangarLogRefreshPreviewLogs = hangarLogs
        }
    }

    private func clearRefreshPresentation() {
        completedRefreshPresentationDismissalTask?.cancel()
        completedRefreshPresentationDismissalTask = nil
        suppressesRefreshProgressUntilNextRefresh = true
        refreshIndicatorStyle = .standardCard
        refreshProgress = nil
        concurrentRefreshEntries = []
        activeRefreshScope = nil
        hangarLogRefreshPreviewLogs = []
    }

    private func persistSnapshotInBackground(_ snapshot: HangarSnapshot, for session: UserSession) {
        guard currentAccountOperationIsValid, self.session?.id == session.id,
              let owner = try? accountOperations.begin(session: session, mutation: false) else { return }
        // Reserve the write synchronously before creating a task. Task scheduling
        // must not reorder the snapshots accepted by the UI owner.
        let receipt = snapshotPersistence.submit(snapshot, for: session)
        let jobID = UUID()
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.accountOperations.finish(owner, session: session, succeeded: true)
                self.accountOperations.finishedJob(jobID)
            }
            do { _ = try await receipt.value() }
            catch {
                if self.currentAccountOperationIsValid(owner) {
                    self.snapshotStorageErrorMessage = AppLocalizer.errorDescription(error)
                }
            }
        }
        accountOperations.track(owner, id: jobID) { task.cancel() }
    }

    @discardableResult
    private func saveSnapshotOffMainActor(_ snapshot: HangarSnapshot, for session: UserSession) async -> Bool {
        guard currentAccountOperationIsValid, self.session?.id == session.id else { return false }
        let receipt = snapshotPersistence.submit(snapshot, for: session)
        do { return try await receipt.value() == .persisted }
        catch {
            if currentAccountOperationIsValid { snapshotStorageErrorMessage = AppLocalizer.errorDescription(error) }
            return false
        }
    }

    private func clearSnapshotStorage() async {
        rewardHistory.clear()
        CCUShipHistory.clearAll(in: userDefaults)
        do { try await snapshotPersistence.clear() }
        catch { snapshotStorageErrorMessage = AppLocalizer.errorDescription(error) }
    }

    private func resetItemTranslationPreloadLogs() {
        itemTranslationPreloadLogEntries.removeAll(keepingCapacity: true)
    }

    private func appendItemTranslationPreloadLog(_ message: String) {
        itemTranslationPreloadLogEntries.append(
            ItemTranslationPreloadLogEntry(
                occurredAt: .now,
                message: message
            )
        )

        if itemTranslationPreloadLogEntries.count > Self.itemTranslationPreloadMaximumLogEntries {
            itemTranslationPreloadLogEntries.removeFirst(
                itemTranslationPreloadLogEntries.count - Self.itemTranslationPreloadMaximumLogEntries
            )
        }

#if DEBUG
        print("ItemTranslationPreload: \(message)")
#endif
    }

    private var currentHangarItemLanguage: HangarItemLanguage {
        HangarItemLanguage.resolved(
            forAppLanguageRawValue: userDefaults.string(forKey: AppLanguage.storageKey)
                ?? AppLanguage.system.rawValue
        )
    }

    private var currentHangarItemTranslationMissMode: HangarItemTranslationMissMode {
        HangarItemTranslationMissMode.resolved(
            from: userDefaults.string(
                forKey: HangarItemTranslationMissMode.storageKey
            ) ?? HangarItemTranslationMissMode.onDevice.rawValue
        )
    }

    private func pendingItemTranslationPreloadLanguage() -> HangarItemLanguage? {
        guard let rawValue = userDefaults.string(forKey: Self.itemTranslationPendingPreloadLanguageDefaultsKey) else {
            return nil
        }

        let language = HangarItemLanguage.resolved(from: rawValue)
        return language.translationLocaleIdentifier == nil ? nil : language
    }

    private func markPendingItemTranslationPreload(for language: HangarItemLanguage) {
        guard language.translationLocaleIdentifier != nil else {
            clearPendingItemTranslationPreload(for: language)
            return
        }

        userDefaults.set(language.rawValue, forKey: Self.itemTranslationPendingPreloadLanguageDefaultsKey)
    }

    private func clearPendingItemTranslationPreload(for language: HangarItemLanguage? = nil) {
        guard let language else {
            userDefaults.removeObject(forKey: Self.itemTranslationPendingPreloadLanguageDefaultsKey)
            return
        }

        guard pendingItemTranslationPreloadLanguage() == language else {
            return
        }

        userDefaults.removeObject(forKey: Self.itemTranslationPendingPreloadLanguageDefaultsKey)
    }

    private func requestItemTranslationPreload(
        for snapshot: HangarSnapshot,
        promptsWhenCacheIsMissing: Bool,
        presentation: ItemTranslationPreloadPresentation = .silent
    ) {
        let language = currentHangarItemLanguage
        guard language.translationLocaleIdentifier != nil else {
            itemTranslationPreloadTask?.cancel()
            itemTranslationPreloadTask = nil
            itemTranslationPreloadGeneration &+= 1
            itemTranslationPreloadStallTask?.cancel()
            itemTranslationPreloadStallTask = nil
            itemTranslationPreloadProgressDismissalTask?.cancel()
            itemTranslationPreloadProgressDismissalTask = nil
            itemTranslationPreloadProgress = nil
            cloudItemTranslationUploadProgress = nil
            resetItemTranslationPreloadLogs()
            itemTranslationPreprocessPrompt = nil
            clearPendingItemTranslationPreload()
            return
        }

        guard !suspendedItemTranslationAutoPreloadLanguages.contains(language) else {
            appendItemTranslationPreloadLog("Automatic translation preload skipped while waiting for cache-clear rebuild confirmation.")
            return
        }

        let cacheService = OnDeviceHangarItemTranslationService.shared
        if !cacheService.isCacheReady {
            let generation = accountOperations.generation
            let accountID = session?.id
            itemTranslationPreloadTask?.cancel()
            itemTranslationPreloadTask = Task { @MainActor [weak self] in
                await cacheService.prepareCache()
                guard let self, !Task.isCancelled, generation == self.accountOperations.generation,
                      accountID == self.session?.id, language == self.currentHangarItemLanguage else { return }
                self.requestItemTranslationPreload(for: snapshot, promptsWhenCacheIsMissing: promptsWhenCacheIsMissing, presentation: presentation)
            }
            return
        }

        let resumesPendingPreload = pendingItemTranslationPreloadLanguage() == language
        if promptsWhenCacheIsMissing,
           currentHangarItemTranslationMissMode == .onDevice,
           !resumesPendingPreload,
           !OnDeviceHangarItemTranslationService.shared.hasAvailableCache(for: language) {
            guard !dismissedItemTranslationPreprocessLanguages.contains(language) else {
                appendItemTranslationPreloadLog(
                    "Automatic translation preload skipped because missing-cache prompt was dismissed for language=\(language.rawValue)."
                )
                return
            }

            itemTranslationPreloadTask?.cancel()
            itemTranslationPreloadTask = nil
            itemTranslationPreloadGeneration &+= 1
            itemTranslationPreloadStallTask?.cancel()
            itemTranslationPreloadStallTask = nil
            resetItemTranslationPreloadLogs()
            appendItemTranslationPreloadLog("Saved preprocessed cache not found for language=\(language.rawValue); showing prompt.")
            itemTranslationPreprocessPrompt = ItemTranslationPreprocessPrompt(
                language: language,
                reason: .missingCache
            )
            return
        }

        scheduleItemTranslationPreload(
            for: snapshot,
            presentation: resumesPendingPreload ? .visible : presentation
        )
    }

    private func scheduleItemTranslationPreload(
        for snapshot: HangarSnapshot,
        presentation: ItemTranslationPreloadPresentation
    ) {
        let language = currentHangarItemLanguage
        guard language.translationLocaleIdentifier != nil else {
            itemTranslationPreloadTask?.cancel()
            itemTranslationPreloadTask = nil
            itemTranslationPreloadGeneration &+= 1
            itemTranslationPreloadStallTask?.cancel()
            itemTranslationPreloadStallTask = nil
            itemTranslationPreloadProgressDismissalTask?.cancel()
            itemTranslationPreloadProgressDismissalTask = nil
            itemTranslationPreloadProgress = nil
            resetItemTranslationPreloadLogs()
            clearPendingItemTranslationPreload()
            return
        }

        let missMode = currentHangarItemTranslationMissMode
        let isPremiumSubscriber = subscriptionStore.isPro
        let sources: [String]
        switch missMode {
        case .onDevice:
            sources = itemTranslationPreloadSources(for: snapshot)
            guard !sources.isEmpty else {
                resetItemTranslationPreloadLogs()
                appendItemTranslationPreloadLog("No preload source strings were found in the current snapshot.")
                clearPendingItemTranslationPreload(for: language)
                return
            }
        case .cloudReview:
            sources = []
        }

        itemTranslationPreloadTask?.cancel()
        itemTranslationPreloadGeneration &+= 1
        let preloadGeneration = itemTranslationPreloadGeneration
        let showsProgress = presentation == .visible
        resetItemTranslationPreloadLogs()
        itemTranslationPreloadStallTask?.cancel()
        itemTranslationPreloadStallTask = nil
        itemTranslationPreloadProgressDismissalTask?.cancel()
        itemTranslationPreloadProgressDismissalTask = nil
        itemTranslationPreloadProgress = nil
        cloudItemTranslationUploadProgress = nil
        appendItemTranslationPreloadLog(
            "Scheduled \(showsProgress ? "visible" : "silent") \(missMode.rawValue) preload. generation=\(preloadGeneration), language=\(language.rawValue), sourceCandidates=\(sources.count)."
        )
        appendItemTranslationPreloadLog("Fetching hosted item translation dictionary.")
        itemTranslationPreloadTask = Task.detached(priority: .utility) { [weak self] in
            guard let self else {
                return
            }

            let dictionaryResult = await Self.loadItemTranslationDictionary(
                for: language,
                timeoutNanoseconds: Self.itemTranslationDictionaryLoadTimeoutNanoseconds
            )

            switch dictionaryResult {
            case let .loaded(dictionary):
                await self.appendItemTranslationPreloadLog(
                    "Dictionary loaded. locale=\(dictionary.locale), version=\(dictionary.version), entries=\(dictionary.entries.count)."
                )
            case .unavailable:
                await self.appendItemTranslationPreloadLog("Dictionary unavailable from network and disk cache.")
            case .timedOut:
                await self.appendItemTranslationPreloadLog("Dictionary lookup timed out before returning cached or remote data.")
            }
            let itemTranslator = HangarItemTranslator(
                language: language,
                dictionary: dictionaryResult.dictionary
            )
            if missMode == .cloudReview {
                let outcome = await RemoteHangarItemTranslationSubmissionStore.shared
                    .submitSuggestions(
                        for: snapshot,
                        excluding: dictionaryResult.dictionary,
                        mode: missMode,
                        isPremiumSubscriber: isPremiumSubscriber,
                        progressHandler: { progress in
                            self.applyCloudItemTranslationUploadProgress(
                                progress,
                                generation: preloadGeneration
                            )
                        }
                    )
                await self.applyCloudItemTranslationSubmissionOutcome(
                    outcome,
                    language: language,
                    generation: preloadGeneration
                )
                return
            }
            if showsProgress {
                await OnDeviceHangarItemTranslationService.shared.preloadTranslations(
                    for: sources,
                    using: itemTranslator,
                    progressHandler: { progress in
                        self.applyItemTranslationPreloadProgress(
                            progress,
                            language: language,
                            generation: preloadGeneration
                        )
                    },
                    logHandler: { message in
                        self.appendItemTranslationPreloadLog(message)
                    }
                )
            } else {
                await OnDeviceHangarItemTranslationService.shared.preloadTranslations(
                    for: sources,
                    using: itemTranslator,
                    progressHandler: { progress in
                        self.applySilentItemTranslationPreloadProgress(
                            progress,
                            language: language,
                            generation: preloadGeneration
                        )
                    },
                    logHandler: { message in
                        self.appendItemTranslationPreloadLog(message)
                    }
                )
            }
        }
    }

    private func applyCloudItemTranslationSubmissionOutcome(
        _ outcome: RemoteHangarItemTranslationSubmissionOutcome,
        language: HangarItemLanguage,
        generation: Int
    ) {
        guard generation == itemTranslationPreloadGeneration else {
            return
        }
        clearPendingItemTranslationPreload(for: language)
        itemTranslationPreloadProgress = nil

        let message: String
        switch outcome {
        case .disabled:
            cloudItemTranslationUploadProgress = nil
            message = "Cloud Review is disabled; no suggestion request was sent."
        case .dictionaryUnavailable:
            cloudItemTranslationUploadProgress = nil
            message = "Cloud Review skipped because no verified hosted dictionary was available."
        case .noEligibleCandidates:
            cloudItemTranslationUploadProgress = nil
            message = "Cloud Review found no eligible catalog terminology."
        case .alreadySubmitted:
            cloudItemTranslationUploadProgress = nil
            message = "Cloud Review has no terms eligible for submission at this dictionary version."
        case let .submitted(count):
            cloudItemTranslationUploadProgress = nil
            message = "Cloud Review queued \(count) catalog term\(count == 1 ? "" : "s") for review."
        case let .unavailable(count):
            if let progress = cloudItemTranslationUploadProgress {
                cloudItemTranslationUploadProgress = CloudItemTranslationUploadProgress(
                    phase: .interrupted,
                    completedCount: progress.completedCount,
                    totalCount: progress.totalCount
                )
            }
            message = "Cloud Review could not queue \(count) catalog term\(count == 1 ? "" : "s"); retry state was saved."
        }
        appendItemTranslationPreloadLog(message)
    }

    private func applyCloudItemTranslationUploadProgress(
        _ progress: RemoteHangarItemTranslationUploadProgress,
        generation: Int
    ) {
        guard generation == itemTranslationPreloadGeneration else {
            return
        }
        cloudItemTranslationUploadProgress = CloudItemTranslationUploadProgress(
            phase: .uploading,
            completedCount: progress.completedCount,
            totalCount: progress.totalCount
        )
    }

    private nonisolated static func loadItemTranslationDictionary(
        for language: HangarItemLanguage,
        timeoutNanoseconds: UInt64
    ) async -> ItemTranslationDictionaryLoadResult {
        await withTaskGroup(of: ItemTranslationDictionaryLoadResult.self) { group in
            group.addTask {
                let dictionary = await HostedHangarItemTranslationStore.shared.dictionary(
                    for: language,
                    using: HostedHangarItemTranslationClient(language: language),
                    preferCachedData: true
                )

                if let dictionary {
                    return .loaded(dictionary)
                }

                return .unavailable
            }

            group.addTask {
                try? await Task.sleep(nanoseconds: timeoutNanoseconds)
                return .timedOut
            }

            let result = await group.next() ?? .unavailable
            group.cancelAll()
            return result
        }
    }

    private func applySilentItemTranslationPreloadProgress(
        _ progress: OnDeviceHangarItemTranslationPreloadProgress,
        language: HangarItemLanguage,
        generation: Int
    ) {
        guard generation == itemTranslationPreloadGeneration else {
            return
        }

        let phase = ItemTranslationPreloadProgress.Phase(progress.phase)
        appendItemTranslationPreloadLog(
            "Silent progress updated. phase=\(phase), completed=\(progress.completedUnitCount), total=\(progress.totalUnitCount)."
        )

        if phase == .finished {
            clearPendingItemTranslationPreload(for: language)
        } else if progress.totalUnitCount > 0 {
            markPendingItemTranslationPreload(for: language)
        }
    }

    private func applyItemTranslationPreloadProgress(
        _ progress: OnDeviceHangarItemTranslationPreloadProgress,
        language: HangarItemLanguage,
        generation: Int
    ) {
        guard generation == itemTranslationPreloadGeneration else {
            return
        }

        let displayProgress = ItemTranslationPreloadProgress(
            language: language,
            phase: ItemTranslationPreloadProgress.Phase(progress.phase),
            completedUnitCount: progress.completedUnitCount,
            totalUnitCount: progress.totalUnitCount
        )

        appendItemTranslationPreloadLog(
            "Progress updated. phase=\(displayProgress.phase), completed=\(displayProgress.completedUnitCount), total=\(displayProgress.totalUnitCount)."
        )

        if displayProgress.phase == .finished,
           displayProgress.totalUnitCount == 0 {
            clearPendingItemTranslationPreload(for: language)
            itemTranslationPreloadProgress = nil
            itemTranslationPreloadStallTask?.cancel()
            itemTranslationPreloadStallTask = nil
            itemTranslationPreloadProgressDismissalTask?.cancel()
            itemTranslationPreloadProgressDismissalTask = nil
            return
        }

        if displayProgress.totalUnitCount > 0 {
            markPendingItemTranslationPreload(for: language)
        }

        itemTranslationPreloadProgress = displayProgress
        itemTranslationPreloadStallTask?.cancel()
        itemTranslationPreloadStallTask = nil
        itemTranslationPreloadProgressDismissalTask?.cancel()
        itemTranslationPreloadProgressDismissalTask = nil

        if displayProgress.isTerminal {
            if displayProgress.phase == .finished {
                clearPendingItemTranslationPreload(for: language)
                scheduleItemTranslationPreloadProgressDismissal()
            }
            return
        }

        scheduleItemTranslationPreloadStallTimeout(
            for: displayProgress,
            generation: generation
        )
    }

    private func scheduleItemTranslationPreloadStallTimeout(
        for observedProgress: ItemTranslationPreloadProgress,
        generation: Int
    ) {
        let timeoutNanoseconds: UInt64
        switch observedProgress.phase {
        case .preparing:
            timeoutNanoseconds = Self.itemTranslationPreloadPreparingTimeoutNanoseconds
        case .translating:
            timeoutNanoseconds = Self.itemTranslationPreloadTranslatingTimeoutNanoseconds
        case .finished, .downloadRequired, .unavailable, .failed, .timedOut:
            return
        }

        itemTranslationPreloadStallTask?.cancel()
        appendItemTranslationPreloadLog(
            "Armed stall watchdog. phase=\(observedProgress.phase), timeoutSeconds=\(timeoutNanoseconds / 1_000_000_000)."
        )
        itemTranslationPreloadStallTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: timeoutNanoseconds)
            guard !Task.isCancelled else {
                return
            }

            await MainActor.run {
                guard let self,
                      generation == self.itemTranslationPreloadGeneration,
                      self.itemTranslationPreloadProgress == observedProgress else {
                    return
                }

                self.itemTranslationPreloadTask?.cancel()
                self.itemTranslationPreloadTask = nil
                self.itemTranslationPreloadGeneration &+= 1
                self.itemTranslationPreloadStallTask = nil
                self.appendItemTranslationPreloadLog(
                    "Stall watchdog fired. phase=\(observedProgress.phase), completed=\(observedProgress.completedUnitCount), total=\(observedProgress.totalUnitCount)."
                )
                self.itemTranslationPreloadProgress = ItemTranslationPreloadProgress(
                    language: observedProgress.language,
                    phase: .timedOut,
                    completedUnitCount: observedProgress.completedUnitCount,
                    totalUnitCount: observedProgress.totalUnitCount
                )
            }
        }
    }

    private func scheduleItemTranslationPreloadProgressDismissal() {
        itemTranslationPreloadProgressDismissalTask?.cancel()
        itemTranslationPreloadProgressDismissalTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else {
                return
            }

            await MainActor.run {
                self?.itemTranslationPreloadProgress = nil
                self?.itemTranslationPreloadProgressDismissalTask = nil
            }
        }
    }

    private func itemTranslationPreloadSources(for snapshot: HangarSnapshot) -> [String] {
        var sources: [String] = []
        var seenSources = Set<String>()

        func add(_ source: String?) {
            let trimmedSource = source?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !trimmedSource.isEmpty,
                  seenSources.insert(trimmedSource).inserted else {
                return
            }

            sources.append(trimmedSource)
        }

        for package in snapshot.packages {
            add(package.title)
            add(package.debugDisplayTitle(showsUpgradedShipInHangar: showsUpgradedShipInHangar))
            for item in package.contents {
                add(item.title)
                add("\(item.category.rawValue) • \(item.detail)")

                if let pricing = item.upgradePricing {
                    add(pricing.sourceShipName)
                    add(pricing.targetShipName)
                }
            }
        }

        for ship in snapshot.fleet {
            add(ship.displayName)
            add(ship.manufacturer)
            add(FleetPresentationFormatter.manufacturerDisplayName(ship.manufacturer))
            add(ship.role)
            add(
                FleetPresentationFormatter.roleSummary(
                    role: ship.role,
                    categories: ship.roleCategories
                )
            )
            for roleCategory in ship.roleCategories {
                add(roleCategory)
            }
            add(ship.sourcePackageName)
        }

        for buybackPledge in snapshot.buyback {
            add(buybackPledge.title)
            add(buybackPledge.displayedNotes)
            add(buybackPledge.sourceRawInfo?.titleText)
        }

        for logEntry in snapshot.hangarLogs {
            add(logEntry.itemName)
            add(logEntry.reason)
            add(logEntry.upgradeContext?.sourceShipName)
            add(logEntry.upgradeContext?.targetShipName)
            add(logEntry.upgradeContext?.upgradeName)
        }

        return sources
    }

    private func schedulePostRefreshImageInvalidation(
        for scope: RefreshScope,
        previousSnapshot: HangarSnapshot?,
        refreshedSnapshot: HangarSnapshot
    ) {
        guard currentAccountOperationIsValid, let session,
              let owner = try? accountOperations.begin(session: session, mutation: false) else { return }
        postRefreshImageTask?.cancel()
        let jobID = UUID()
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.accountOperations.finish(owner, session: session, succeeded: true)
                self.accountOperations.finishedJob(jobID)
            }
            await AccountOperationContext.$owner.withValue(owner) {
            try? await Task.sleep(nanoseconds: Self.postRefreshImageInvalidationDelayNanoseconds)
            guard self.currentAccountOperationIsValid else { return }
            await self.invalidateImageCache(
                for: scope,
                previousSnapshot: previousSnapshot,
                refreshedSnapshot: refreshedSnapshot
            )
            }
        }
        postRefreshImageTask = task
        accountOperations.track(owner, id: jobID) { task.cancel() }
    }

    func dismissRefreshError() {
        lastRefreshErrorMessage = nil
        lastRefreshErrorScope = nil
    }

    func dismissReauthenticationPrompt() {
        reauthenticationPrompt = nil
    }

    func handleAppDidBecomeActive() async {
        // Consume the background transition before suspending. The initial activation
        // and temporary interruptions must not start a second session restore.
        let shouldResume = needsResume && hasBootstrapped && startupActivity?.isComplete != false
        needsResume = false
        scheduleSilentItemTranslationDictionaryRefreshIfNeeded()
        await subscriptionStore.refreshPurchasedProducts()

        guard hasBootstrapped else {
            await bootstrap()
            return
        }

        guard shouldResume, startupActivity?.isComplete != false else { return }
        let activity = StartupActivity(kind: .resume)
        startupActivity = activity
        defer { finishStartup(activity) }
        await reconcileLaunchState()
    }

    func handleAppDidLeaveActiveState(enteredBackground: Bool) {
        if enteredBackground { needsResume = true }
        lastSilentItemTranslationDictionaryRefreshStartedAt = nil
        silentItemTranslationDictionaryRefreshTask?.cancel()
        silentItemTranslationDictionaryRefreshTask = nil
        silentItemTranslationDictionaryRefreshGeneration &+= 1
    }

    func handleProtectedDataDidBecomeAvailable() async {
        let generation = accountOperations.generation
        let accountID = session?.id
        let priorMessage = snapshotStorageErrorMessage
        let results = await snapshotPersistence.retryProtectedWrites()
        guard generation == accountOperations.generation, session?.id == accountID,
              let key = session?.accountKey, let result = results[key] else { return }
        switch result {
        case .success:
            if snapshotStorageErrorMessage == priorMessage { snapshotStorageErrorMessage = nil }
        case .failure(let error): snapshotStorageErrorMessage = AppLocalizer.errorDescription(error)
        }
    }

    func beginReauthentication() async {
        guard let session else {
            reauthenticationPrompt = nil
            return
        }

        let notice = reauthenticationPrompt?.message ?? AppLocalizer.string("Your saved RSI session is no longer valid. Sign in again to continue refreshing live data.")
        await transitionToAuthentication(using: session, notice: notice)
    }

    func consumePendingAuthenticationDraft() -> AuthenticationDraft? {
        defer { pendingAuthenticationDraft = nil }
        return pendingAuthenticationDraft
    }

    func clearLocalCache() async {
        guard beginAccountTransition() else { return }
        defer { accountTransitionInProgress = false }
        let suspendedTranslationLanguage = HangarItemLanguage.resolved(
            forAppLanguageRawValue: userDefaults.string(forKey: AppLanguage.storageKey)
                ?? AppLanguage.system.rawValue
        )
        let shouldSuspendTranslationPreload = suspendedTranslationLanguage.translationLocaleIdentifier != nil
        if shouldSuspendTranslationPreload {
            suspendedItemTranslationAutoPreloadLanguages.insert(suspendedTranslationLanguage)
        }
        defer {
            if shouldSuspendTranslationPreload {
                suspendedItemTranslationAutoPreloadLanguages.remove(suspendedTranslationLanguage)
            }
        }

        await clearSnapshotStorage()
        await ProfileBackgroundOptionsCache.shared.clear()
        responseCache.removeAllCachedResponses()
        await imageCache.clear()
        await shipCatalogStore.clear()
        await shipDetailCatalogStore.clear()
        hangarFleetImageReloadToken = UUID()
        buybackImageReloadToken = UUID()
        accountImageReloadToken = UUID()
        lastRefreshErrorMessage = nil
        lastRefreshErrorScope = nil

        guard session != nil else {
            loadState = .idle
            refreshProgress = nil
            concurrentRefreshEntries = []
            activeRefreshScope = nil
            lastRefreshAt = nil
            return
        }

        accountTransitionInProgress = false
        await refresh(scope: .full)
    }

    func clearTranslationCache() async {
        let rebuildPromptLanguage = HangarItemLanguage.resolved(
            forAppLanguageRawValue: userDefaults.string(forKey: AppLanguage.storageKey)
                ?? AppLanguage.system.rawValue
        )

        await HostedHangarItemTranslationStore.shared.clear()
        itemTranslationPreloadTask?.cancel()
        itemTranslationPreloadTask = nil
        itemTranslationPreloadGeneration &+= 1
        itemTranslationPreloadStallTask?.cancel()
        itemTranslationPreloadStallTask = nil
        itemTranslationPreloadProgressDismissalTask?.cancel()
        itemTranslationPreloadProgressDismissalTask = nil
        itemTranslationPreloadProgress = nil
        resetItemTranslationPreloadLogs()
        dismissedItemTranslationPreprocessLanguages.removeAll()
        itemTranslationPreprocessPrompt = nil
        clearPendingItemTranslationPreload()
        await OnDeviceHangarItemTranslationService.shared.clear()

        if rebuildPromptLanguage.translationLocaleIdentifier != nil,
           currentHangarItemTranslationMissMode == .onDevice,
           snapshot != nil {
            itemTranslationPreprocessPrompt = ItemTranslationPreprocessPrompt(
                language: rebuildPromptLanguage,
                reason: .cacheCleared
            )
        }
    }

    private func performMelt(packageGroup: GroupedHangarPackage, quantity: Int) async throws {
        guard !isRefreshing else {
            throw HangarAccountActionError.actionInProgress
        }

        guard quantity > 0, quantity <= packageGroup.quantity else {
            throw HangarAccountActionError.invalidMeltQuantity(maximum: packageGroup.quantity)
        }

        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        guard !session.isReadOnly else {
            throw HangarAccountActionError.readOnlySession
        }

        let preMeltSnapshot = snapshot

        guard let credentials = session.credentials,
              !credentials.password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HangarAccountActionError.missingStoredPassword
        }

        try await sensitiveActionAuthorizer.authorize(
            reason: meltAuthorizationReason(for: packageGroup, quantity: quantity)
        )

        let pledgeIDs = Array(packageGroup.packages.prefix(quantity).map(\.id))
        let timeoutSeconds = Self.meltRequestTimeoutSeconds
        let result = try await withTimeout(seconds: timeoutSeconds) { [self] in
            try await self.hangarRepository.meltPackages(
                for: session,
                pledgeIDs: pledgeIDs,
                password: credentials.password
            )
        } onTimeout: {
            HangarAccountActionError.meltTimedOut(timeoutSeconds: timeoutSeconds)
        }

        if !result.updatedCookies.isEmpty {
            let updatedSession = session.updatingCookies(result.updatedCookies)
            await persistSession(updatedSession)
            try requireCurrentAccountOperation()
        }

        if result.wasSuccessful {
            let affectedPledgeIDs = result.completedPledgeIDs.isEmpty
                ? result.requestedPledgeIDs
                : result.completedPledgeIDs
            applyOptimisticRemovalUpdate(
                affectedPledgeIDs: affectedPledgeIDs,
                session: self.session ?? session
            )
            let reconciliationSession = self.session ?? session
            scheduleSilentHangarActionReconciliation(
                using: reconciliationSession,
                previousSnapshotForHangarRefresh: preMeltSnapshot,
                affectedPledgeIDs: affectedPledgeIDs,
                refreshFailurePrefix: AppLocalizer.string("The melt completed, but the background hangar refresh could not finish.")
            )
            showCompletedActionBanner(
                title: AppLocalizer.string("Melt Complete"),
                message: quantity == 1
                    ? AppLocalizer.string("The selected pledge was successfully reclaimed.")
                    : AppLocalizer.format("%lld pledges were successfully reclaimed.", quantity)
            )
            return
        }

        await refresh(scope: .hangar)

        guard result.wasSuccessful else {
            throw HangarAccountActionError.partialMelt(
                completedCount: result.completedCount,
                requestedCount: result.requestedPledgeIDs.count,
                message: result.failureMessage ?? AppLocalizer.string("RSI stopped the melt request before all selected copies were reclaimed.")
            )
        }
    }

    private func performBulkMelt(packageGroups: [GroupedHangarPackage]) async throws {
        guard !isRefreshing else {
            throw HangarAccountActionError.actionInProgress
        }

        let packages = packageGroups.flatMap(\.packages)
        guard !packages.isEmpty else {
            throw HangarAccountActionError.emptyPledgeSelection
        }

        guard packages.allSatisfy(\.canReclaim) else {
            throw HangarAccountActionError.ineligibleMeltSelection
        }

        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        guard !session.isReadOnly else {
            throw HangarAccountActionError.readOnlySession
        }

        let preMeltSnapshot = snapshot

        guard let credentials = session.credentials,
              !credentials.password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HangarAccountActionError.missingStoredPassword
        }

        try await sensitiveActionAuthorizer.authorize(
            reason: bulkMeltAuthorizationReason(for: packages)
        )

        let pledgeIDs = packages.map(\.id)
        let timeoutSeconds = Self.meltRequestTimeoutSeconds
        let result = try await withTimeout(seconds: timeoutSeconds) { [self] in
            try await self.hangarRepository.meltPackages(
                for: session,
                pledgeIDs: pledgeIDs,
                password: credentials.password
            )
        } onTimeout: {
            HangarAccountActionError.meltTimedOut(timeoutSeconds: timeoutSeconds)
        }

        if !result.updatedCookies.isEmpty {
            let updatedSession = session.updatingCookies(result.updatedCookies)
            await persistSession(updatedSession)
            try requireCurrentAccountOperation()
        }

        if result.wasSuccessful {
            let affectedPledgeIDs = result.completedPledgeIDs.isEmpty
                ? result.requestedPledgeIDs
                : result.completedPledgeIDs
            applyOptimisticRemovalUpdate(
                affectedPledgeIDs: affectedPledgeIDs,
                session: self.session ?? session
            )
            let reconciliationSession = self.session ?? session
            scheduleSilentHangarActionReconciliation(
                using: reconciliationSession,
                previousSnapshotForHangarRefresh: preMeltSnapshot,
                affectedPledgeIDs: affectedPledgeIDs,
                refreshFailurePrefix: AppLocalizer.string("The bulk melt completed, but the background hangar refresh could not finish.")
            )
            showCompletedActionBanner(
                title: AppLocalizer.string("Melt Complete"),
                message: AppLocalizer.format("%lld pledges were successfully reclaimed.", packages.count)
            )
            return
        }

        await refresh(scope: .hangar)

        guard result.wasSuccessful else {
            throw HangarAccountActionError.partialMelt(
                completedCount: result.completedCount,
                requestedCount: result.requestedPledgeIDs.count,
                message: result.failureMessage ?? AppLocalizer.string("RSI stopped the bulk melt request before all selected pledges were reclaimed.")
            )
        }
    }

    private func performGift(
        packageGroup: GroupedHangarPackage,
        quantity: Int,
        recipientName: String,
        recipientEmail: String
    ) async throws {
        guard !isRefreshing else {
            throw HangarAccountActionError.actionInProgress
        }

        guard quantity > 0, quantity <= packageGroup.quantity else {
            throw HangarAccountActionError.invalidGiftQuantity(maximum: packageGroup.quantity)
        }

        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        guard !session.isReadOnly else {
            throw HangarAccountActionError.readOnlySession
        }

        let trimmedRecipientEmail = recipientEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRecipientEmail.isEmpty else {
            throw HangarAccountActionError.missingGiftRecipientEmail
        }

        guard Self.isValidGiftRecipientEmail(trimmedRecipientEmail) else {
            throw HangarAccountActionError.invalidGiftRecipientEmail
        }

        let resolvedRecipientName = resolvedGiftRecipientName(from: recipientName, session: session)
        let preGiftSnapshot = snapshot

        guard let credentials = session.credentials,
              !credentials.password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HangarAccountActionError.missingStoredPassword
        }

        try await sensitiveActionAuthorizer.authorize(
            reason: giftAuthorizationReason(
                for: packageGroup,
                quantity: quantity,
                recipientEmail: trimmedRecipientEmail
            )
        )

        let pledgeIDs = Array(packageGroup.packages.prefix(quantity).map(\.id))
        let timeoutSeconds = Self.giftRequestTimeoutSeconds
        let result = try await withTimeout(seconds: timeoutSeconds) { [self] in
            try await self.hangarRepository.giftPackages(
                for: session,
                pledgeIDs: pledgeIDs,
                password: credentials.password,
                recipientEmail: trimmedRecipientEmail,
                recipientName: resolvedRecipientName
            )
        } onTimeout: {
            HangarAccountActionError.giftTimedOut(timeoutSeconds: timeoutSeconds)
        }

        if !result.updatedCookies.isEmpty {
            let updatedSession = session.updatingCookies(result.updatedCookies)
            await persistSession(updatedSession)
            try requireCurrentAccountOperation()
        }

        if result.wasSuccessful {
            let affectedPledgeIDs = result.completedPledgeIDs.isEmpty
                ? result.requestedPledgeIDs
                : result.completedPledgeIDs
            applyOptimisticRemovalUpdate(
                affectedPledgeIDs: affectedPledgeIDs,
                session: self.session ?? session
            )
            let reconciliationSession = self.session ?? session
            scheduleSilentHangarActionReconciliation(
                using: reconciliationSession,
                previousSnapshotForHangarRefresh: preGiftSnapshot,
                affectedPledgeIDs: affectedPledgeIDs,
                refreshFailurePrefix: AppLocalizer.string("The gift completed, but the background hangar refresh could not finish.")
            )
            showCompletedActionBanner(
                title: AppLocalizer.string("Gift Complete"),
                message: quantity == 1
                    ? AppLocalizer.string("The selected pledge was successfully gifted.")
                    : AppLocalizer.format("%lld pledges were successfully gifted.", quantity)
            )
            return
        }

        await refresh(scope: .hangar)

        guard result.wasSuccessful else {
            throw HangarAccountActionError.partialGift(
                completedCount: result.completedCount,
                requestedCount: result.requestedPledgeIDs.count,
                message: result.failureMessage ?? AppLocalizer.string("RSI stopped the gift request before all selected copies were sent.")
            )
        }
    }

    private func performBulkGift(
        packageGroups: [GroupedHangarPackage],
        recipientName: String,
        recipientEmail: String
    ) async throws {
        guard !isRefreshing else {
            throw HangarAccountActionError.actionInProgress
        }

        let packages = packageGroups.flatMap(\.packages)
        guard !packages.isEmpty else {
            throw HangarAccountActionError.emptyPledgeSelection
        }

        guard packages.allSatisfy(\.canGift) else {
            throw HangarAccountActionError.ineligibleGiftSelection
        }

        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        guard !session.isReadOnly else {
            throw HangarAccountActionError.readOnlySession
        }

        let trimmedRecipientEmail = recipientEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRecipientEmail.isEmpty else {
            throw HangarAccountActionError.missingGiftRecipientEmail
        }

        guard Self.isValidGiftRecipientEmail(trimmedRecipientEmail) else {
            throw HangarAccountActionError.invalidGiftRecipientEmail
        }

        let resolvedRecipientName = resolvedGiftRecipientName(from: recipientName, session: session)
        let preGiftSnapshot = snapshot

        guard let credentials = session.credentials,
              !credentials.password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HangarAccountActionError.missingStoredPassword
        }

        try await sensitiveActionAuthorizer.authorize(
            reason: bulkGiftAuthorizationReason(
                for: packages,
                recipientEmail: trimmedRecipientEmail
            )
        )

        let pledgeIDs = packages.map(\.id)
        let timeoutSeconds = Self.giftRequestTimeoutSeconds
        let result = try await withTimeout(seconds: timeoutSeconds) { [self] in
            try await self.hangarRepository.giftPackages(
                for: session,
                pledgeIDs: pledgeIDs,
                password: credentials.password,
                recipientEmail: trimmedRecipientEmail,
                recipientName: resolvedRecipientName
            )
        } onTimeout: {
            HangarAccountActionError.giftTimedOut(timeoutSeconds: timeoutSeconds)
        }

        if !result.updatedCookies.isEmpty {
            let updatedSession = session.updatingCookies(result.updatedCookies)
            await persistSession(updatedSession)
            try requireCurrentAccountOperation()
        }

        if result.wasSuccessful {
            let affectedPledgeIDs = result.completedPledgeIDs.isEmpty
                ? result.requestedPledgeIDs
                : result.completedPledgeIDs
            applyOptimisticRemovalUpdate(
                affectedPledgeIDs: affectedPledgeIDs,
                session: self.session ?? session
            )
            let reconciliationSession = self.session ?? session
            scheduleSilentHangarActionReconciliation(
                using: reconciliationSession,
                previousSnapshotForHangarRefresh: preGiftSnapshot,
                affectedPledgeIDs: affectedPledgeIDs,
                refreshFailurePrefix: AppLocalizer.string("The bulk gift completed, but the background hangar refresh could not finish.")
            )
            showCompletedActionBanner(
                title: AppLocalizer.string("Gift Complete"),
                message: AppLocalizer.format("%lld pledges were successfully gifted.", packages.count)
            )
            return
        }

        await refresh(scope: .hangar)

        guard result.wasSuccessful else {
            throw HangarAccountActionError.partialGift(
                completedCount: result.completedCount,
                requestedCount: result.requestedPledgeIDs.count,
                message: result.failureMessage ?? AppLocalizer.string("RSI stopped the bulk gift request before all selected pledges were sent.")
            )
        }
    }

    private func performUpgradeTargets(for packageGroup: GroupedHangarPackage) async throws -> [UpgradeTargetCandidate] {
        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        guard !session.isReadOnly else {
            throw HangarAccountActionError.readOnlySession
        }

        let upgradeItemPledgeID = try selectedUpgradeItemPledgeID(for: packageGroup)
        let timeoutSeconds = Self.upgradeTargetLookupTimeoutSeconds

        do {
            let targets = try await withTimeout(seconds: timeoutSeconds, submission: false) { [self] in
                try await self.hangarRepository.fetchUpgradeTargets(
                    for: session,
                    upgradeItemPledgeID: upgradeItemPledgeID
                )
            } onTimeout: {
                HangarAccountActionError.upgradeTargetLookupFailed(
                    message: AppLocalizer.format(
                        "RSI did not return the eligible upgrade targets within %lld seconds.",
                        timeoutSeconds
                    )
                )
            }

            let enrichedTargets = enrichUpgradeTargets(targets, from: snapshot)
            guard !enrichedTargets.isEmpty else {
                throw HangarAccountActionError.noEligibleUpgradeTargets
            }

            return enrichedTargets
        } catch let error as HangarAccountActionError {
            throw error
        } catch {
            throw HangarAccountActionError.upgradeTargetLookupFailed(message: AppLocalizer.errorDescription(error))
        }
    }

    private func performApplyUpgrade(
        packageGroup: GroupedHangarPackage,
        target: UpgradeTargetCandidate
    ) async throws {
        guard !isRefreshing else {
            throw HangarAccountActionError.actionInProgress
        }

        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        guard !session.isReadOnly else {
            throw HangarAccountActionError.readOnlySession
        }

        let upgradeItemPledgeID = try selectedUpgradeItemPledgeID(for: packageGroup)
        guard target.pledgeID > 0 else {
            throw HangarAccountActionError.invalidUpgradeTarget
        }

        let preUpgradeSnapshot = snapshot

        guard let credentials = session.credentials,
              !credentials.password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HangarAccountActionError.missingStoredPassword
        }

        try await sensitiveActionAuthorizer.authorize(
            reason: upgradeAuthorizationReason(for: packageGroup, target: target)
        )

        let timeoutSeconds = Self.upgradeRequestTimeoutSeconds
        let result = try await withTimeout(seconds: timeoutSeconds) { [self] in
            try await self.hangarRepository.applyUpgrade(
                for: session,
                upgradeItemPledgeID: upgradeItemPledgeID,
                targetPledgeID: target.pledgeID,
                password: credentials.password
            )
        } onTimeout: {
            HangarAccountActionError.upgradeTimedOut(timeoutSeconds: timeoutSeconds)
        }

        if !result.updatedCookies.isEmpty {
            let updatedSession = session.updatingCookies(result.updatedCookies)
            await persistSession(updatedSession)
            try requireCurrentAccountOperation()
        }

        guard result.wasSuccessful else {
            throw HangarAccountActionError.upgradeRejected(
                message: result.failureMessage ?? AppLocalizer.string("RSI stopped the upgrade request before Hangar Express could confirm it.")
            )
        }

        let consumedUpgradePledgeID = result.upgradeItemPledgeID > 0
            ? result.upgradeItemPledgeID
            : upgradeItemPledgeID
        let upgradedTargetPledgeID = result.targetPledgeID > 0
            ? result.targetPledgeID
            : target.pledgeID
        applyOptimisticRemovalUpdate(
            affectedPledgeIDs: [consumedUpgradePledgeID],
            session: self.session ?? session
        )

        let reconciliationSession = self.session ?? session
        scheduleSilentHangarActionReconciliation(
            using: reconciliationSession,
            previousSnapshotForHangarRefresh: preUpgradeSnapshot,
            affectedPledgeIDs: [consumedUpgradePledgeID, upgradedTargetPledgeID],
            refreshFailurePrefix: AppLocalizer.string("The upgrade completed, but the background hangar refresh could not finish.")
        )

        showCompletedActionBanner(
            title: AppLocalizer.string("Upgrade Complete"),
            message: AppLocalizer.string("The selected upgrade was successfully applied.")
        )
    }

    private func performCharacterRepair(reason: String, issueCouncilURL: String?) async throws {
        guard !isRefreshing else {
            throw HangarAccountActionError.actionInProgress
        }

        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        guard !session.isReadOnly else {
            throw HangarAccountActionError.readOnlySession
        }

        let localCooldownRemaining = characterRepairCooldownRemainingSeconds()
        guard localCooldownRemaining == 0 else {
            throw HangarAccountActionError.characterRepairCooldownActive(
                remainingSeconds: localCooldownRemaining
            )
        }

        let trimmedReason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedReason = trimmedReason.isEmpty
            ? Self.defaultCharacterRepairReason
            : trimmedReason

        guard normalizedReason.count <= Self.characterRepairReasonMaximumLength else {
            throw HangarAccountActionError.characterRepairReasonTooLong(
                maximum: Self.characterRepairReasonMaximumLength
            )
        }

        let trimmedIssueCouncilURL = issueCouncilURL?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let normalizedIssueCouncilURL = trimmedIssueCouncilURL.isEmpty ? nil : trimmedIssueCouncilURL

        try await sensitiveActionAuthorizer.authorize(
            reason: characterRepairAuthorizationReason()
        )

        let timeoutSeconds = Self.characterRepairRequestTimeoutSeconds
        do {
            let result = try await withTimeout(seconds: timeoutSeconds) { [self] in
                try await self.hangarRepository.requestCharacterRepair(
                    for: session,
                    reason: normalizedReason,
                    issueCouncilURL: normalizedIssueCouncilURL
                )
            } onTimeout: {
                HangarAccountActionError.characterRepairTimedOut(timeoutSeconds: timeoutSeconds)
            }

            if !result.updatedCookies.isEmpty {
                await persistUpdatedSessionCookies(result.updatedCookies, baseSession: session)
                try requireCurrentAccountOperation()
            }

            if let remainingSeconds = result.cooldownRemainingSeconds,
               remainingSeconds > 0 {
                recordCharacterRepairCooldown(
                    for: session,
                    duration: TimeInterval(remainingSeconds)
                )
                throw HangarAccountActionError.characterRepairCooldownActive(
                    remainingSeconds: remainingSeconds
                )
            }

            guard result.wasSuccessful else {
                throw HangarAccountActionError.characterRepairRejected(
                    message: result.failureMessage ?? AppLocalizer.string("RSI stopped the character repair request before Hangar Express could confirm it.")
                )
            }

            recordCharacterRepairCooldown(
                for: session,
                duration: Self.characterRepairCooldownDuration
            )

            showCompletedActionBanner(
                title: AppLocalizer.string("Success"),
                message: AppLocalizer.string("Your character repair request was submitted")
            )
        } catch let error as HangarAccountActionError {
            throw error
        } catch {
            try requireCurrentAccountOperation()
            if await handleReauthenticationIfNeeded(
                for: error,
                session: session,
                existingSnapshot: snapshot
            ) {
                throw HangarAccountActionError.characterRepairRejected(
                    message: AppLocalizer.string("Your saved RSI session expired. Sign in again before requesting a character repair.")
                )
            }

            throw HangarAccountActionError.characterRepairRejected(message: AppLocalizer.errorDescription(error))
        }
    }

    func characterRepairCooldownRemainingSeconds(at date: Date = .now) -> Int {
        guard let session else {
            return 0
        }

        let key = characterRepairCooldownDefaultsKey(for: session)
        let cooldownEndsAt = userDefaults.double(forKey: key)
        guard cooldownEndsAt > 0 else {
            return 0
        }

        let remaining = cooldownEndsAt - date.timeIntervalSince1970
        guard remaining > 0 else {
            userDefaults.removeObject(forKey: key)
            return 0
        }

        return Int(ceil(remaining))
    }

    private func recordCharacterRepairCooldown(for session: UserSession, duration: TimeInterval) {
        userDefaults.set(
            Date.now.addingTimeInterval(duration).timeIntervalSince1970,
            forKey: characterRepairCooldownDefaultsKey(for: session)
        )
    }

    private func characterRepairCooldownDefaultsKey(for session: UserSession) -> String {
        "\(Self.characterRepairCooldownDefaultsKeyPrefix).\(session.id.uuidString.lowercased())"
    }

    private func performBuybackCheckout(for pledge: BuybackPledge) async throws -> BuybackCheckoutPreparation {
        guard !isRefreshing else {
            throw HangarAccountActionError.actionInProgress
        }

        guard pledge.id > 0 else {
            throw HangarAccountActionError.invalidBuybackItem
        }

        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        let timeoutSeconds = Self.buybackCheckoutPreparationTimeoutSeconds
        do {
            let result = try await withTimeout(seconds: timeoutSeconds) { [self] in
                try await self.hangarRepository.prepareBuybackCheckout(
                    for: session,
                    pledge: pledge
                )
            } onTimeout: {
                HangarAccountActionError.buybackCheckoutRejected(
                    message: AppLocalizer.format(
                        "RSI did not prepare the buy-back cart within %lld seconds.",
                        timeoutSeconds
                    )
                )
            }

            if !result.updatedCookies.isEmpty {
                await persistUpdatedSessionCookies(result.updatedCookies, baseSession: session)
                try requireCurrentAccountOperation()
            }

            return result
        } catch let error as HangarAccountActionError {
            throw error
        } catch {
            throw HangarAccountActionError.buybackCheckoutRejected(message: AppLocalizer.errorDescription(error))
        }
    }

    private func performWBCCUCheckout(items: [WBCCUCheckoutItem]) async throws -> WBCCUCheckoutPreparation {
        guard !isRefreshing else {
            throw HangarAccountActionError.actionInProgress
        }

        guard !items.isEmpty, items.allSatisfy(\.isValid) else {
            throw HangarAccountActionError.invalidWBCCUCart
        }

        guard Set(items.map(\.offerID)).count == items.count else {
            throw HangarAccountActionError.invalidWBCCUCart
        }

        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        let timeoutSeconds = Self.wbccuCheckoutPreparationBaseTimeoutSeconds + max(items.count - 1, 0) * 15
        do {
            let result = try await withTimeout(seconds: timeoutSeconds) { [self] in
                try await self.hangarRepository.prepareWBCCUCheckout(
                    for: session,
                    items: items
                )
            } onTimeout: {
                HangarAccountActionError.wbccuCheckoutTimedOut(timeoutSeconds: timeoutSeconds)
            }

            if !result.updatedCookies.isEmpty {
                await persistUpdatedSessionCookies(result.updatedCookies, baseSession: session)
                try requireCurrentAccountOperation()
            }

            return result
        } catch let error as HangarAccountActionError {
            throw error
        } catch {
            throw HangarAccountActionError.wbccuCheckoutRejected(message: AppLocalizer.errorDescription(error))
        }
    }

    func fetchLimitedShipSales() async throws -> [LimitedShipSale] {
        try await hangarRepository.fetchLimitedShipSales()
    }

    private func performLimitedShipCart(
        _ ship: LimitedShipSale,
        log: @escaping LimitedShipCartLogHandler = { _ in }
    ) async throws -> LimitedShipCartInsertionResult {
        guard !isRefreshing else {
            throw HangarAccountActionError.actionInProgress
        }

        guard !ship.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HangarAccountActionError.invalidLimitedShip
        }

        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        let owner = AccountOperationContext.owner
        let guardedLog: LimitedShipCartLogHandler = { [weak self] line in
            guard let self, self.currentAccountOperationIsValid(owner) else { return }
            log(line)
        }
        let timeoutSeconds = Self.limitedShipCartInsertionTimeoutSeconds
        do {
            let result = try await withTimeout(seconds: timeoutSeconds) { [self] in
                try await self.hangarRepository.addLimitedShipToCart(
                    for: session,
                    ship: ship,
                    log: guardedLog
                )
            } onTimeout: {
                HangarAccountActionError.limitedShipCartInsertionTimedOut(timeoutSeconds: timeoutSeconds)
            }

            if !result.updatedCookies.isEmpty {
                await persistUpdatedSessionCookies(result.updatedCookies, baseSession: session)
                try requireCurrentAccountOperation()
            }

            return result
        } catch let error as HangarAccountActionError {
            throw error
        } catch {
            throw HangarAccountActionError.limitedShipCartInsertionRejected(message: AppLocalizer.errorDescription(error))
        }
    }

    private func performDevicesCodeRequest() async throws {
        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        guard !session.isReadOnly else {
            throw HangarAccountActionError.readOnlySession
        }

        let timeoutSeconds = Self.authorizedDevicesRequestTimeoutSeconds
        do {
            let updatedCookies = try await withTimeout(seconds: timeoutSeconds) { [self] in
                try await self.hangarRepository.requestAuthorizedDevicesVerificationCode(for: session)
            } onTimeout: {
                HangarAccountActionError.authorizedDevicesUnavailable(
                    message: AppLocalizer.format(
                        "RSI did not send the verification code within %lld seconds.",
                        timeoutSeconds
                    )
                )
            }
            await persistUpdatedSessionCookies(updatedCookies, baseSession: session)
            try requireCurrentAccountOperation()
        } catch let error as HangarAccountActionError {
            throw error
        } catch {
            try requireCurrentAccountOperation()
            if await handleReauthenticationIfNeeded(
                for: error,
                session: session,
                existingSnapshot: snapshot
            ) {
                throw HangarAccountActionError.authorizedDevicesUnavailable(
                    message: AppLocalizer.string("Your saved RSI session expired. Sign in again before managing logged-in devices.")
                )
            }

            throw HangarAccountActionError.authorizedDevicesUnavailable(message: AppLocalizer.errorDescription(error))
        }
    }

    private func performDevicesVerification(code: String) async throws -> [AuthorizedDevice] {
        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        guard !session.isReadOnly else {
            throw HangarAccountActionError.readOnlySession
        }

        let normalizedCode = AuthorizedDevicesVerification.normalizedCode(code)
        guard normalizedCode.count == AuthorizedDevicesVerification.codeLength else {
            throw HangarAccountActionError.authorizedDevicesUnavailable(
                message: AppLocalizer.string("Enter the six-digit verification code from RSI.")
            )
        }

        let timeoutSeconds = Self.authorizedDevicesRequestTimeoutSeconds
        do {
            let updatedCookies = try await withTimeout(seconds: timeoutSeconds) { [self] in
                try await self.hangarRepository.verifyAuthorizedDevices(
                    for: session,
                    code: normalizedCode
                )
            } onTimeout: {
                HangarAccountActionError.authorizedDevicesUnavailable(
                    message: AppLocalizer.format(
                        "RSI did not verify the code within %lld seconds.",
                        timeoutSeconds
                    )
                )
            }
            await persistUpdatedSessionCookies(updatedCookies, baseSession: session)
            try requireCurrentAccountOperation()

            let verifiedSession = self.session ?? session.updatingCookies(updatedCookies)
            let password = verifiedSession.credentials?.password
            return try await withTimeout(seconds: timeoutSeconds, submission: false) { [self] in
                try await self.hangarRepository.fetchAuthorizedDevices(
                    for: verifiedSession,
                    password: password
                )
            } onTimeout: {
                HangarAccountActionError.authorizedDevicesUnavailable(
                    message: AppLocalizer.format(
                        "RSI did not return the logged-in device list within %lld seconds.",
                        timeoutSeconds
                    )
                )
            }
        } catch let error as HangarAccountActionError {
            throw error
        } catch {
            try requireCurrentAccountOperation()
            if await handleReauthenticationIfNeeded(
                for: error,
                session: session,
                existingSnapshot: snapshot
            ) {
                throw HangarAccountActionError.authorizedDevicesUnavailable(
                    message: AppLocalizer.string("Your saved RSI session expired. Sign in again before managing logged-in devices.")
                )
            }

            throw HangarAccountActionError.authorizedDevicesUnavailable(message: AppLocalizer.errorDescription(error))
        }
    }

    private func performFetchDevices() async throws -> [AuthorizedDevice] {
        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        guard !session.isReadOnly else {
            throw HangarAccountActionError.readOnlySession
        }

        let timeoutSeconds = Self.authorizedDevicesRequestTimeoutSeconds
        let password = session.credentials?.password
        do {
            return try await withTimeout(seconds: timeoutSeconds, submission: false) { [self] in
                try await self.hangarRepository.fetchAuthorizedDevices(for: session, password: password)
            } onTimeout: {
                HangarAccountActionError.authorizedDevicesUnavailable(
                    message: AppLocalizer.format(
                        "RSI did not return the authorized-device list within %lld seconds.",
                        timeoutSeconds
                    )
                )
            }
        } catch let error as HangarAccountActionError {
            throw error
        } catch {
            try requireCurrentAccountOperation()
            if await handleReauthenticationIfNeeded(
                for: error,
                session: session,
                existingSnapshot: snapshot
            ) {
                throw HangarAccountActionError.authorizedDevicesUnavailable(
                    message: AppLocalizer.string("Your saved RSI session expired. Sign in again before managing authorized devices.")
                )
            }

            throw HangarAccountActionError.authorizedDevicesUnavailable(message: AppLocalizer.errorDescription(error))
        }
    }

    private func performDeviceRemoval(_ device: AuthorizedDevice) async throws {
        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        guard !session.isReadOnly else {
            throw HangarAccountActionError.readOnlySession
        }

        guard !device.shouldProtectFromBulkRemoval else {
            throw HangarAccountActionError.authorizedDeviceRemovalRejected(
                message: AppLocalizer.string("Hangar Express will not remove the authorized device currently used by this app.")
            )
        }

        try await sensitiveActionAuthorizer.authorize(
            reason: AppLocalizer.format("Confirm removing %@ from your authorized RSI devices.", device.displayName)
        )

        let timeoutSeconds = Self.authorizedDevicesRequestTimeoutSeconds
        let password = session.credentials?.password
        do {
            try await withTimeout(seconds: timeoutSeconds) { [self] in
                try await self.hangarRepository.removeAuthorizedDevice(for: session, device: device, password: password)
            } onTimeout: {
                HangarAccountActionError.authorizedDeviceRemovalRejected(
                    message: AppLocalizer.format(
                        "RSI did not remove %@ within %lld seconds.",
                        device.displayName,
                        timeoutSeconds
                    )
                )
            }
        } catch let error as HangarAccountActionError {
            throw error
        } catch {
            try requireCurrentAccountOperation()
            if await handleReauthenticationIfNeeded(
                for: error,
                session: session,
                existingSnapshot: snapshot
            ) {
                throw HangarAccountActionError.authorizedDeviceRemovalRejected(
                    message: AppLocalizer.string("Your saved RSI session expired. Sign in again before managing authorized devices.")
                )
            }

            throw HangarAccountActionError.authorizedDeviceRemovalRejected(message: AppLocalizer.errorDescription(error))
        }
    }

    private func performBulkDeviceRemoval(_ devices: [AuthorizedDevice]) async throws {
        let hasCurrentDeviceMarker = devices.contains(where: \.isCurrent)
        let hasHangarExpressFallback = devices.contains(where: \.matchesHangarExpressDeviceName)
        guard hasCurrentDeviceMarker || hasHangarExpressFallback else {
            throw HangarAccountActionError.authorizedDeviceRemovalRejected(
                message: AppLocalizer.string("Hangar Express could not identify this app's current RSI device, so it did not remove all devices.")
            )
        }

        let removableDevices = devices.filter { device in
            if hasCurrentDeviceMarker {
                return !device.isCurrent
            }

            // The RSI current-device marker should normally be present. If it is not,
            // keep Hangar Express-named sessions so the bulk action cannot sign out this app.
            return !device.matchesHangarExpressDeviceName
        }
        guard !removableDevices.isEmpty else {
            return
        }

        try await sensitiveActionAuthorizer.authorize(
            reason: AppLocalizer.format(
                "Confirm removing %lld authorized RSI devices except this app.",
                removableDevices.count
            )
        )

        guard let session else {
            throw HangarAccountActionError.missingSession
        }

        guard !session.isReadOnly else {
            throw HangarAccountActionError.readOnlySession
        }

        let timeoutSeconds = max(Self.authorizedDevicesRequestTimeoutSeconds, removableDevices.count * 8)
        let password = session.credentials?.password
        do {
            try await withTimeout(seconds: timeoutSeconds) { [self] in
                try await self.hangarRepository.removeAuthorizedDevices(for: session, devices: removableDevices, password: password)
            } onTimeout: {
                HangarAccountActionError.authorizedDeviceRemovalRejected(
                    message: AppLocalizer.format(
                        "RSI did not remove %lld logged-in devices within %lld seconds.",
                        removableDevices.count,
                        timeoutSeconds
                    )
                )
            }
        } catch let error as HangarAccountActionError {
            throw error
        } catch {
            try requireCurrentAccountOperation()
            if await handleReauthenticationIfNeeded(
                for: error,
                session: session,
                existingSnapshot: snapshot
            ) {
                throw HangarAccountActionError.authorizedDeviceRemovalRejected(
                    message: AppLocalizer.string("Your saved RSI session expired. Sign in again before managing authorized devices.")
                )
            }

            throw HangarAccountActionError.authorizedDeviceRemovalRejected(message: AppLocalizer.errorDescription(error))
        }
    }

    func persistBrowserCookies(_ cookies: [SessionCookie], for accountID: UUID, generation: UInt64) async {
        guard !cookies.isEmpty, let session, session.id == accountID,
              accountOperations.generation == generation else { return }
        _ = try? await withOwnedAccountOperation(mutation: false) {
            await self.persistUpdatedSessionCookies(cookies, baseSession: session)
        }
    }

    private func cancelSilentHangarActionReconciliation() {
        if let owner = reconciliationOwner { accountOperations.finishReconciliation(owner) }
        reconciliationOwner = nil
        silentHangarActionReconciliationTask?.cancel()
        silentHangarActionReconciliationTask = nil
        silentHangarActionReconciliationGeneration += 1
    }

    private func persistUpdatedSessionCookies(_ cookies: [SessionCookie], baseSession: UserSession) async {
        guard !cookies.isEmpty else {
            return
        }

        let updatedSession = baseSession.updatingCookies(cookies)
        await persistSession(updatedSession)
    }

    private func scheduleSilentHangarActionReconciliation(
        using session: UserSession,
        previousSnapshotForHangarRefresh: HangarSnapshot?,
        affectedPledgeIDs: [Int],
        refreshFailurePrefix: String
    ) {
        cancelSilentHangarActionReconciliation()

        let generation = silentHangarActionReconciliationGeneration
        let owner = AccountOperationContext.owner
        if let owner { accountOperations.handOffReconciliation(owner) }
        reconciliationOwner = owner
        let jobID = UUID()
        let task = Task { @MainActor [weak self] in
            guard let self else {
                return
            }

            defer {
                if let owner { self.accountOperations.finishReconciliation(owner) }
                self.accountOperations.finishedJob(jobID)
            }
            await reconcileSuccessfulHangarAction(
                using: session,
                previousSnapshotForHangarRefresh: previousSnapshotForHangarRefresh,
                affectedPledgeIDs: affectedPledgeIDs,
                refreshFailurePrefix: refreshFailurePrefix,
                generation: generation
            )

            guard self.silentHangarActionReconciliationGeneration == generation else {
                return
            }

            self.silentHangarActionReconciliationTask = nil
            self.reconciliationOwner = nil
        }
        silentHangarActionReconciliationTask = task
        if let owner { accountOperations.track(owner, id: jobID) { task.cancel() } }
    }

    private func applyOptimisticRemovalUpdate(
        affectedPledgeIDs: [Int],
        session: UserSession
    ) {
        guard let snapshot, !affectedPledgeIDs.isEmpty else {
            return
        }

        let affectedPackageIDs = Set(affectedPledgeIDs)
        let optimisticSnapshot = snapshot.removingPackages(
            withIDs: affectedPackageIDs,
            lastSyncedAt: snapshot.lastSyncedAt
        )

        loadState = .loaded(optimisticSnapshot)
        lastRefreshErrorMessage = nil
        lastRefreshErrorScope = nil
        persistSnapshotInBackground(optimisticSnapshot, for: session)
    }

    private func reconcileSuccessfulHangarAction(
        using session: UserSession,
        previousSnapshotForHangarRefresh: HangarSnapshot?,
        affectedPledgeIDs: [Int],
        refreshFailurePrefix: String,
        generation: Int
    ) async {
        guard shouldContinueSilentHangarActionReconciliation(using: session, generation: generation) else {
            return
        }

        let displayedSnapshot = snapshot
        let repositorySnapshot = previousSnapshotForHangarRefresh ?? displayedSnapshot

        guard let repositorySnapshot else {
            refreshDiagnostics.record(
                stage: "refresh.hangar.background-skipped",
                summary: "Skipped a background post-action reconciliation because no baseline snapshot was available.",
                level: .warning
            )
            return
        }

        beginRefreshDiagnostics(
            for: .hangar,
            session: session,
            context: "Refreshing affected hangar pages after a completed action; Hangar Log is deferred until opened."
        )

        // Preserve the existing minimum settling time for RSI's inventory update.
        do { try await Task.sleep(for: .seconds(1)) } catch { return }
        guard shouldContinueSilentHangarActionReconciliation(using: session, generation: generation) else { return }

        let latestDisplayedSnapshot = snapshot

        do {
            let refreshedSnapshot = try await refreshedSnapshot(
                for: session,
                existingSnapshot: repositorySnapshot,
                scope: .hangar,
                affectedPledgeIDs: affectedPledgeIDs
            ) { _ in }

            guard shouldContinueSilentHangarActionReconciliation(using: session, generation: generation) else {
                return
            }
            lastRefreshAt = refreshedSnapshot.lastSyncedAt
            loadState = .loaded(refreshedSnapshot)
            lastRefreshErrorMessage = nil
            lastRefreshErrorScope = nil
            refreshDiagnostics.record(
                stage: "refresh.hangar.background-complete",
                summary: "The background post-action hangar refresh finished successfully."
            )
            let saved = await saveSnapshotOffMainActor(refreshedSnapshot, for: session)
            guard saved, shouldContinueSilentHangarActionReconciliation(using: session, generation: generation) else { return }
            if let owner = AccountOperationContext.owner { accountOperations.completeReconciliation(owner, session: session) }
            schedulePostRefreshImageInvalidation(
                for: .hangar,
                previousSnapshot: displayedSnapshot,
                refreshedSnapshot: refreshedSnapshot
            )
        } catch {
            guard currentAccountOperationIsValid else { return }
            if await handleReauthenticationIfNeeded(
                for: error,
                session: session,
                existingSnapshot: latestDisplayedSnapshot
            ) {
                return
            }

            refreshDiagnostics.record(
                stage: "refresh.hangar.background-failed",
                summary: refreshFailurePrefix,
                detail: "errorType=\(String(reflecting: type(of: error))), localizedDescription=\(error.localizedDescription)",
                level: .warning
            )
        }

        guard shouldContinueSilentHangarActionReconciliation(using: session, generation: generation) else {
            return
        }
    }

    private func shouldContinueSilentHangarActionReconciliation(
        using session: UserSession,
        generation: Int
    ) -> Bool {
        currentAccountOperationIsValid
            && silentHangarActionReconciliationGeneration == generation
            && self.session?.accountKey == session.accountKey
    }

    private func handleReauthenticationIfNeeded(
        for error: Error,
        session: UserSession,
        existingSnapshot: HangarSnapshot?
    ) async -> Bool {
        guard currentAccountOperationIsValid,
              self.session?.id == session.id,
              let liveError = error as? LiveHangarRepositoryError,
              liveError.requiresReauthentication else {
            return false
        }

        let invalidatedSession = session.clearingCookies(
            notes: "The saved RSI session expired and needs a fresh sign-in."
        )
        authDiagnostics.record(
            stage: "auth.reauthenticate",
            summary: "The saved RSI session can no longer refresh live data and needs a fresh sign-in.",
            detail: "reason=\(liveError.localizedDescription)",
            level: .warning
        )
        await persistSession(invalidatedSession)
        guard currentAccountOperationIsValid else { return true }
        lastRefreshErrorMessage = nil
        lastRefreshErrorScope = nil

        let notice = startupErrorMessage(liveError == .sessionExpired
            ? AppLocalizer.string("Your saved RSI session expired. Sign in again to continue refreshing live data.")
            : AppLocalizer.string("This saved RSI account no longer has a usable session. Sign in again to continue refreshing live data.")
        )

        if let existingSnapshot {
            loadState = .loaded(existingSnapshot)
            reauthenticationPrompt = ReauthenticationPrompt(
                title: AppLocalizer.string("Sign In Again"),
                message: notice
            )
        } else {
            await transitionToAuthentication(using: invalidatedSession, notice: notice)
        }

        return true
    }

    private func transitionToAuthentication(using session: UserSession, notice: String) async {
        guard currentAccountOperationIsValid, beginAccountTransition() else { return }
        defer { accountTransitionInProgress = false }
        let generation = accountOperations.generation
        await authService.cancelPendingAuthentication()
        guard generation == accountOperations.generation else { return }
        authDiagnostics.record(
            stage: "auth.transition",
            summary: "Returning to the login flow for the selected RSI account.",
            detail: "displayName=\(session.displayName), notice=\(notice)"
        )
        reauthenticationPrompt = nil
        pendingAuthenticationDraft = AuthenticationDraft(
            loginIdentifier: session.credentials?.loginIdentifier ?? session.email,
            password: session.credentials?.password ?? "",
            notice: notice
        )
        authenticationFlowID = UUID()
        selectedTab = .hangar
        self.session = nil
        lastRefreshAt = nil
        loadState = .idle
        refreshProgress = nil
        concurrentRefreshEntries = []
        lastRefreshErrorMessage = nil
        lastRefreshErrorScope = nil
        activeRefreshScope = nil
        refreshIndicatorStyle = .standardCard
    }

    private func restoreCachedSnapshot(for session: UserSession) async -> Bool {
        let generation = accountOperations.generation
        let revision = snapshotRevision
        let cachedSnapshot: HangarSnapshot?
        do { cachedSnapshot = try await snapshotPersistence.load(for: session) }
        catch {
            if generation == accountOperations.generation, self.session?.id == session.id {
                snapshotStorageErrorMessage = startupErrorMessage(AppLocalizer.errorDescription(error))
            }
            return false
        }
        guard generation == accountOperations.generation, self.session?.id == session.id,
              !Task.isCancelled else { return false }
        guard revision == snapshotRevision, refreshOperationID == nil else { return snapshot != nil }
        guard let cachedSnapshot else { return false }

        lastRefreshAt = cachedSnapshot.lastSyncedAt
        loadState = .loaded(cachedSnapshot)
        refreshProgress = nil
        concurrentRefreshEntries = []
        lastRefreshErrorMessage = nil
        lastRefreshErrorScope = nil
        activeRefreshScope = nil
        reauthenticationPrompt = nil
        requestItemTranslationPreload(for: cachedSnapshot, promptsWhenCacheIsMissing: true)
        return true
    }

    private func reconcileLaunchState(afterUpdate: Bool = false) async {
        guard let session else {
            authDiagnostics.record(
                stage: "auth.launch-state",
                summary: "No active RSI session was found. Showing the login flow."
            )
            loadState = .idle
            return
        }

        guard session.authMode == .developerPreview || !session.cookies.isEmpty else {
            authDiagnostics.record(
                stage: "auth.launch-state",
                summary: "An active RSI account was found, but it no longer has saved cookies.",
                detail: "displayName=\(session.displayName)",
                level: .warning
            )
            await transitionToAuthentication(
                using: session,
                notice: startupErrorMessage(AppLocalizer.string("Your saved RSI session is no longer available. Sign in again to continue."))
            )
            return
        }

        let generation = accountOperations.generation
        let restoredSnapshot = await restoreCachedSnapshot(for: session)
        guard generation == accountOperations.generation, self.session?.id == session.id else { return }

        if restoredSnapshot {
            // An update replaces the old manual full refresh once, independently of the periodic interval.
            let refreshNeeded = afterUpdate || shouldAutoRefreshAfterResume
            authDiagnostics.record(
                stage: "auth.launch-state",
                summary: "Restored the cached snapshot for the active RSI account.",
                detail: "displayName=\(session.displayName), shouldAutoRefresh=\(refreshNeeded)"
            )
            guard refreshNeeded else { return }
            await refresh(scope: .full, indicatorStyle: afterUpdate ? .updateWarning : .standardCard)
            return
        }

        authDiagnostics.record(
            stage: "auth.launch-state",
            summary: "No cached snapshot was available for the active RSI account. Starting a full refresh.",
            detail: "displayName=\(session.displayName)"
        )
        await refresh(scope: .full)
    }

    private var shouldAutoRefreshAfterResume: Bool {
        guard session != nil, !isRefreshing else {
            return false
        }

        return SyncPreferences.shouldAutoRefreshInventory(
            lastRefreshAt: snapshot?.sections.hangar.refreshedAt,
            interval: SyncPreferences.resolvedInventoryAutoRefreshInterval(
                from: userDefaults.string(forKey: SyncPreferences.inventoryAutoRefreshIntervalKey)
            )
        )
    }

    private func refreshedSnapshot(
        for session: UserSession,
        existingSnapshot: HangarSnapshot?,
        scope: RefreshScope,
        affectedPledgeIDs: [Int]? = nil,
        hangarLogBatchHandler: HangarLogBatchHandler? = nil,
        progress: @escaping RefreshProgressHandler
    ) async throws -> HangarSnapshot {
        switch scope {
        case .full:
            let refreshed = try await hangarRepository.fetchSnapshot(for: session, progress: progress)
            return preservingSavedHangarLog(in: refreshed, from: existingSnapshot)
        case .hangar:
            guard let existingSnapshot else {
                return try await hangarRepository.fetchSnapshot(for: session, progress: progress)
            }

            if let affectedPledgeIDs, !affectedPledgeIDs.isEmpty {
                return try await hangarRepository.refreshHangarData(
                    for: session,
                    from: existingSnapshot,
                    affectedPledgeIDs: affectedPledgeIDs,
                    progress: progress
                )
            }

            return try await hangarRepository.refreshHangarData(
                for: session,
                from: existingSnapshot,
                progress: progress
            )
        case .buyback:
            guard let existingSnapshot else {
                return try await hangarRepository.fetchSnapshot(for: session, progress: progress)
            }

            return try await hangarRepository.refreshBuybackData(
                for: session,
                from: existingSnapshot,
                progress: progress
            )
        case .hangarLog:
            let existingSnapshot = existingSnapshot ?? HangarSnapshot(accountHandle: session.handle,
                lastSyncedAt: .distantPast, avatarURL: session.avatarURL, storeCreditUSD: nil,
                packages: [], fleet: [], buyback: [], sections: .empty)

            let mode: HangarLogFetchMode = isPro ? .expanded : .initial
            return try await hangarRepository.refreshHangarLogData(
                for: session,
                from: existingSnapshot,
                mode: mode,
                progress: progress,
                batchHandler: hangarLogBatchHandler
            )
        case .account:
            guard let existingSnapshot else {
                return try await hangarRepository.fetchSnapshot(for: session, progress: progress)
            }

            return try await hangarRepository.refreshAccountData(
                for: session,
                from: existingSnapshot,
                progress: progress
            )
        }
    }

    private func refreshFullSnapshotConcurrently(
        for session: UserSession,
        existingSnapshot: HangarSnapshot?,
        progressRelay: RefreshProgressDisplayRelay
    ) async throws -> HangarSnapshot {
        var refreshedSnapshot = try await hangarRepository.fetchSnapshot(for: session, preserving: existingSnapshot) { progress in
            progressRelay.submit(progress)
        }

        if let existingSnapshot {
            refreshedSnapshot = refreshedSnapshot.preservingUnavailableProfile(from: existingSnapshot).replacingSections(refreshedSnapshot.sections)
        }

        return preservingSavedHangarLog(in: refreshedSnapshot, from: existingSnapshot)
    }

    private func preservingSavedHangarLog(in refreshed: HangarSnapshot, from saved: HangarSnapshot?) -> HangarSnapshot {
        var sections = refreshed.sections
        sections.hangarLog = saved?.sections.hangarLog ?? SnapshotSectionState()
        return refreshed.updatingHangarLogs(hangarLogs: saved?.hangarLogs ?? [],
            lastSyncedAt: refreshed.lastSyncedAt).replacingSections(sections)
    }

    private func persistResolvedAccountIdentityIfNeeded(
        from snapshot: HangarSnapshot,
        baseSession: UserSession
    ) async {
        guard let resolvedHandle = RSIProfileHandleResolver.normalizedHandle(snapshot.accountHandle) else {
            return
        }

        let currentDisplayName = baseSession.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let loginIdentifier = baseSession.credentials?.loginIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let shouldReplaceDisplayName = currentDisplayName.isEmpty
            || currentDisplayName.contains("@")
            || currentDisplayName.caseInsensitiveCompare(baseSession.email) == .orderedSame
            || loginIdentifier.map { currentDisplayName.caseInsensitiveCompare($0) == .orderedSame } == true
        let updatedSession = baseSession.updatingProfile(
            handle: resolvedHandle,
            displayName: snapshot.accountDisplayName ?? (shouldReplaceDisplayName ? resolvedHandle : currentDisplayName),
            avatarURL: snapshot.avatarURL
        )
        guard updatedSession != baseSession else { return }
        await persistSession(updatedSession)
    }

    func loadMoreHangarLogEntries() async {
        guard refreshOperationID == nil, !accountOperations.hasMutation else { return }
        let reservation = UUID()
        let generation = accountOperations.generation
        refreshOperationID = reservation
        defer {
            if refreshOperationID == reservation { refreshOperationID = nil }
            if Task.isCancelled && generation == accountOperations.generation {
                refreshOperationID = nil
                clearRefreshPresentation()
                if case .loading = loadState { loadState = .idle }
            }
        }
        _ = try? await withOwnedAccountOperation(mutation: false) {
            guard let owner = AccountOperationContext.owner else { return }
            self.refreshOperationID = owner.id
            defer { if self.refreshOperationID == owner.id { self.refreshOperationID = nil } }
            await self.performLoadMoreHangarLogEntries()
        }
    }

    private func performLoadMoreHangarLogEntries() async {
        guard let session,
              let existingSnapshot = snapshot,
              !isRefreshing,
              isPro else {
            return
        }

        activeRefreshScope = .hangarLog
        prepareRefreshPresentationForNewRefresh()
        refreshIndicatorStyle = .standardCard
        refreshProgress = RefreshProgress(
            stage: .hangarLog,
            stepNumber: 1,
            stepCount: 2,
            detail: AppLocalizer.string("Loading older hangar log entries from RSI."),
            completedUnitCount: 0,
            totalUnitCount: 1
        )
        beginRefreshDiagnostics(
            for: .hangarLog,
            session: session,
            context: AppLocalizer.string("Loading older hangar log entries from RSI.")
        )
        let owner = AccountOperationContext.owner
        let progressRelay = RefreshProgressDisplayRelay { [weak self] progress in
            guard let self, self.currentAccountOperationIsValid(owner) else { return }
            self.applyIncomingRefreshProgress(progress)
        }

        defer {
            progressRelay.cancel()
            if let owner, accountOperations.isCurrent(owner, session: session) {
                refreshProgress = nil
                concurrentRefreshEntries = []
                activeRefreshScope = nil
            }
        }

        do {
            let refreshedSnapshot = try await hangarRepository.refreshHangarLogData(
                for: session,
                from: existingSnapshot,
                mode: .expanded
            ) { progress in
                progressRelay.submit(progress)
            }

            guard currentAccountOperationIsValid else { return }
            completeVisibleRefresh(
                refreshedSnapshot,
                diagnosticsStage: "refresh.hangar-log.expanded",
                diagnosticsSummary: "Loaded additional hangar log history from RSI."
            )
            persistSnapshotInBackground(refreshedSnapshot, for: session)
            return
        } catch {
            guard currentAccountOperationIsValid else { return }
            if await handleReauthenticationIfNeeded(
                for: error,
                session: session,
                existingSnapshot: existingSnapshot
            ) {
                return
            }

            loadState = .loaded(existingSnapshot)
            presentRefreshError(
                AppLocalizer.format("Unable to refresh the hangar log. %@", AppLocalizer.errorDescription(error)),
                scope: .hangarLog,
                error: error
            )
        }
    }

    private func applyIncomingRefreshProgress(_ progress: RefreshProgress) {
        guard !suppressesRefreshProgressUntilNextRefresh else {
            return
        }

        guard let trackerID = progress.trackerID,
              let area = ConcurrentRefreshEntry.Area(rawValue: trackerID) else {
            concurrentRefreshEntries = []
            refreshProgress = progress
            if progress.isFinalStepComplete {
                scheduleCompletedRefreshPresentationDismissal()
            }
            return
        }

        refreshProgress = nil

        let isComplete = isCompletedConcurrentRefreshProgress(progress)
        let entry = ConcurrentRefreshEntry(
            area: area,
            progress: progress,
            isComplete: isComplete || concurrentRefreshEntries.first(where: { $0.area == area })?.isComplete == true
        )

        if let existingIndex = concurrentRefreshEntries.firstIndex(where: { $0.area == area }) {
            concurrentRefreshEntries[existingIndex] = entry
        } else {
            concurrentRefreshEntries.append(entry)
        }

        concurrentRefreshEntries.sort { lhs, rhs in
            refreshAreaSortIndex(lhs.area) < refreshAreaSortIndex(rhs.area)
        }

        if isComplete, concurrentRefreshEntries.allSatisfy(\.isComplete) {
            refreshProgress = RefreshProgress(
                stage: .finalizing,
                stepNumber: max(progress.stepNumber, progress.stepCount),
                stepCount: progress.stepCount,
                detail: AppLocalizer.string("Hangar, buyback, and account syncs are ready."),
                completedUnitCount: 0,
                totalUnitCount: nil
            )
            scheduleCompletedRefreshPresentationDismissal()
        }
    }

    private func prepareRefreshPresentationForNewRefresh() {
        completedRefreshPresentationDismissalTask?.cancel()
        completedRefreshPresentationDismissalTask = nil
        suppressesRefreshProgressUntilNextRefresh = false
    }

    private func scheduleCompletedRefreshPresentationDismissal() {
        guard completedRefreshPresentationDismissalTask == nil else {
            return
        }

        completedRefreshPresentationDismissalTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else {
                return
            }

            self.suppressesRefreshProgressUntilNextRefresh = true
            self.refreshProgress = nil
            self.concurrentRefreshEntries = []
            self.completedRefreshPresentationDismissalTask = nil
        }
    }

    private func isCompletedConcurrentRefreshProgress(_ progress: RefreshProgress) -> Bool {
        guard let totalUnitCount = progress.totalUnitCount, totalUnitCount > 0 else {
            return false
        }

        return progress.completedUnitCount >= totalUnitCount
    }

    private func refreshAreaSortIndex(_ area: ConcurrentRefreshEntry.Area) -> Int {
        switch area {
        case .hangar:
            return 0
        case .buyback:
            return 1
        case .account:
            return 2
        }
    }

    private func initialProgress(for session: UserSession, scope: RefreshScope) -> RefreshProgress {
        if session.authMode == .developerPreview {
            return RefreshProgress(
                stage: .preview,
                stepNumber: 1,
                stepCount: 1,
                detail: AppLocalizer.string("Loading the local sample hangar snapshot."),
                completedUnitCount: 0,
                totalUnitCount: 1
            )
        }

        return RefreshProgress(
            stage: .preparingSession,
            stepNumber: 1,
            stepCount: stepCount(for: scope),
            detail: initialRefreshDetail(for: scope),
            completedUnitCount: 0,
            totalUnitCount: 1
        )
    }

    private func initialConcurrentRefreshEntries(
        for session: UserSession,
        scope: RefreshScope
    ) -> [ConcurrentRefreshEntry] {
        guard scope == .full, session.authMode != .developerPreview else {
            return []
        }

        return ConcurrentRefreshEntry.Area.allCases.map { area in
            ConcurrentRefreshEntry(
                area: area,
                progress: RefreshProgress(
                    stage: .preparingSession,
                    stepNumber: 1,
                    stepCount: 1,
                    detail: AppLocalizer.string("Waiting for refresh to start."),
                    completedUnitCount: 0,
                    totalUnitCount: nil,
                    trackerID: area.rawValue,
                    trackerTitle: area.title
                ),
                isComplete: false
            )
        }
    }

    private func stepCount(for scope: RefreshScope) -> Int {
        switch scope {
        case .full:
            return 4
        case .hangar:
            return 3
        case .buyback, .hangarLog, .account:
            return 2
        }
    }

    private func initialRefreshDetail(for scope: RefreshScope) -> String {
        switch scope {
        case .full:
            return AppLocalizer.string("Preparing your saved RSI cookies for a full refresh.")
        case .hangar:
            return AppLocalizer.string("Preparing your saved RSI cookies for a hangar refresh.")
        case .buyback:
            return AppLocalizer.string("Preparing your saved RSI cookies for a buy-back refresh.")
        case .hangarLog:
            return AppLocalizer.string("Preparing your saved RSI cookies for a hangar log refresh.")
        case .account:
            return AppLocalizer.string("Preparing your saved RSI cookies for an account refresh.")
        }
    }

    @discardableResult
    private func persistSession(_ session: UserSession, resetContent: Bool = false) async -> Bool {
        await changeStoredSessions(resetContent: resetContent) {
            try await self.sessionStore.save(session, makeActive: true)
        }
    }

    private func changeStoredSessions(
        resetContent: Bool,
        operation: () async throws -> StoredSessionsSnapshot
    ) async -> Bool {
        let generation = accountOperations.generation
        guard currentAccountOperationIsValid else { return false }
        do {
            let stored = try await operation()
            guard generation == accountOperations.generation, currentAccountOperationIsValid else { return false }
            applyStoredSessions(stored, resetContent: resetContent)
            return true
        } catch {
            presentSessionStorageError(error)
            return false
        }
    }

    private func presentSessionStorageError(_ error: Error) {
        guard currentAccountOperationIsValid else { return }
        sessionStorageErrorMessage = startupErrorMessage(AppLocalizer.errorDescription(error))
        var detail: String?
        if case let SessionStoreError.security(operation, status) = error {
            detail = "operation=\(operation.rawValue), status=\(status)"
        }
        authDiagnostics.record(
            stage: "auth.secure-storage",
            summary: "Secure account storage failed; the previous saved state was retained.",
            detail: detail,
            level: .error
        )
    }

    private func applyStoredSessions(_ snapshot: StoredSessionsSnapshot, resetContent: Bool) {
        let previousSessionID = session?.id
        if previousSessionID != snapshot.activeSession?.id && !accountTransitionInProgress { invalidateAccountWork() }
        session = snapshot.activeSession
        savedSessions = snapshot.savedSessions
        let secrets = snapshot.savedSessions.flatMap(DiagnosticPrivacy.sensitiveValues)
        authDiagnostics.protect(values: secrets)
        refreshDiagnostics.protect(values: secrets)

        guard resetContent || previousSessionID != snapshot.activeSession?.id else {
            return
        }

        lastRefreshAt = nil
        loadState = .idle
        refreshProgress = nil
        concurrentRefreshEntries = []
        lastRefreshErrorMessage = nil
        lastRefreshErrorScope = nil
        activeRefreshScope = nil
        refreshIndicatorStyle = .standardCard
    }

    private func beginRefreshDiagnostics(
        for scope: RefreshScope,
        session: UserSession,
        context: String? = nil
    ) {
        refreshDiagnostics.reset(
            context: context ?? "Starting a \(refreshScopeDisplayName(scope).lowercased()) refresh."
        )
        refreshDiagnostics.protect(values: DiagnosticPrivacy.sensitiveValues(for: session))
        refreshDiagnostics.record(
            stage: "refresh.context",
            summary: "Prepared the \(refreshScopeDisplayName(scope).lowercased()) refresh pipeline.",
            detail: [
                "account=\(session.displayName)",
                "handle=\(session.handle)",
                "cookieCount=\(session.cookies.count)",
                "authMode=\(session.authMode.rawValue)",
                "lastRefreshAt=\(lastRefreshAt?.formatted(date: .abbreviated, time: .standard) ?? "none")"
            ].joined(separator: ", ")
        )
    }

    private func presentRefreshError(
        _ message: String,
        scope: RefreshScope,
        error: Error
    ) {
        lastRefreshErrorMessage = refreshDiagnostics.redacted(message)
        lastRefreshErrorScope = scope
        recordRefreshFailure(message, scope: scope, error: error)
    }

    private func recordRefreshFailure(
        _ message: String,
        scope: RefreshScope,
        error: Error
    ) {
        refreshDiagnostics.record(
            stage: "refresh.failed",
            summary: "\(refreshScopeDisplayName(scope)) refresh failed.",
            detail: [
                "message=\(message)",
                "errorType=\(String(reflecting: type(of: error)))",
                "localizedDescription=\(error.localizedDescription)"
            ].joined(separator: "\n"),
            level: .error
        )
    }

    private func refreshScopeDisplayName(_ scope: RefreshScope) -> String {
        switch scope {
        case .full:
            return AppLocalizer.string("Full account")
        case .hangar:
            return AppLocalizer.string("Hangar")
        case .buyback:
            return AppLocalizer.string("Buy Back")
        case .hangarLog:
            return AppLocalizer.string("Hangar Log")
        case .account:
            return AppLocalizer.string("Account")
        }
    }

    private func detectAppUpdateIfNeeded() -> Bool {
        guard let currentVersion = currentAppVersionIdentifier() else { return false }

        let previousVersion = userDefaults.string(forKey: Self.lastLaunchedVersionDefaultsKey)
        userDefaults.set(currentVersion, forKey: Self.lastLaunchedVersionDefaultsKey)

        guard let previousVersion else {
            userDefaults.set(
                currentVersion,
                forKey: Self.itemTranslationMethodAcknowledgedVersionDefaultsKey
            )
            return false
        }

        let refreshAfterUpdate = previousVersion != currentVersion && session != nil
        let acknowledgedMethodVersion = userDefaults.string(
            forKey: Self.itemTranslationMethodAcknowledgedVersionDefaultsKey
        )
        let hasPersistedTranslationMethod = userDefaults.string(
            forKey: HangarItemTranslationMissMode.storageKey
        ).flatMap(HangarItemTranslationMissMode.init(rawValue:)) != nil

        if acknowledgedMethodVersion != currentVersion,
           HangarItemTranslationMethodPromptPolicy.shouldPromptAfterUpgrade(
               hasPersistedSelection: hasPersistedTranslationMethod
           ) {
            let prompt = ItemTranslationMethodPrompt(
                language: currentHangarItemLanguage,
                currentMode: currentHangarItemTranslationMissMode,
                reason: .appUpdate
            )
            if refreshAfterUpdate {
                pendingUpgradeItemTranslationMethodPrompt = prompt
            } else {
                itemTranslationMethodPrompt = prompt
            }
        }

        return refreshAfterUpdate
    }

    private func scheduleSilentItemTranslationDictionaryRefreshIfNeeded(
        now: Date = .now
    ) {
        let language = currentHangarItemLanguage
        guard HangarItemTranslationBackgroundRefreshPolicy.shouldRefresh(
            for: language
        ) else {
            silentItemTranslationDictionaryRefreshTask?.cancel()
            silentItemTranslationDictionaryRefreshTask = nil
            silentItemTranslationDictionaryRefreshGeneration &+= 1
            return
        }

        guard silentItemTranslationDictionaryRefreshTask == nil else {
            return
        }

        if let lastStartedAt = lastSilentItemTranslationDictionaryRefreshStartedAt,
           now.timeIntervalSince(lastStartedAt)
            < Self.silentItemTranslationDictionaryRefreshCoalescingInterval {
            return
        }

        lastSilentItemTranslationDictionaryRefreshStartedAt = now
        silentItemTranslationDictionaryRefreshGeneration &+= 1
        let generation = silentItemTranslationDictionaryRefreshGeneration
        silentItemTranslationDictionaryRefreshTask = Task.detached(priority: .utility) { [weak self] in
            do {
                _ = try await HostedHangarItemTranslationStore.shared.refreshDictionary(
                    for: language,
                    using: HostedHangarItemTranslationClient(language: language)
                )
                await self?.completeSilentItemTranslationDictionaryRefresh(
                    for: language,
                    generation: generation,
                    errorDescription: nil
                )
            } catch {
                await self?.completeSilentItemTranslationDictionaryRefresh(
                    for: language,
                    generation: generation,
                    errorDescription: error.localizedDescription
                )
            }
        }
    }

    private func completeSilentItemTranslationDictionaryRefresh(
        for language: HangarItemLanguage,
        generation: Int,
        errorDescription: String?
    ) {
        guard generation == silentItemTranslationDictionaryRefreshGeneration else {
            return
        }

        silentItemTranslationDictionaryRefreshTask = nil
        guard errorDescription == nil else {
#if DEBUG
            let message = errorDescription ?? "Unknown error"
            print("Silent item translation dictionary refresh failed: \(message)")
#endif
            return
        }

        guard currentHangarItemLanguage == language else {
            return
        }
        itemTranslationDictionaryRefreshGeneration &+= 1
    }

    var currentVersionUpdateNotes: [String] {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            return []
        }
        return (Self.versionUpdateNoteKeysByShortVersion[version] ?? []).map(AppLocalizer.string)
    }

    private func meltAuthorizationReason(for packageGroup: GroupedHangarPackage, quantity: Int) -> String {
        let packageTitle = packageGroup.representative.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let quantityLabel = quantity == 1
            ? AppLocalizer.string("this item")
            : AppLocalizer.format("%lld copies", quantity)
        let titleSegment = packageTitle.isEmpty ? "" : " (\(packageTitle))"
        return AppLocalizer.format(
            "Confirm melting %@%@. This action cannot be undone.",
            quantityLabel,
            titleSegment
        )
    }

    private func selectedUpgradeItemPledgeID(for packageGroup: GroupedHangarPackage) throws -> Int {
        guard packageGroup.representative.canApplyStoredUpgrade else {
            throw HangarAccountActionError.notOwnedUpgradeItem
        }

        guard let upgradeItemPledgeID = packageGroup.packages.first?.id, upgradeItemPledgeID > 0 else {
            throw HangarAccountActionError.notOwnedUpgradeItem
        }

        return upgradeItemPledgeID
    }

    private func enrichUpgradeTargets(
        _ targets: [UpgradeTargetCandidate],
        from snapshot: HangarSnapshot?
    ) -> [UpgradeTargetCandidate] {
        guard let snapshot else {
            return targets
        }

        let packagesByID = Dictionary(uniqueKeysWithValues: snapshot.packages.map { ($0.id, $0) })

        return targets.map { target in
            guard let package = packagesByID[target.pledgeID] else {
                return target
            }

            return UpgradeTargetCandidate(
                pledgeID: target.pledgeID,
                title: package.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? target.title : package.title,
                status: package.status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? target.status : package.status,
                insurance: package.displayedInsurance ?? target.insurance,
                thumbnailURL: package.thumbnailURL ?? target.thumbnailURL
            )
        }
    }

    private func upgradeAuthorizationReason(
        for packageGroup: GroupedHangarPackage,
        target: UpgradeTargetCandidate
    ) -> String {
        let upgradeTitle = packageGroup.representative.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedUpgradeTitle = upgradeTitle.isEmpty ? AppLocalizer.string("this stored upgrade") : upgradeTitle
        let targetTitle = target.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTargetTitle = targetTitle.isEmpty ? AppLocalizer.string("the selected pledge") : targetTitle
        return AppLocalizer.format(
            "Confirm applying %@ to %@. Hangar Express will reuse your saved RSI password after this verification.",
            resolvedUpgradeTitle,
            resolvedTargetTitle
        )
    }

    private func characterRepairAuthorizationReason() -> String {
        AppLocalizer.string("Confirm requesting an RSI character repair. This action cannot be undone and can only be requested once every 1 hour.")
    }

    private func giftAuthorizationReason(
        for packageGroup: GroupedHangarPackage,
        quantity: Int,
        recipientEmail: String
    ) -> String {
        let packageTitle = packageGroup.representative.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let quantityLabel = quantity == 1
            ? AppLocalizer.string("this item")
            : AppLocalizer.format("%lld copies", quantity)
        let titleSegment = packageTitle.isEmpty ? "" : " (\(packageTitle))"
        return AppLocalizer.format(
            "Confirm gifting %@%@ to %@. RSI will send the gift email after this verification.",
            quantityLabel,
            titleSegment,
            recipientEmail
        )
    }

    private func bulkMeltAuthorizationReason(for packages: [HangarPackage]) -> String {
        let selectionLabel = AppLocalizer.format("%lld selected pledge(s)", packages.count)
        return AppLocalizer.format(
            "Confirm melting %@. This action cannot be undone.",
            selectionLabel
        )
    }

    private func bulkGiftAuthorizationReason(
        for packages: [HangarPackage],
        recipientEmail: String
    ) -> String {
        let selectionLabel = AppLocalizer.format("%lld selected pledge(s)", packages.count)
        return AppLocalizer.format(
            "Confirm gifting %@ to %@. RSI will send the gift email after this verification.",
            selectionLabel,
            recipientEmail
        )
    }

    private func resolvedGiftRecipientName(from rawValue: String, session: UserSession) -> String {
        let trimmedValue = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedValue.isEmpty {
            return trimmedValue
        }

        return AppLocalizer.string("User")
    }

    private static func isValidGiftRecipientEmail(_ value: String) -> Bool {
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let components = trimmedValue.split(separator: "@", omittingEmptySubsequences: false)
        guard components.count == 2,
              !components[0].isEmpty,
              !components[1].isEmpty else {
            return false
        }

        let domainParts = components[1].split(separator: ".", omittingEmptySubsequences: false)
        return domainParts.count >= 2 && !domainParts.contains(where: \.isEmpty)
    }

    private func showCompletedActionBanner(title: String, message: String) {
        showTransientBanner(
            title: title,
            message: message,
            durationNanoseconds: Self.actionCompletionBannerDurationNanoseconds
        )
    }

    private func showTransientBanner(
        title: String,
        message: String,
        style: TransientBanner.Style = .success,
        durationNanoseconds: UInt64? = nil
    ) {
        let resolvedDurationNanoseconds = durationNanoseconds ?? Self.actionCompletionBannerDurationNanoseconds
        let banner = TransientBanner(
            title: title,
            message: message,
            style: style
        )
        transientBanner = banner

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: resolvedDurationNanoseconds)

            guard self?.transientBanner?.id == banner.id else {
                return
            }

            self?.transientBanner = nil
        }
    }

    private func withTimeout<T: Sendable>(
        seconds: Int,
        submission: Bool = true,
        operation: @escaping @Sendable () async throws -> T,
        onTimeout: @escaping @Sendable () -> Error
    ) async throws -> T {
        try requireCurrentAccountOperation()
        let submittingOwner = submission ? AccountOperationContext.owner : nil
        let submittingSession = session
        if let submittingOwner, let submittingSession {
            accountOperations.willSubmit(submittingOwner, session: submittingSession)
        }
        defer {
            if let submittingOwner, let submittingSession {
                accountOperations.finishedSubmission(submittingOwner, session: submittingSession)
            }
        }
        let value = try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }

            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
                throw onTimeout()
            }

            let result = try await group.next()!
            group.cancelAll()
            return result
        }
        try requireCurrentAccountOperation()
        if let submittingOwner, let submittingSession {
            accountOperations.receivedResponse(submittingOwner, session: submittingSession)
        }
        return value
    }

    private func currentAppVersionIdentifier() -> String? {
        let shortVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let buildVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String

        switch (shortVersion?.trimmingCharacters(in: .whitespacesAndNewlines), buildVersion?.trimmingCharacters(in: .whitespacesAndNewlines)) {
        case let (.some(shortVersion), .some(buildVersion)) where !shortVersion.isEmpty && !buildVersion.isEmpty:
            return "\(shortVersion) (\(buildVersion))"
        case let (.some(shortVersion), _) where !shortVersion.isEmpty:
            return shortVersion
        case let (_, .some(buildVersion)) where !buildVersion.isEmpty:
            return buildVersion
        default:
            return nil
        }
    }

    private func invalidateImageCache(
        for scope: RefreshScope,
        previousSnapshot: HangarSnapshot?,
        refreshedSnapshot: HangarSnapshot
    ) async {
        guard currentAccountOperationIsValid else { return }
        let previousURLs = imageURLs(for: scope, in: previousSnapshot)
        let refreshedURLs = imageURLs(for: scope, in: refreshedSnapshot)
        let removed = previousURLs.subtracting(allImageURLs(in: refreshedSnapshot))
        if !removed.isEmpty { await imageCache.clear(urls: Array(removed)) }
        guard currentAccountOperationIsValid else { return }
        let changed = await imageCache.revalidate(urls: Array(previousURLs.intersection(refreshedURLs)), force: false)
        guard currentAccountOperationIsValid else { return }
        let affected = removed.union(changed)
        guard !affected.isEmpty else { return }

        if !affected.isDisjoint(with: hangarAndFleetImageURLs(in: previousSnapshot).union(hangarAndFleetImageURLs(in: refreshedSnapshot))) {
            hangarFleetImageReloadToken = UUID()
        }
        if !affected.isDisjoint(with: buybackImageURLs(in: previousSnapshot).union(buybackImageURLs(in: refreshedSnapshot))) {
            buybackImageReloadToken = UUID()
        }
        if !affected.isDisjoint(with: accountImageURLs(in: previousSnapshot).union(accountImageURLs(in: refreshedSnapshot))) {
            accountImageReloadToken = UUID()
        }
    }

    private func imageURLs(for scope: RefreshScope, in snapshot: HangarSnapshot?) -> Set<URL> {
        switch scope {
        case .full: allImageURLs(in: snapshot)
        case .hangar: hangarAndFleetImageURLs(in: snapshot)
        case .buyback: buybackImageURLs(in: snapshot)
        case .account: accountImageURLs(in: snapshot)
        case .hangarLog: []
        }
    }

    private func allImageURLs(in snapshot: HangarSnapshot?) -> Set<URL> {
        hangarAndFleetImageURLs(in: snapshot)
            .union(buybackImageURLs(in: snapshot))
            .union(accountImageURLs(in: snapshot))
    }

    private func hangarAndFleetImageURLs(in snapshot: HangarSnapshot?) -> Set<URL> {
        guard let snapshot else {
            return []
        }

        var urls = Set<URL>()

        for package in snapshot.packages {
            if let thumbnailURL = package.thumbnailURL {
                urls.insert(thumbnailURL)
            }

            for item in package.contents {
                if let imageURL = item.imageURL {
                    urls.insert(imageURL)
                }

                if let sourceImageURL = item.upgradePricing?.sourceShipImageURL {
                    urls.insert(sourceImageURL)
                }

                if let targetImageURL = item.upgradePricing?.targetShipImageURL {
                    urls.insert(targetImageURL)
                }
            }
        }

        for ship in snapshot.fleet {
            if let imageURL = ship.imageURL {
                urls.insert(imageURL)
            }

            if let manufacturerLogoURL = ship.manufacturerLogoURL {
                urls.insert(manufacturerLogoURL)
            }
        }

        return urls
    }

    private func buybackImageURLs(in snapshot: HangarSnapshot?) -> Set<URL> {
        guard let snapshot else {
            return []
        }

        return Set(snapshot.buyback.compactMap(\.imageURL))
    }

    private func accountImageURLs(in snapshot: HangarSnapshot?) -> Set<URL> {
        guard let snapshot else {
            return []
        }

        var urls = Set<URL>()

        if let avatarURL = snapshot.avatarURL {
            urls.insert(avatarURL)
        }

        // Account surfaces can use fleet images as profile-card backgrounds and picker thumbnails.
        for ship in snapshot.fleet {
            if let imageURL = ship.imageURL {
                urls.insert(imageURL)
            }
        }

        return urls
    }
}

private extension AppModel.ItemTranslationPreloadProgress.Phase {
    init(_ phase: OnDeviceHangarItemTranslationPreloadProgress.Phase) {
        switch phase {
        case .preparing:
            self = .preparing
        case .translating:
            self = .translating
        case .finished:
            self = .finished
        case .downloadRequired:
            self = .downloadRequired
        case .unavailable:
            self = .unavailable
        case .failed:
            self = .failed
        }
    }
}

extension AppModel {
    func melt(packageGroup: GroupedHangarPackage, quantity: Int) async throws -> Void {
        try await withOwnedAccountOperation(mutation: true) {
            try await self.performMelt(packageGroup: packageGroup, quantity: quantity)
        }
    }

    func melt(packageGroups: [GroupedHangarPackage]) async throws -> Void {
        try await withOwnedAccountOperation(mutation: true) {
            try await self.performBulkMelt(packageGroups: packageGroups)
        }
    }

    func gift(packageGroup: GroupedHangarPackage, quantity: Int, recipientName: String, recipientEmail: String) async throws -> Void {
        try await withOwnedAccountOperation(mutation: true) {
            try await self.performGift(packageGroup: packageGroup, quantity: quantity, recipientName: recipientName, recipientEmail: recipientEmail)
        }
    }

    func gift(packageGroups: [GroupedHangarPackage], recipientName: String, recipientEmail: String) async throws -> Void {
        try await withOwnedAccountOperation(mutation: true) {
            try await self.performBulkGift(packageGroups: packageGroups, recipientName: recipientName, recipientEmail: recipientEmail)
        }
    }

    func applyUpgrade(packageGroup: GroupedHangarPackage, target: UpgradeTargetCandidate) async throws -> Void {
        try await withOwnedAccountOperation(mutation: true) {
            try await self.performApplyUpgrade(packageGroup: packageGroup, target: target)
        }
    }

    func requestCharacterRepair(reason: String, issueCouncilURL: String?) async throws -> Void {
        try await withOwnedAccountOperation(mutation: true) {
            try await self.performCharacterRepair(reason: reason, issueCouncilURL: issueCouncilURL)
        }
    }

    func fetchBuybackDetails(for pledge: BuybackPledge) async throws -> BuybackPledgeDetails {
        try await withOwnedAccountOperation(mutation: false) {
            guard let session = self.session else { throw HangarAccountActionError.missingSession }
            guard pledge.id > 0 else { throw HangarAccountActionError.invalidBuybackItem }
            return try await self.hangarRepository.fetchBuybackDetails(for: session, pledge: pledge)
        }
    }

    func prepareBuybackCheckout(for pledge: BuybackPledge) async throws -> BuybackCheckoutPreparation {
        try await withOwnedAccountOperation(mutation: true) {
            try await self.performBuybackCheckout(for: pledge)
        }
    }

    func prepareWBCCUCheckout(items: [WBCCUCheckoutItem]) async throws -> WBCCUCheckoutPreparation {
        try await withOwnedAccountOperation(mutation: true) {
            try await self.performWBCCUCheckout(items: items)
        }
    }

    func addLimitedShipToCart(_ ship: LimitedShipSale, log: @escaping LimitedShipCartLogHandler = { _ in }) async throws -> LimitedShipCartInsertionResult {
        try await withOwnedAccountOperation(mutation: true) {
            try await self.performLimitedShipCart(ship, log: log)
        }
    }

    func requestAuthorizedDevicesVerificationCode() async throws -> Void {
        try await withOwnedAccountOperation(mutation: true) {
            try await self.performDevicesCodeRequest()
        }
    }

    func verifyAuthorizedDevices(code: String) async throws -> [AuthorizedDevice] {
        try await withOwnedAccountOperation(mutation: true) {
            try await self.performDevicesVerification(code: code)
        }
    }

    func removeAuthorizedDevice(_ device: AuthorizedDevice) async throws -> Void {
        try await withOwnedAccountOperation(mutation: true) {
            try await self.performDeviceRemoval(device)
        }
    }

    func removeAuthorizedDevicesExceptCurrent(_ devices: [AuthorizedDevice]) async throws -> Void {
        try await withOwnedAccountOperation(mutation: true) {
            try await self.performBulkDeviceRemoval(devices)
        }
    }

    func fetchUpgradeTargets(for packageGroup: GroupedHangarPackage) async throws -> [UpgradeTargetCandidate] {
        try await withOwnedAccountOperation(mutation: false) {
            try await self.performUpgradeTargets(for: packageGroup)
        }
    }

    func fetchAuthorizedDevices() async throws -> [AuthorizedDevice] {
        try await withOwnedAccountOperation(mutation: false) {
            try await self.performFetchDevices()
        }
    }

    func waitForAccountOperationJobs(accountID: UUID? = nil) async { await accountOperations.waitForJobs(accountID: accountID) }
    var accountContextGeneration: UInt64 { accountOperations.generation }
    var requiresMutationReview: Bool {
        !accountOperations.hasMutation && (session.map { accountOperations.requiresReview($0) } ?? false)
    }
    var canAcknowledgeMutationReview: Bool {
        !accountOperations.hasMutation && (session.map { accountOperations.canAcknowledgeReview($0) } ?? false)
    }
    func acknowledgeMutationReview() { if let session { accountOperations.acknowledgeReview(session) } }

    private var currentAccountOperationIsValid: Bool {
        currentAccountOperationIsValid(AccountOperationContext.owner)
    }
    private func currentAccountOperationIsValid(_ owner: AccountOperationOwner?) -> Bool {
        guard let owner else { return !Task.isCancelled }
        return !Task.isCancelled && accountOperations.isCurrent(owner, session: session)
    }
    private func requireCurrentAccountOperation() throws {
        guard currentAccountOperationIsValid else { throw AccountOperationError.obsolete }
    }
    private func withOwnedAccountOperation<T: Sendable>(
        mutation: Bool, operation: @escaping @MainActor () async throws -> T
    ) async throws -> T {
        if let inherited = AccountOperationContext.owner {
            try requireCurrentAccountOperation()
            guard !mutation || inherited.mutation else { throw AccountOperationError.busy }
            return try await operation()
        }
        guard !accountTransitionInProgress, let session else { throw AccountOperationError.obsolete }
        if mutation && refreshOperationID != nil { throw HangarAccountActionError.actionInProgress }
        let owner = try accountOperations.begin(session: session, mutation: mutation)
        let jobID = UUID()
        let task = Task { @MainActor in
            try await AccountOperationContext.$owner.withValue(owner) {
                try self.requireCurrentAccountOperation()
                return try await operation()
            }
        }
        let reply = AccountOperationResult<T>()
        accountOperations.track(owner, id: jobID) {
            task.cancel()
            reply.resolve(.failure(AccountOperationError.obsolete))
        }
        do {
            let value = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    reply.install(continuation)
                    Task {
                        let result: Result<T, Error>
                        do { result = .success(try await task.value) }
                        catch { result = .failure(error) }
                        self.accountOperations.finishedJob(jobID)
                        reply.resolve(result)
                    }
                }
            } onCancel: {
                task.cancel()
                reply.resolve(.failure(CancellationError()))
            }
            guard currentAccountOperationIsValid(owner) else { throw AccountOperationError.obsolete }
            accountOperations.finish(owner, session: session, succeeded: true)
            return value
        } catch {
            if reconciliationOwner?.id == owner.id { cancelSilentHangarActionReconciliation() }
            accountOperations.finish(owner, session: session, succeeded: false,
                                     responseIsUsable: currentAccountOperationIsValid(owner))
            throw error
        }
    }

    private func invalidateAccountWork() {
        pendingUpgradeItemTranslationMethodPrompt = nil
        pendingRewardRefresh = nil
        accountOperations.invalidate()
        refreshOperationID = nil
        cancelSilentHangarActionReconciliation()
        postRefreshImageTask?.cancel(); postRefreshImageTask = nil
        itemTranslationPreloadTask?.cancel(); itemTranslationPreloadGeneration &+= 1
        itemTranslationPreloadStallTask?.cancel(); itemTranslationPreloadProgressDismissalTask?.cancel()
        itemTranslationPreloadProgress = nil
        cloudItemTranslationUploadProgress = nil
        itemTranslationPreprocessPrompt = nil
        clearRefreshPresentation()
        transientBanner = nil
        startupActivity = nil
        sessionStorageErrorMessage = nil
        snapshotStorageErrorMessage = nil
        inventoryPresentationTask?.cancel()
        requestedInventoryPresentationKey = nil; inventoryPresentation = nil
        Task { await inventorySearchBuilder.clear() }
        authenticationFlowID = UUID()
    }
    private func beginAccountTransition(invalidate: Bool = true) -> Bool {
        guard !accountTransitionInProgress else { return false }
        accountTransitionInProgress = true
        if invalidate { invalidateAccountWork() }
        return true
    }

}

extension AppModel {
    func ccuShipHistory(for session: UserSession) -> CCUShipHistory {
        CCUShipHistory(defaults: userDefaults, account: session.accountKey)
    }

    var rewardHistory: RewardHistory { RewardHistory(defaults: userDefaults) }

    func acceptedEventRewardsNotice(for session: UserSession) -> Bool {
        userDefaults.bool(forKey: EventRewardsNotice.key(for: session.accountKey))
    }

    func acceptEventRewardsNotice(for session: UserSession) {
        guard self.session?.id == session.id else { return }
        userDefaults.set(true, forKey: EventRewardsNotice.key(for: session.accountKey))
    }

    // Consume once on sheet dismissal, including stopped or partially successful batches.
    func refreshAfterEventRewardsDismissal() async {
        guard let pending = pendingRewardRefresh else { return }
        pendingRewardRefresh = nil
        guard pending.accountID == session?.id, pending.generation == accountContextGeneration,
              snapshot != nil else { return }
        await refresh(scope: .hangar)
    }

    func recentEventRewards(for account: UserSession, event: RewardEvent) async throws -> [HangarPackage] {
        guard let session, session.id == account.id, session.accountKey == account.accountKey,
              !session.isReadOnly, session.authMode != .developerPreview,
              acceptedEventRewardsNotice(for: session) else { throw AccountOperationError.obsolete }
        return try await withOwnedAccountOperation(mutation: false) {
            let packages = try await self.hangarRepository.recentEventRewards(for: session, event: event)
            try self.requireCurrentAccountOperation()
            return packages
        }
    }

    func claimEventRewards(
        days: [Int], calendar: LuminaliaCalendar, account: UserSession, generation: UInt64,
        canContinue: @escaping @MainActor () -> Bool,
        update: @escaping @MainActor (RewardProgress) -> Void
    ) async throws {
        guard session?.id == account.id, session?.accountKey == account.accountKey,
              generation == accountContextGeneration, snapshot != nil else { throw AccountOperationError.obsolete }
        guard !account.isReadOnly, account.authMode != .developerPreview else { throw RewardError.session }
        guard acceptedEventRewardsNotice(for: account) else { throw RewardError.consent }
        guard calendar.event.isActive(at: .now) else { throw RewardError.inactive }
        try await withOwnedAccountOperation(mutation: true) {
            guard let owner = AccountOperationContext.owner else { throw AccountOperationError.obsolete }
            try await RewardBatch.run(days: days, event: calendar.event, canContinue: {
                canContinue() && self.accountContextGeneration == generation &&
                self.session?.id == account.id && self.session?.isReadOnly == false &&
                self.currentAccountOperationIsValid
            }, read: { try await calendar.read() }, submit: { day in
                self.accountOperations.willSubmit(owner, session: account)
                defer { self.accountOperations.finishedSubmission(owner, session: account) }
                let confirmed = try await calendar.redeem(day)
                try self.requireCurrentAccountOperation()
                self.accountOperations.receivedResponse(owner, session: account)
                self.rewardHistory.record(confirmed, for: account.accountKey, event: calendar.event)
                self.pendingRewardRefresh = (account.id, generation)
                return confirmed
            }, update: update)
        }
    }
}
