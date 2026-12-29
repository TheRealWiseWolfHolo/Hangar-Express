import SwiftUI
import UIKit

private struct BuybackDetailRoute: Hashable {
    let group: GroupedBuybackPledge
    let accountGeneration: UInt64
}

struct BuybackView: View {
    let appModel: AppModel
    @AppStorage(AppLanguage.storageKey) private var appLanguageRawValue = AppLanguage.system.rawValue

    enum SearchFilter: CaseIterable, Identifiable {
        case standaloneShips
        case packages
        case upgrades
        case gears

        var id: Self { self }

        var title: String {
            switch self {
            case .standaloneShips:
                return AppLocalizer.string("Standalone ships")
            case .packages:
                return AppLocalizer.string("Packages")
            case .upgrades:
                return AppLocalizer.string("Upgrades")
            case .gears:
                return AppLocalizer.string("Gears")
            }
        }
    }

    let snapshot: HangarSnapshot

    @State private var searchText = ""
    @State private var inventorySearchIndex: InventorySearchIndex?
    @State private var queryCache = InventoryQueryCache<InventoryQuerySignature, [GroupedBuybackPledge]>()
    @State private var searchFilters: Set<SearchFilter> = []
    @State private var isSearchPresented = false
    @State private var detailPath: [BuybackDetailRoute] = []
    @State private var itemTranslationState = HangarItemTranslationViewState()
    @State private var translationService = OnDeviceHangarItemTranslationService.shared

