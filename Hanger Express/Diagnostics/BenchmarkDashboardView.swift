#if DEBUG || HANGAR_BENCHMARKS
import SwiftUI

/// An explicit launch environment selects this offline fixture screen. It is
/// absent from normal Release builds and never bootstraps the signed-in account.
struct BenchmarkDashboardView: View {
    static var requestedSize: Int? {
        guard let raw = ProcessInfo.processInfo.environment["HANGAR_BENCHMARK_UI_SIZE"],
              let count = Int(raw), BenchmarkInventory.sizes.contains(count) else { return nil }
        return count
    }

    // SwiftUI may reconstruct this view while the current model is still alive.
    // Reset the isolated suite once per launch, never during a consent flow.
    private static let launchDefaults: UserDefaults = {
        let defaults = UserDefaults(suiteName: "HangarExpress.OfflineBenchmark")!
        let sortRelaunch = ProcessInfo.processInfo.environment["HANGAR_FLEET_SORT_RELAUNCH"]
            ?? ProcessInfo.processInfo.environment["HANGAR_PLEDGE_SORT_RELAUNCH"]
        if sortRelaunch != nil {
            // The simulator can keep the menu presentation animation active during XCTest taps.
            UIView.setAnimationsEnabled(false)
        }
        if sortRelaunch != "1" {
            defaults.removePersistentDomain(forName: "HangarExpress.OfflineBenchmark")
        }
        return defaults
    }()

    @State private var appModel: AppModel
    @State private var authenticationPreview: AuthenticationFlowView?
    @State private var wbccuRefreshFixture = WBCCURefreshBenchmark()
    private let snapshot: HangarSnapshot
    private let defaults: UserDefaults

