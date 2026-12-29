import SwiftUI
import WebKit

struct EventRewardsView: View {
    let appModel: AppModel
    let session: UserSession
    @Environment(\.dismiss) private var dismiss
    @State private var accepted = false
    @State private var checked = false
    @State private var events: [RewardEvent]?
    @State private var catalogUnavailable = false
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Group {
                if accepted {
                    calendarList
                        .task { if events == nil { await loadEvents() } }
                        .navigationDestination(for: RewardEvent.self) { event in
                            TimelineView(.explicit([Date.now, event.endsAt].sorted())) { context in
                                LuminaliaView(appModel: appModel, session: session, event: event,
                                              isPast: context.date >= event.endsAt, busy: $busy)
                            }
                        }
                } else {
                    Form {
                        Section {
                            Label("Before you claim", systemImage: "exclamationmark.shield")
                                .font(.headline)
                            Text("Hangar Express is independent of Cloud Imperium Games. This tool uses an embedded browser to click gift cards on your behalf. RSI restricts automation. Using this tool may put your account at risk.")
                            Text("Claim All clicks available gifts in order. Confirm the account and days first. If you claim any gifts, your Hangar refreshes once when you close Event Rewards.")
                            Link("RSI Terms of Service", destination: URL(string: "https://robertsspaceindustries.com/en/tos")!)
                        }
                        Section {
                            Button { checked.toggle() } label: {
                                HStack {
                                    Text("I understand and accept these risks.")
                                    Spacer()
                                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                        .accessibilityHidden(true)
                                }.contentShape(Rectangle())
                            }
                            .accessibilityAddTraits(checked ? .isSelected : [])
                            .accessibilityIdentifier("rewards.accept")
                            Button("Continue") {
                                appModel.acceptEventRewardsNotice(for: session)
                                accepted = appModel.acceptedEventRewardsNotice(for: session)
                            }.disabled(!checked)
                        } header: { Text(verbatim: session.handle) }
                    }
                }
            }
            .navigationTitle("Event Rewards")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(accepted ? AppLocalizer.string("Done") : AppLocalizer.string("Cancel")) { dismiss() }
                        .disabled(busy)
                }
            }
        }
        .interactiveDismissDisabled(busy)
        .onAppear { accepted = appModel.acceptedEventRewardsNotice(for: session) }
        .onChange(of: appModel.session?.id) { _, _ in dismiss() }
        .onChange(of: appModel.authenticationFlowID) { _, _ in dismiss() }
    }

    @ViewBuilder
    private var calendarList: some View {
        if let events {
            let boundaries = events.flatMap { [$0.firstGiftAt, $0.endsAt] }
            TimelineView(.explicit(([Date.now] + boundaries).sorted())) { context in
                let groups = RewardEventCatalog.sections(events, at: context.date)
                List {
                    if catalogUnavailable {
                        Text("Could not update events. Pull down to retry.")
                            .foregroundStyle(.secondary)
                    }
                    Section("Active Events") {
                        if groups.active.isEmpty {
                            Text("No active events.").foregroundStyle(.secondary)
                        }
                        ForEach(groups.active) { event in
                            eventRow(event, isPast: false)
                        }
                    }
                    Section("Past Events") {
                        if groups.past.isEmpty {
                            Text("No past events.").foregroundStyle(.secondary)
                        }
                        ForEach(groups.past) { event in
                            eventRow(event, isPast: true)
                        }
                    }
                }
                .refreshable { await loadEvents() }
            }
        } else {
            ProgressView("Loading reward calendars…")
        }
    }

    private func eventRow(_ event: RewardEvent, isPast: Bool) -> some View {
        NavigationLink(value: event) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(verbatim: event.displayTitle).font(.headline)
                        if isPast {
                            Text("View Only").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text(verbatim: schedule(event))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: isPast ? "clock.arrow.circlepath" : "gift.fill")
                    .foregroundStyle(isPast ? Color.secondary : .green)
            }.padding(.vertical, 10)
        }
        .accessibilityIdentifier("rewards." + event.id)
    }

    private func schedule(_ event: RewardEvent) -> String {
        let formatter = DateIntervalFormatter()
        formatter.locale = AppLocalizer.currentLocale
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        let dates = formatter.string(from: event.firstGiftAt, to: event.releaseDate(day: event.giftCount))
        if event.giftCount == 1 { return dates }
        return AppLocalizer.format("%lld daily gifts · %@", event.giftCount, dates)
    }

    private func loadEvents() async {
        let result = try? await RewardEventCatalog.load()
        guard !Task.isCancelled else { return }
        catalogUnavailable = result == nil
        events = result ?? events ?? [.luminalia]
    }
}