    var body: some View {
        let currentItemTranslator = itemTranslator

        NavigationStack(path: $detailPath) {
            List {
                Section {
                    IMEAwareSearchRow(
                        text: $searchText,
                        isActive: $isSearchPresented,
                        prompt: AppLocalizer.string("Search buy-back titles and notes")
                    )
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if isSearchPresented {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(SearchFilter.allCases) { searchFilter in
                                    Button {
                                        toggle(searchFilter)
                                    } label: {
                                        Text(searchFilter.title)
                                            .font(.subheadline.weight(.medium))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .foregroundStyle(searchFilters.contains(searchFilter) ? Color.white : Color.accentColor)
                                            .background(
                                                Capsule(style: .continuous)
                                                    .fill(searchFilters.contains(searchFilter) ? Color.accentColor : Color.accentColor.opacity(0.12))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    } header: {
                        Text("Common Search Filters")
                    }
                }

                Section {
                    if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && activeSearchIndex == nil {
                        ProgressView("Preparing search...").frame(maxWidth: .infinity).padding()
                    } else if filteredItemGroups.isEmpty {
                        ContentUnavailableView(
                            emptyStateTitle,
                            systemImage: emptyStateSystemImage,
                            description: Text(emptyStateDescription)
                        )
                        .frame(maxWidth: .infinity)
                    } else {
                        ForEach(filteredItemGroups) { itemGroup in
                            NavigationLink(value: BuybackDetailRoute(group: itemGroup,
                                accountGeneration: appModel.accountContextGeneration)) {
                                BuybackGroupRow(
                                    itemGroup: itemGroup,
                                    itemTranslator: currentItemTranslator,
                                    reloadToken: appModel.buybackImageReloadToken
                                )
                            }
                            .accessibilityIdentifier("buyback.item")
                            .disabled(appModel.isRefreshing)
                            .contextMenu {
                                Button {
                                    DiagnosticPrivacy.copy(buybackDebugExport(for: itemGroup))
                                } label: {
                                    Label("Copy Raw Buy-Back Data", systemImage: "doc.on.doc")
                                }

                                ShareLink(
                                    item: buybackDebugExport(for: itemGroup),
                                    subject: Text("Buy-Back Debug Export"),
                                    message: Text("Raw Hangar Express buy-back data")
                                ) {
                                    Label("Share Raw Buy-Back Data", systemImage: "square.and.arrow.up")
                                }
                            }
                        }
                    }
                }
            }
            .inventoryPullToRefresh(snapshot.sections.buyback.refreshedAt, appModel: appModel, scope: .buyback)
            .id(appLanguageRawValue)
            .task(
                id: "\(hangarItemLanguageRawValue)-\(appModel.itemTranslationDictionaryRefreshGeneration)"
            ) {
                await loadItemTranslationDictionary()
            }
            .task(id: searchIndexKey) { await warmSearchIndex() }
            .onChange(of: appModel.accountContextGeneration) { _, _ in
                detailPath.removeAll()
            }
            .onChange(of: appModel.readyInventoryPresentation?.key) { _, key in
                if key != nil, let route = detailPath.last,
                   appModel.readyInventoryPresentation?.buybackByGroupID[route.group.id] == nil {
                    detailPath.removeAll()
                }
            }
            .onChange(of: isSearchPresented) { _, isPresented in
                guard !isPresented else {
                    return
                }

                searchFilters.removeAll()
            }
            .navigationTitle("Buy Back")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            await appModel.refresh(scope: .buyback)
                        }
                    } label: {
                        Text(appModel.isRefreshing(.buyback) ? LocalizedStringKey("Refreshing...") : LocalizedStringKey("Refresh"))
                    }
                    .disabled(appModel.isRefreshing)
                }
            }
            .navigationDestination(for: BuybackDetailRoute.self) { route in
                BuybackDetailView(appModel: appModel, route: route, itemTranslator: currentItemTranslator)
            }
        }
    }

    private var searchIndexKey: InventorySearchKey? {
        guard let presentation = appModel.readyInventoryPresentation else { return nil }
        let translator = itemTranslator
        return InventorySearchKey(presentation: presentation.key, language: translator.language.rawValue,
            dictionaryLocale: translator.dictionary?.locale, dictionaryVersion: translator.dictionary?.version,
            cacheGeneration: translationService.cacheGeneration, upgradedNames: false, section: .buyback)
    }
    private var activeSearchIndex: InventorySearchIndex? {
        inventorySearchIndex?.key == searchIndexKey ? inventorySearchIndex : nil
    }
    private func warmSearchIndex() async {
        guard let presentation = appModel.readyInventoryPresentation, let key = searchIndexKey else { return }
        do {
            let value = try await appModel.inventorySearchBuilder.index(presentation: presentation,
                context: translationService.searchContext(using: itemTranslator), key: key)
            guard !Task.isCancelled, key == searchIndexKey else { return }
            inventorySearchIndex = value
        } catch { }
    }
    private var filteredItemGroups: [GroupedBuybackPledge] {
        let presentation = appModel.readyInventoryPresentation
        let index = activeSearchIndex
        let query = InventorySearchQuery(searchText)
        var flags: InventoryFilterFlags = []
        for filter in searchFilters {
            switch filter {
            case .standaloneShips: flags.insert(.standalone)
            case .packages: flags.insert(.package)
            case .upgrades: flags.insert(.upgrade)
            case .gears: flags.insert(.gear)
            }
        }
        let signature = InventoryQuerySignature(presentation: presentation?.key, search: index?.key, query: query.value, requiredFlags: flags)
        return queryCache.result(for: signature) {
            PerformanceTrace.measure("BuybackSearch") {
                (presentation?.buyback ?? []).filter { group in
                    guard (presentation?.buybackFlags[group.id] ?? []).isSuperset(of: flags) else { return false }
                    return query.isEmpty || index?.buyback[group.id]?.contains(query) == true
                }
            }
        }
    }

    private var itemTranslator: HangarItemTranslator {
        itemTranslationState.translator(for: hangarItemLanguageRawValue)
    }

    private var hangarItemLanguageRawValue: String {
        HangarItemLanguage.resolved(
            forAppLanguageRawValue: appLanguageRawValue
        ).rawValue
    }

    private func loadItemTranslationDictionary() async {
        await itemTranslationState.loadDictionary(
            for: hangarItemLanguageRawValue,
            refreshGeneration: appModel.itemTranslationDictionaryRefreshGeneration
        )
    }

    private func toggle(_ searchFilter: SearchFilter) {
        if searchFilters.contains(searchFilter) {
            searchFilters.remove(searchFilter)
        } else {
            searchFilters.insert(searchFilter)
        }
    }

    private func buybackDebugExport(for itemGroup: GroupedBuybackPledge) -> String {
        let export = BuybackDebugExport(
            generatedAt: ISO8601DateFormatter().string(from: Date()),
            quantity: itemGroup.quantity,
            representativeComputedDisplay: .init(
                typeSummary: itemGroup.representative.buybackTypeSummary,
                dateSummary: itemGroup.dateSummary,
                metadataLine: itemGroup.metadataLine,
                validDateCount: itemGroup.validAddedDates.count,
                checkoutPledgeID: itemGroup.checkoutPledge.id,
                checkoutUsesUpgradeContext: itemGroup.checkoutPledge.isUpgrade && itemGroup.checkoutPledge.upgradeContext?.isValid == true
            ),
            representative: itemGroup.representative,
            pledges: itemGroup.pledges
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        guard let data = try? encoder.encode(export),
              let string = String(data: data, encoding: .utf8) else {
            return """
            {
              "error" : "Failed to encode buy-back debug export",
              "representativePledgeID" : \(itemGroup.representative.id),
              "quantity" : \(itemGroup.quantity)
            }
            """
        }

        return string
    }

    private var emptyStateTitle: String {
        if snapshot.buyback.isEmpty {
            return AppLocalizer.string("Buy Back Is Empty")
        }

        return AppLocalizer.string("No Matching Buy-Back Items")
    }

    private var emptyStateSystemImage: String {
        if snapshot.buyback.isEmpty {
            return "tray"
        }

        return "magnifyingglass"
    }

    private var emptyStateDescription: String {
        if snapshot.buyback.isEmpty {
            return AppLocalizer.string("This RSI account does not currently have any pledges in buy back.")
        }

        return AppLocalizer.string("Try a different search term or clear one of the active filters.")
    }
}