    init(count: Int) {
        let workload = BenchmarkInventory.make(pledgeCount: count)
        let profileFixture = ProcessInfo.processInfo.environment["HANGAR_PROFILE_HANDLE_UI_FIXTURE"] == "1"
        var base = workload.snapshot
        #if HANGAR_BENCHMARKS
        if ProcessInfo.processInfo.environment["HANGAR_REWARDS_FIXTURE"] == "1", let first = base.packages.first {
            let gift = HangarPackage(id: first.id, title: "Winter 2955 Day 02 - Snow Globe", status: "Attributed",
                                     insurance: "", acquiredAt: .now, originalValueUSD: 0, currentValueUSD: 0,
                                     canGift: false, canReclaim: false, canUpgrade: false, contents: [])
            base = base.updatingHangar(packages: [gift] + base.packages.dropFirst(), fleet: base.fleet)
        }
        #endif
        snapshot = profileFixture ? base.updatingAccount(accountHandle: "PublicPilot", accountDisplayName: "Sample Pilot",
            avatarURL: base.avatarURL, primaryOrganization: AccountOrganization(name: "Explorer's Club", rank: nil),
            didRefreshPrimaryOrganization: true, storeCreditUSD: base.storeCreditUSD,
            totalSpendUSD: base.totalSpendUSD, referralStats: base.referralStats) : base
        defaults = Self.launchDefaults
        let usesChinese = (ProcessInfo.processInfo.environment["HANGAR_CCU_UI_FIXTURE"] == "1"
            && ProcessInfo.processInfo.environment["HANGAR_CCU_UI_CHINESE"] == "1")
            || ProcessInfo.processInfo.environment["HANGAR_TRANSLATION_MODEL_UI_FIXTURE"] != nil
            || ProcessInfo.processInfo.environment["HANGAR_UI_CHINESE"] == "1"
        let language: AppLanguage = usesChinese ? .simplifiedChinese : .english
        defaults.set(language.rawValue, forKey: AppLanguage.storageKey)
        if ProcessInfo.processInfo.environment["HANGAR_TRANSLATION_MODEL_UI_FIXTURE"] != nil {
            defaults.set(HangarItemTranslationMissMode.onDevice.rawValue, forKey: HangarItemTranslationMissMode.storageKey)
        }
        AppLocalizer.updateCurrentLanguage(rawValue: language.rawValue)
        defaults.set("never", forKey: SyncPreferences.inventoryAutoRefreshIntervalKey)
        if ProcessInfo.processInfo.environment["HANGAR_UI_CHINESE"] == "1" {
            defaults.set(true, forKey: DisplayPreferences.hangarBulkSelectionKey)
        }
        #if HANGAR_BENCHMARKS
        if ProcessInfo.processInfo.environment["HANGAR_PRIVACY_UI_FIXTURE"] == "1" {
            if ProcessInfo.processInfo.environment["HANGAR_PRIVACY_LOCKED_LAUNCH"] == "1" {
                defaults.set(true, forKey: AppPrivacySettings.enabledKey)
            }
            if let raw = ProcessInfo.processInfo.environment["HANGAR_PRIVACY_SHIP"],
               let ship = UnlockAnimationShip(rawValue: raw) {
                defaults.set(ship.rawValue, forKey: AppPrivacySettings.unlockShipKey)
            }
        }
        #endif
        if ReferralRewardsBenchmark.enabled,
           ProcessInfo.processInfo.environment["HANGAR_REFERRAL_STANDARD_ACCESS"] != "1" {
            defaults.set(true, forKey: ProSubscriptionConfiguration.isProDefaultsKey)
        }
        let preview = AppEnvironment.preview
        let environment = AppEnvironment(
            sessionStore: preview.sessionStore, snapshotStore: preview.snapshotStore,
            imageCache: preview.imageCache, hangarRepository: preview.hangarRepository,
            sensitiveActionAuthorizer: preview.sensitiveActionAuthorizer,
            authService: preview.authService, recaptchaBroker: preview.recaptchaBroker,
            authIPRegionChecker: preview.authIPRegionChecker,
            authDiagnostics: preview.authDiagnostics, refreshDiagnostics: preview.refreshDiagnostics,
            subscriptionStore: SubscriptionStore(userDefaults: defaults, storeKitEnabled: false),
            userDefaults: defaults,
            responseCache: URLCache(memoryCapacity: 0, diskCapacity: 0),
            shipCatalogStore: HostedShipCatalogStore(), shipDetailCatalogStore: HostedShipDetailCatalogStore()
        )
        let model = AppModel(environment: environment)
        model.session = profileFixture
            ? workload.session.updatingProfile(handle: "PublicPilot", displayName: "pilot@example.invalid", avatarURL: nil)
            : workload.session
        if ProcessInfo.processInfo.environment["HANGAR_UI_CHINESE"] == "1" {
            model.session = UserSession(id: workload.session.id, handle: workload.session.handle,
                displayName: workload.session.displayName, email: workload.session.email,
                authMode: .developerPreview, notes: "Offline localization fixture",
                credentials: .init(loginIdentifier: "pilot@example.invalid", password: "offline-fixture"),
                cookies: [], createdAt: workload.session.createdAt)
        }
        #if HANGAR_BENCHMARKS
        if ProcessInfo.processInfo.environment["HANGAR_REWARDS_FIXTURE"] == "1" {
            model.session = UserSession(id: workload.session.id, handle: "OfflinePilot",
                displayName: "OfflinePilot", email: "pilot@example.invalid", authMode: .rsiNativeLogin,
                notes: "Offline rewards fixture", credentials: nil, cookies: [], createdAt: .now)
        }
        #endif
        model.savedSessions = [workload.session]
        model.loadState = .loaded(snapshot)
        _appModel = State(initialValue: model)
        // Construct this preview outside body observation. The sign-in view's
        // state initializer consumes a pending draft from its model.
        _authenticationPreview = State(initialValue:
            ProcessInfo.processInfo.environment["HANGAR_UI_COPY_AUTH"] == "1"
                ? AuthenticationFlowView(appModel: model) : nil)
    }