private struct CalendarHost: UIViewRepresentable {
    let calendar: LuminaliaCalendar
    func makeUIView(context: Context) -> WKWebView { calendar.webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

private struct LuminaliaView: View {
    let appModel: AppModel
    let session: UserSession
    let event: RewardEvent
    let isPast: Bool
    @Binding var busy: Bool
    @Environment(\.scenePhase) private var phase
    @State private var browser: LuminaliaCalendar?
    @State private var calendar: RewardCalendar?
    @State private var issue: String?
    @State private var selection: [Int] = []
    @State private var confirming = false
    @State private var isBatch = false
    @State private var claimingDay: Int?
    @State private var stopping = false
    @State private var status = ""
    @State private var completed = 0
    @State private var reload = UUID()
    @State private var gifts: [Int: LuminaliaGift] = [:]
    @State private var savedPackages: [Int: [HangarPackage]]?
    @State private var recentMatches: [Int: HangarPackage] = [:]
    @State private var selectedDay: Int?
    @State private var loadedRequest: UUID?
    @State private var translations = HangarItemTranslationViewState()
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.system.rawValue
    private var itemLanguage: String { HangarItemLanguage.resolved(forAppLanguageRawValue: language).rawValue }
    private var blocked: Bool { isPast || !event.isActive(at: .now) || busy || issue != nil || appModel.requiresMutationReview || appModel.isRefreshing || phase != .active }

    var body: some View {
        List {
            if isPast {
                savedGifts
            } else {
                activeContent
            }
        }
        .background {
            if let browser {
                CalendarHost(calendar: browser).id(ObjectIdentifier(browser))
                    .allowsHitTesting(false).accessibilityHidden(true).opacity(0.01)
            }
        }
        .navigationTitle(Text(verbatim: event.displayTitle))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(busy)
        .navigationDestination(item: $selectedDay) { day in
            giftDetail(day)
        }
        .alert("Confirm gift claim", isPresented: $confirming) {
            Button(AppLocalizer.format("Claim %lld gift(s)", selection.count)) {
                guard !blocked, !selection.isEmpty else { return }
                start(selection)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: event.displayTitle + "\n" + AppLocalizer.format("RSI account: %@\nGift days: %@\nAfter a successful claim, your Hangar will refresh when you close Event Rewards.",
                                     session.handle, selection.map(String.init).joined(separator: ", ")))
        }
        .task(id: appModel.snapshot?.sections.hangar.contentRevision) {
            let packages = appModel.snapshot?.packages ?? []
            let grouped = await Task.detached(priority: .utility) { [event] in
                RewardBatch.packagesByDay(packages, event: event)
            }.value
            guard !Task.isCancelled, appModel.session?.id == session.id else { return }
            savedPackages = grouped
        }
        .task(id: reload) {
            guard !isPast, loadedRequest != reload else { return }
            await load()
            if !Task.isCancelled { loadedRequest = reload }
        }
        .task(id: busy || isPast ? nil : calendar?.states) {
            guard !isPast, let browser, let calendar, !busy else { return }
            for attempt in 0...1 {
                if attempt == 1 { try? await Task.sleep(for: .milliseconds(600)) }
                for day in event.days where calendar[day] == .redeemed {
                    guard !Task.isCancelled, !busy, self.browser === browser else { return }
                    if gifts[day]?.name != nil && gifts[day]?.artwork != nil { continue }
                    if let gift = await browser.gift(for: day), !Task.isCancelled, self.browser === browser {
                        gifts[day] = LuminaliaGift(name: gift.name ?? gifts[day]?.name,
                                                 image: gift.artwork?.absoluteString ?? gifts[day]?.artwork?.absoluteString)
                    }
                }
            }
        }
        .task(id: savedPackages?.isEmpty != false && gifts.isEmpty ? "" : itemLanguage) {
            guard savedPackages?.isEmpty == false || !gifts.isEmpty else { return }
            #if HANGAR_BENCHMARKS
            if ProcessInfo.processInfo.environment["HANGAR_REWARDS_FIXTURE"] == "1" { return }
            #endif
            await translations.loadDictionary(for: itemLanguage, refreshGeneration: appModel.itemTranslationDictionaryRefreshGeneration)
        }
        .onChange(of: isPast) { _, ended in
            guard ended else { return }
            stopping = true
            confirming = false
            selectedDay = nil
            if !busy { browser?.stop(); browser = nil }
        }
        .onChange(of: phase) { _, next in
            if next != .active { confirming = false; stopping = true }
        }
        .onDisappear {
            if selectedDay == nil { stopping = true; browser?.stop() }
        }
    }

    @ViewBuilder
    private var activeContent: some View {
        if let calendar {
            banner(calendar)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        }
        if let issue {
            Text(issue).foregroundStyle(.secondary)
        } else if calendar == nil {
            ProgressView("Loading the RSI calendar…")
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        if appModel.requiresMutationReview {
            Text(AppLocalizer.errorDescription(AccountOperationError.reviewRequired))
        }
        if let calendar {
            Section("Daily gifts") {
                ForEach(event.days, id: \.self) { day in
                    row(day, calendar[day])
                }
            }
        }
        if calendar == nil { savedGifts }
        if !busy {
            Button("Reload calendar") { reload = UUID() }
            Link("Open official calendar", destination: event.url)
        }
    }

    // No browser or account actions are needed to inspect saved claims.
    @ViewBuilder
    private var savedGifts: some View {
        if let savedPackages {
            let recorded = appModel.rewardHistory.days(for: session.accountKey, event: event)
            let days = recorded.union(savedPackages.keys).sorted()
            if isPast || !days.isEmpty {
                Section {
                    if days.isEmpty {
                        Text("No saved claims for this event.").foregroundStyle(.secondary)
                    }
                    ForEach(days, id: \.self) { day in
                        let packages = savedPackages[day] ?? []
                        HStack(spacing: 12) {
                            if let url = packages.first?.packageThumbnailURL {
                                artwork(url).frame(width: 76, height: 76).accessibilityHidden(true)
                            } else {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(AppLocalizer.format("Day %lld", day)).font(.headline)
                                ForEach(packages) { package in
                                    giftName(package.title)
                                    ForEach(package.contents) { item in
                                        giftName(item.title).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                }
                                if packages.isEmpty, let name = gifts[day]?.name { giftName(name) }
                            }
                        }
                        .padding(.vertical, 5)
                        .accessibilityIdentifier("rewards.saved.\(day)")
                    }
                } header: {
                    Text("Saved claims")
                } footer: {
                    Text("Shows gifts found in this Hangar or confirmed by RSI on this device. Refresh your Hangar if a gift is missing.")
                }
            }
        } else if isPast {
            ProgressView()
        }
    }

    private func matchedPackage(_ day: Int) -> HangarPackage? {
        if let packages = savedPackages?[day] {
            return packages.count == 1 ? packages.first : nil
        }
        return recentMatches[day]
    }

    private func banner(_ data: RewardCalendar) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(AppLocalizer.format("%lld of %lld gifts claimed", data.count, event.giftCount), systemImage: "gift.fill")
                .font(.title3.bold())
            ProgressView(value: Double(data.count), total: Double(event.giftCount)).tint(.mint)
            if !status.isEmpty { Text(status).font(.subheadline) }
            if busy && isBatch {
                Button(stopping ? AppLocalizer.string("Stopping…") : AppLocalizer.string("Stop after this gift")) {
                    stopping = true
                }.disabled(stopping)
            } else {
                Button { confirm(data.available, batch: true) } label: {
                    Text(data.available.isEmpty ? AppLocalizer.string("No gifts available") :
                            AppLocalizer.format("Claim All (%lld)", data.available.count))
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                        .foregroundStyle(.black).background(.yellow, in: Capsule())
                }
                .disabled(blocked || data.available.isEmpty)
                .opacity(blocked || data.available.isEmpty ? 0.55 : 1)
            }
        }
        .buttonStyle(.plain).padding(20).foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(red: 0.04, green: 0.32, blue: 0.27), Color(red: 0.03, green: 0.15, blue: 0.19)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder
    private func artwork(_ url: URL?, size: CGFloat = 76) -> some View {
        #if HANGAR_BENCHMARKS
        if ProcessInfo.processInfo.environment["HANGAR_REWARDS_FIXTURE"] == "1" {
            if url?.path == "/i/fixture.webp" { Image("BrandMark").resizable().scaledToFit() }
        } else { remoteArtwork(url, size: size) }
        #else
        remoteArtwork(url, size: size)
        #endif
    }

    private func remoteArtwork(_ url: URL?, size: CGFloat) -> some View {
        CachedRemoteImage(url: url, targetSize: CGSize(width: size, height: size), maxRetryCount: 1) { phase in
            switch phase {
            case .success(let image): image.resizable().scaledToFit()
            case .empty: ProgressView()
            case .failure: Image(systemName: "gift.fill").foregroundStyle(.green)
            }
        }
    }

    private func row(_ day: Int, _ state: RewardState) -> some View {
        let gift = state == .redeemed ? gifts[day] : nil
        let package = state == .redeemed ? matchedPackage(day) : nil
        return HStack(spacing: 12) {
            if state == .redeemed {
                artwork(gift?.artwork ?? package?.packageThumbnailURL)
                    .frame(width: 76, height: 76)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
            } else {
                Image(systemName: state == .disabled ? "lock.fill" : "gift.fill")
                    .foregroundStyle(.secondary).frame(width: 30)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(AppLocalizer.format("Day %lld", day))
                    .font(state == .redeemed ? .subheadline : .headline)
                    .foregroundStyle(state == .redeemed ? Color.secondary : Color.primary)
                if let name = gift?.name ?? package?.title {
                    giftName(name)
                }
                if event.delayedDays.contains(day) {
                    Text("RSI announced delivery with the next patch.").font(.caption).foregroundStyle(.secondary)
                }
                if state == .disabled {
                    Text(event.releaseDate(day: day), style: .date)
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            switch state {
            case .enabled:
                if claimingDay == day {
                    ProgressView()
                } else {
                    Button("Claim") { confirm([day]) }.buttonStyle(.bordered).disabled(blocked)
                        .accessibilityIdentifier("rewards.claim.\(day)")
                }
            case .redeemed:
                Button(package == nil ? AppLocalizer.string("View details") : AppLocalizer.string("View in Hangar")) {
                    selectedDay = day
                }
                .buttonStyle(.borderless).disabled(busy)
                .accessibilityIdentifier("rewards.details.\(day)")
            case .disabled: Text("Locked").foregroundStyle(.secondary)
            case .loading: ProgressView()
            }
        }.padding(.vertical, 5)
    }

    @ViewBuilder
    private func giftName(_ name: String) -> some View {
        let localized = AppLocalizer.string(name)
        if localized != name {
            Text(verbatim: localized)
        } else {
            HangarTranslatedText(source: name, itemTranslator: translations.translator(for: itemLanguage))
        }
    }

    @ViewBuilder
    private func giftDetail(_ day: Int) -> some View {
        if let package = matchedPackage(day) {
            HangarPackageDetailView(appModel: appModel,
                packageGroup: GroupedHangarPackage(representative: package, packages: [package]),
                itemTranslator: translations.translator(for: itemLanguage),
                reloadToken: appModel.hangarFleetImageReloadToken)
        } else {
            ScrollView {
                VStack(spacing: 16) {
                    if let url = gifts[day]?.artwork {
                        artwork(url, size: 320).frame(maxWidth: 320, maxHeight: 320)
                    } else {
                        Image(systemName: "gift.fill").font(.largeTitle).foregroundStyle(.green)
                    }
                    if let name = gifts[day]?.name { giftName(name).font(.title2.bold()) }
                    Label("Claimed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    if event.delayedDays.contains(day) {
                        Text("RSI announced delivery with the next patch.").foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity).padding()
            }
            .navigationTitle(AppLocalizer.format("Day %lld", day))
            .navigationBarTitleDisplayMode(.inline)
            .task(id: day) {
                if gifts[day]?.name == nil || gifts[day]?.artwork == nil,
                   let gift = await browser?.gift(for: day), !Task.isCancelled {
                    gifts[day] = gift
                }
                guard !Task.isCancelled, let recent = try? await appModel.recentEventRewards(for: session, event: event),
                      !Task.isCancelled, selectedDay == day else { return }
                recentMatches.merge(RewardBatch.uniquePackages(recent, event: event)) { saved, _ in saved }
            }
        }
    }

    private func confirm(_ days: [Int], batch: Bool = false) {
        guard !blocked else { return }
        isBatch = batch
        selection = days
        confirming = true
    }

    private func load() async {
        browser?.stop()
        let fresh = LuminaliaCalendar(event: event)
        browser = fresh
        calendar = nil
        gifts = [:]
        recentMatches = [:]
        issue = nil
        status = ""
        do {
            let data = try await fresh.load(session)
            try Task.checkCancellation()
            guard appModel.session?.id == session.id, browser === fresh else { return }
            appModel.rewardHistory.record(data, for: session.accountKey, event: event)
            calendar = data
        } catch {
            if !Task.isCancelled { issue = AppLocalizer.errorDescription(error) }
        }
    }

    private func start(_ days: [Int]) {
        guard !blocked, let browser else { return }
        busy = true
        stopping = false
        completed = 0
        status = ""
        let generation = appModel.accountContextGeneration
        Task { @MainActor in
            defer {
                busy = false
                claimingDay = nil
                if !event.isActive(at: .now) { browser.stop(); self.browser = nil }
            }
            do {
                try await appModel.claimEventRewards(days: days, calendar: browser, account: session,
                    generation: generation, canContinue: { !stopping && phase == .active },
                    update: { progress in
                        switch progress {
                        case .checked(let current):
                            calendar = current
                        case .claiming(let day):
                            claimingDay = day
                            if isBatch { status = AppLocalizer.format("Claiming Day %lld…", day) }
                        case .claimed(let current):
                            calendar = current
                            claimingDay = nil
                            completed += 1
                        }
                    })
                status = isBatch ? AppLocalizer.format("%lld of %lld selected gifts claimed this time.", completed, days.count) : ""
            } catch {
                status = ""
                issue = AppLocalizer.errorDescription(error)
            }
        }
    }
}