struct RSICheckoutContext: Identifiable, Hashable {
    let id = UUID()
    let itemTitle: String
    let accountID: UUID?
    let accountGeneration: UInt64
    let checkoutURL: URL
    let cookies: [SessionCookie]
    let navigationTitle: String
    let completionButtonTitle: String
    let automation: RSICheckoutAutomation?

    init(
        itemTitle: String,
        checkoutURL: URL,
        cookies: [SessionCookie],
        navigationTitle: String,
        accountID: UUID?, accountGeneration: UInt64,
        completionButtonTitle: String = "Finished Shopping",
        automation: RSICheckoutAutomation? = nil
    ) {
        self.itemTitle = itemTitle
        self.accountID = accountID
        self.accountGeneration = accountGeneration
        self.checkoutURL = checkoutURL
        self.cookies = cookies
        self.navigationTitle = navigationTitle
        self.completionButtonTitle = completionButtonTitle
        self.automation = automation
    }
}

struct RSICheckoutAutomation: Hashable {
    let storeCreditAmount: Decimal
}

private struct BuybackDetailView: View {
    let appModel: AppModel
    let route: BuybackDetailRoute
    let itemTranslator: HangarItemTranslator

    private enum LoadingState {
        case loading
        case loaded(BuybackPledgeDetails)
        case failed(needsSignIn: Bool)
    }

    @State private var state = LoadingState.loading
    @State private var loadAttempt = 0
    @State private var showsConfirmation = false
    @State private var confirmed = false
    @State private var isPreparingCheckout = false
    @State private var checkoutContext: RSICheckoutContext?
    @State private var buybackError: BuybackCheckoutError?

    private var pledge: BuybackPledge { route.group.checkoutPledge }
    private var isUpgrade: Bool { pledge.upgradeContext?.isValid == true || pledge.isUpgrade }
    private var upgradePath: ShipUpgradePath? { pledge.buybackUpgradePath }
    private var isCurrentAccount: Bool { route.accountGeneration == appModel.accountContextGeneration }
    private var canCheckOut: Bool {
        guard isCurrentAccount, pledge.id > 0, !appModel.isRefreshing, !isPreparingCheckout else { return false }
        switch state {
        case .loading: return false
        case .loaded: return true
        case .failed(let needsSignIn): return !needsSignIn
        }
    }