    var body: some View {
        AppPrivacyContainer(settings: appModel.privacySettings) {
            reviewedContent
                .keyboardDismissToolbar()
                .accessibilityIdentifier("OfflineBenchmark-\(snapshot.packages.count)")
                .defaultAppStorage(defaults)
                .environment(\.locale, AppLanguage.resolved(from: defaults.string(forKey: AppLanguage.storageKey) ?? "english").locale)
                .preferredColorScheme(ProcessInfo.processInfo.environment["HANGAR_BENCHMARK_LIGHT_MODE"] == "1" ? .light : .dark)
        }
    }
    @ViewBuilder
    private var reviewedContent: some View {
        if let authenticationPreview {
            authenticationPreview
        } else if ProcessInfo.processInfo.environment["HANGAR_FLEET_SORT_RELAUNCH"] != nil {
            FleetView(appModel: appModel, snapshot: snapshot)
        } else if ProcessInfo.processInfo.environment["HANGAR_WBCCU_REFRESH_FIXTURE"] != nil {
            WBCCUDealsView(appModel: appModel, reloadToken: nil, catalogLoader: { [fixture = wbccuRefreshFixture] force in
                try await fixture.catalog(forceRefresh: force)
            })
        } else if ProcessInfo.processInfo.environment["HANGAR_PRIVACY_TRANSLATION_FIXTURE"] == "1" {
            PrivacyTranslationBenchmarkView()
        } else if ProcessInfo.processInfo.environment["HANGAR_UI_COPY_TRANSLATION"] == "1" {
            ItemTranslationMethodChooserView(prompt: .init(language: .simplifiedChinese,
                currentMode: .onDevice, reason: .appUpdate), onSelect: { _ in })
        } else {
            DashboardTabView(appModel: appModel, snapshot: appModel.snapshot ?? snapshot)
        }
    }

}

private actor WBCCURefreshBenchmark {
    private var requests = 0

    func catalog(forceRefresh: Bool) async throws -> RSIShipCatalog {
        requests += 1
        let scenario = ProcessInfo.processInfo.environment["HANGAR_WBCCU_REFRESH_FIXTURE"] ?? "empty"
        if requests == 1 && scenario == "failed" { throw URLError(.notConnectedToInternet) }
        if requests == 2 && scenario == "cancelled" { throw CancellationError() }
        if requests == 2 && scenario == "url-cancelled" { throw URLError(.cancelled) }
        let offers: [RSIShipCatalog.StoreUpgradeOffer]
        if requests == 1 && scenario == "empty" {
            offers = []
        } else {
            let title = requests == 1 ? "Initial Fighter" : "Refreshed Fighter \(requests)"
            offers = [.init(id: "refresh-fixture", skuID: 9001, title: "Warbond Edition", targetShipID: nil,
                targetShipName: title, targetShipMSRPUSD: 110, priceUSD: 95, savingsUSD: 15,
                available: true, unlimitedStock: true, availableStock: nil)]
        }
        return RSIShipCatalog(ships: [], storeUpgradeOffers: offers,
                              generatedAt: Date(timeIntervalSince1970: Double(requests) * 3600))
    }
}

private struct PrivacyTranslationBenchmarkView: View {
    @Environment(\.appPrivacyScene) private var scene
    @State private var dictionary: HangarItemTranslationDictionary?

    var body: some View {
        VStack(alignment: .leading) {
            Spacer()
            HangarTranslatedText(source: "Test fighter", itemTranslator: .init(language: .simplifiedChinese, dictionary: dictionary),
                                 allowsOnDeviceTranslation: false)
                .font(.title.bold())
            Button("Translate again") { installTranslation("最新舰船", version: 2) }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 90)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color(white: 0.12))
        .onChange(of: scene?.isUnlockTransitionInProgress) { _, inProgress in
            guard inProgress == true else { return }
            installTranslation("测试舰船", version: 1)
        }
    }

    private func installTranslation(_ text: String, version: Int) {
        dictionary = try? HangarItemTranslationDictionary(locale: "zh-Hans", version: version, generatedAt: nil,
            entries: [.init(source: "Test fighter", translation: text, kind: "ship", aliases: [])])
    }
}
#endif