    var body: some View {
        List {
            Section {
                BuybackGroupRow(itemGroup: route.group, itemTranslator: itemTranslator,
                    reloadToken: appModel.buybackImageReloadToken)
            }
            if let upgradePath {
                Section("Upgrade") {
                    LabeledContent("From Ship") {
                        HangarTranslatedText(source: upgradePath.sourceShipName, itemTranslator: itemTranslator)
                    }
                    LabeledContent("To Ship") {
                        HangarTranslatedText(source: upgradePath.targetShipName, itemTranslator: itemTranslator)
                    }
                }
            }

            switch state {
            case .loading:
                ProgressView("Loading Buy Back details…")
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("buyback.details.loading")
            case .loaded(let details):
                detailSections(details)
            case .failed(let needsSignIn):
                if isUpgrade && !needsSignIn {
                    priceSection(nil)
                } else {
                    Section {
                        Text(needsSignIn ? LocalizedStringKey("Sign in to RSI again to load these details.")
                            : LocalizedStringKey("Buy Back details unavailable"))
                            .foregroundStyle(.secondary)
                        if !needsSignIn {
                            Button("Try Again") { loadAttempt += 1 }
                        }
                    }
                }
            }
        }
        .navigationTitle("Buy Back Details")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button {
                showsConfirmation = true
            } label: {
                Group {
                    if isPreparingCheckout {
                        ProgressView("Preparing buy-back checkout...")
                    } else {
                        Label("Continue to Checkout", systemImage: "cart")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!canCheckOut)
            .padding()
            .background(.bar)
        }
        .task(id: loadAttempt) { await loadDetails() }
        .task(id: isPreparingCheckout) {
            if isPreparingCheckout { await startCheckout() }
        }
        .sheet(isPresented: $showsConfirmation, onDismiss: {
            guard confirmed else { return }
            confirmed = false
            isPreparingCheckout = true
        }) {
            BuybackConfirmationSheet(
                itemTitle: itemTranslator.translated(pledge.title),
                onBack: { showsConfirmation = false },
                onOpenBrowser: {
                    confirmed = true
                    showsConfirmation = false
                }
            )
            .presentationDetents([.height(560)])
            .presentationDragIndicator(.visible)
        }
        .alert(item: $buybackError) { error in
            Alert(title: Text("Buy-back Checkout Failed"), message: Text(error.message),
                  dismissButton: .default(Text("OK")))
        }
        .sheet(item: $checkoutContext) { context in
            RSICheckoutBrowserView(
                context: context,
                onCancel: { finishCheckout(cookies: $0, context: context) },
                onFinished: { finishCheckout(cookies: $0, context: context) },
                onSucceeded: { cookies, _ in finishCheckout(cookies: cookies, context: context) }
            )
        }
    }

    private func priceSection(_ price: BuybackPledgeDetails.Price?, catalogEstimateUSD: Decimal? = nil) -> some View {
        Section {
            LabeledContent {
                if let price {
                    Text(price.amount, format: .currency(code: price.currencyCode).presentation(.isoCode))
                        .font(.body.weight(.semibold))
                } else {
                    Text("Price unavailable")
                }
            } label: {
                Text("Buy Back Price")
            }
            if let catalogEstimateUSD {
                LabeledContent {
                    Text(catalogEstimateUSD, format: .currency(code: "USD").presentation(.isoCode))
                } label: {
                    Text("Catalog estimate")
                }
                Text("Confirm the final price at RSI checkout.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if price == nil && isUpgrade {
                Button("Try Again") { loadAttempt += 1 }
            }
        }
    }

    @ViewBuilder
    private func detailSections(_ details: BuybackPledgeDetails) -> some View {
        priceSection(details.price, catalogEstimateUSD: details.catalogEstimateUSD)
        if !details.ships.isEmpty {
            Section("Ships") {
                ForEach(Array(details.ships.enumerated()), id: \.offset) { _, name in
                    HangarTranslatedText(source: name, itemTranslator: itemTranslator)
                }
            }
        }

        if !details.items.isEmpty {
            Section("Contents") {
                ForEach(Array(details.items.enumerated()), id: \.offset) { _, name in
                    HangarTranslatedText(source: name, itemTranslator: itemTranslator)
                }
            }
        } else if details.ships.isEmpty && upgradePath == nil {
            Section("Contents") {
                Text("RSI didn’t list the contents.")
                    .foregroundStyle(.secondary)
            }
        }

        if let description = details.description {
            Section("Pledge Description") {
                Text(description)
            }
        }
    }

    private func loadDetails() async {
        guard isCurrentAccount else { return }
        state = .loading
        do {
            let details = try await appModel.fetchBuybackDetails(for: pledge)
            guard !Task.isCancelled, isCurrentAccount else { return }
            state = .loaded(details)
        } catch {
            guard !Task.isCancelled, isCurrentAccount else { return }
            state = .failed(needsSignIn: (error as? LiveHangarRepositoryError)?.requiresReauthentication == true)
        }
    }

    private func startCheckout() async {
        defer { isPreparingCheckout = false }
        guard isCurrentAccount, !Task.isCancelled else { return }
        let accountID = appModel.session?.id
        let generation = appModel.accountContextGeneration
        do {
            let preparation = try await appModel.prepareBuybackCheckout(for: pledge)
            guard !Task.isCancelled, accountID == appModel.session?.id,
                  generation == appModel.accountContextGeneration else { return }
            let cookies = RSISessionCookieSet.merging(
                savedCookies: appModel.session?.cookies ?? [],
                refreshedCookies: preparation.updatedCookies
            )
            checkoutContext = RSICheckoutContext(
                itemTitle: pledge.title, checkoutURL: preparation.checkoutURL, cookies: cookies,
                navigationTitle: "Buy-back Checkout", accountID: accountID, accountGeneration: generation
            )
        } catch {
            guard !Task.isCancelled, accountID == appModel.session?.id,
                  generation == appModel.accountContextGeneration else { return }
            buybackError = BuybackCheckoutError(message: AppLocalizer.errorDescription(error))
        }
    }

    private func finishCheckout(cookies: [SessionCookie], context: RSICheckoutContext) {
        checkoutContext = nil
        Task {
            guard let accountID = context.accountID, accountID == appModel.session?.id,
                  context.accountGeneration == appModel.accountContextGeneration else { return }
            await appModel.persistBrowserCookies(cookies, for: accountID, generation: context.accountGeneration)
            guard accountID == appModel.session?.id, context.accountGeneration == appModel.accountContextGeneration else { return }
            await appModel.refresh(scope: .full)
        }
    }
}

private struct BuybackCheckoutError: Identifiable {
    let id = UUID()
    let message: String
}

private struct BuybackConfirmationSheet: View {
    let itemTitle: String
    let onBack: () -> Void
    let onOpenBrowser: () -> Void

    private let supportedPaymentMethods = [
        "Built-in Card Payment",
        "Apple Pay",
        "Alipay",
        "WeChat Pay"
    ]

    private let unsupportedPaymentMethods = [
        "Paypal",
        "Gpay",
        "Amazon Wallet"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)

                Text(AppLocalizer.string("Only one buy-back item can be checked out at a time."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 12) {
                PaymentMethodSection(
                    title: AppLocalizer.string("Supported payment methods"),
                    systemImage: "checkmark.circle.fill",
                    tint: .green,
                    methods: supportedPaymentMethods
                )

                PaymentMethodSection(
                    title: AppLocalizer.string("Unsupported payment methods"),
                    systemImage: "xmark.circle.fill",
                    tint: .red,
                    methods: unsupportedPaymentMethods
                )
            }

            Spacer(minLength: 0)

            HStack(spacing: 12) {
                Button(role: .cancel) {
                    onBack()
                } label: {
                    Text(AppLocalizer.string("Back"))
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .frame(maxWidth: .infinity)

                Button {
                    onOpenBrowser()
                } label: {
                    Text(AppLocalizer.string("Open Browser"))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 42)
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var title: String {
        let trimmedTitle = itemTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            return AppLocalizer.string("Do you want to buyback this item?")
        }

        return AppLocalizer.format("Do you want to buyback %@?", trimmedTitle)
    }
}

private struct PaymentMethodSection: View {
    let title: String
    let systemImage: String
    let tint: Color
    let methods: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundStyle(tint)

            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(methods, id: \.self) { method in
                    Text(AppLocalizer.string(method))
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(.primary)
                        .background(
                            Capsule(style: .continuous)
                                .fill(tint.opacity(0.12))
                        )
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
        )
    }

    private var columns: [GridItem] {
        [
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8)
        ]
    }
}

private extension GroupedBuybackPledge {
    var checkoutPledge: BuybackPledge {
        pledges.first { $0.isUpgrade && $0.upgradeContext?.isValid == true } ?? representative
    }

    var validAddedDates: [Date] {
        pledges
            .map(\.addedToBuybackAt)
            .filter { $0 > BuybackPledge.unknownAddedToBuybackDate }
    }

    var metadataLine: String {
        if let notes = representative.displayedNotes {
            return "\(dateSummary) • \(notes)"
        }

        return dateSummary
    }

    var dateSummary: String {
        guard let earliestDate = validAddedDates.min(),
              let latestDate = validAddedDates.max() else {
            return AppLocalizer.string("Date unavailable")
        }

        if Calendar.current.isDate(earliestDate, inSameDayAs: latestDate) {
            return AppLocalizer.displayDate(latestDate)
        }

        return "\(AppLocalizer.displayDate(earliestDate)) – \(AppLocalizer.displayDate(latestDate))"
    }
}

private extension BuybackPledge {
    var buybackTypeSummary: String {
        if isUpgrade {
            return AppLocalizer.string("Upgrade")
        }

        if isPackage {
            return AppLocalizer.string("Package")
        }

        if isGear {
            return AppLocalizer.string("Gear")
        }

        if isSkin {
            return AppLocalizer.string("Skin")
        }

        if isStandaloneShip {
            return AppLocalizer.string("Standalone ship")
        }

        return AppLocalizer.string("Buy-back item")
    }
}

private struct BuybackDebugExport: Codable {
    struct RepresentativeComputedDisplay: Codable {
        let typeSummary: String
        let dateSummary: String
        let metadataLine: String
        let validDateCount: Int
        let checkoutPledgeID: Int
        let checkoutUsesUpgradeContext: Bool
    }

    let generatedAt: String
    let quantity: Int
    let representativeComputedDisplay: RepresentativeComputedDisplay
    let representative: BuybackPledge
    let pledges: [BuybackPledge]
}

private struct BuybackGroupRow: View {
    let itemGroup: GroupedBuybackPledge
    let itemTranslator: HangarItemTranslator
    let reloadToken: UUID?

    private var item: BuybackPledge {
        itemGroup.representative
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RemoteThumbnailView(
                url: item.imageURL,
                reloadToken: reloadToken,
                fallbackSystemImage: fallbackSystemImage,
                size: 72
            )

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    HangarTranslatedText(
                        source: item.title,
                        itemTranslator: itemTranslator
                    )
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if itemGroup.quantity > 1 {
                        Text("x\(itemGroup.quantity)")
                            .font(.caption.weight(.semibold))
                            .fixedSize()
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.accentColor.opacity(0.14))
                            )
                    }
                }

                Text(typeSummary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Text(metadataLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
    }

    private var typeSummary: String {
        item.buybackTypeSummary
    }

    private var metadataLine: String {
        itemGroup.metadataLine
    }

    private var dateSummary: String {
        itemGroup.dateSummary
    }

    private var fallbackSystemImage: String {
        if item.isUpgrade {
            return "arrow.triangle.swap"
        }

        if item.isPackage {
            return "shippingbox.fill"
        }

        if item.isGear {
            return "wrench.and.screwdriver.fill"
        }

        if item.isSkin {
            return "paintpalette.fill"
        }

        return "airplane"
    }
}
