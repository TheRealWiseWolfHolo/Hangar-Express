import SwiftUI
import WebKit

struct EventRewardsView: View {
    let appModel: AppModel
    let session: UserSession
    @Environment(\.dismiss) private var dismiss
    @State private var accepted = false
    @State private var checked = false
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Group {
                if accepted {
                    List {
                        NavigationLink {
                            LuminaliaView(appModel: appModel, session: session, busy: $busy)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Luminalia 2956").font(.headline)
                                    Text("13 daily gifts · December 10–22, 2026")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "gift.fill").foregroundStyle(.green)
                            }.padding(.vertical, 10)
                        }.accessibilityIdentifier("rewards.luminalia")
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
}

private struct CalendarHost: UIViewRepresentable {
    let calendar: LuminaliaCalendar
    func makeUIView(context: Context) -> WKWebView { calendar.webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

private struct LuminaliaView: View {
    let appModel: AppModel
    let session: UserSession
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
    @State private var matches: [Int: HangarPackage] = [:]
    @State private var selectedDay: Int?
    @State private var loadedRequest: UUID?
    @State private var translations = HangarItemTranslationViewState()
    @AppStorage(AppLanguage.storageKey) private var language = AppLanguage.system.rawValue
    private var itemLanguage: String { HangarItemLanguage.resolved(forAppLanguageRawValue: language).rawValue }
    private var blocked: Bool { busy || issue != nil || appModel.requiresMutationReview || appModel.isRefreshing || phase != .active }

    var body: some View {
        List {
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
                    ForEach(1...13, id: \.self) { day in
                        row(day, calendar[day])
                    }
                }
            }
            if !busy {
                Button("Reload calendar") { reload = UUID() }
                Link("Open official calendar", destination: LuminaliaCalendar.url)
            }
        }
        .background {
            if let browser {
                CalendarHost(calendar: browser).id(ObjectIdentifier(browser))
                    .allowsHitTesting(false).accessibilityHidden(true).opacity(0.01)
            }
        }
        .navigationTitle("Luminalia 2956")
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
            Text(AppLocalizer.format("RSI account: %@\nGift days: %@\nAfter a successful claim, your Hangar will refresh when you close Event Rewards.",
                                     session.handle, selection.map(String.init).joined(separator: ", ")))
        }
        .task(id: reload) {
            guard loadedRequest != reload else { return }
            await load()
            if !Task.isCancelled { loadedRequest = reload }
        }
        .task(id: busy ? nil : calendar?.states) {
            guard let browser, let calendar, !busy else { return }
            for attempt in 0...1 {
                if attempt == 1 { try? await Task.sleep(for: .milliseconds(600)) }
                for day in 1...13 where calendar[day] == .redeemed {
                    guard !Task.isCancelled, !busy, self.browser === browser else { return }
                    if gifts[day]?.name != nil && gifts[day]?.artwork != nil { continue }
                    if let gift = await browser.gift(for: day), !Task.isCancelled, self.browser === browser {
                        gifts[day] = LuminaliaGift(name: gift.name ?? gifts[day]?.name,
                                                 image: gift.artwork?.absoluteString ?? gifts[day]?.artwork?.absoluteString)
                    }
                }
            }
        }
        .task(id: matches.isEmpty && gifts.isEmpty ? "" : itemLanguage) {
            guard !matches.isEmpty || !gifts.isEmpty else { return }
            #if HANGAR_BENCHMARKS
            if ProcessInfo.processInfo.environment["HANGAR_REWARDS_FIXTURE"] == "1" { return }
            #endif
            await translations.loadDictionary(for: itemLanguage, refreshGeneration: appModel.itemTranslationDictionaryRefreshGeneration)
        }
        .onChange(of: phase) { _, next in
            if next != .active { confirming = false; stopping = true }
        }
        .onDisappear {
            if selectedDay == nil { stopping = true; browser?.stop() }
        }
    }

    private func banner(_ data: RewardCalendar) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(AppLocalizer.format("%lld of 13 gifts claimed", data.count), systemImage: "gift.fill")
                .font(.title3.bold())
            ProgressView(value: Double(data.count), total: 13).tint(.mint)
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
        let package = state == .redeemed ? matches[day] : nil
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
                if day == 7 {
                    Text("RSI announced delivery with the next patch.").font(.caption).foregroundStyle(.secondary)
                }
                if state == .disabled {
                    Text(Date(timeIntervalSince1970: 1796918400 + Double(day - 1) * 86400), style: .date)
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
        if let package = matches[day] {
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
                    if day == 7 {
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
                guard !Task.isCancelled, let recent = try? await appModel.recentEventRewards(for: session),
                      !Task.isCancelled, selectedDay == day else { return }
                matches.merge(RewardBatch.uniquePackages(recent)) { saved, _ in saved }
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
        let fresh = LuminaliaCalendar()
        browser = fresh
        calendar = nil
        gifts = [:]
        matches = [:]
        issue = nil
        status = ""
        do {
            let data = try await fresh.load(session)
            try Task.checkCancellation()
            let packages = appModel.snapshot?.packages ?? []
            let saved = await Task.detached(priority: .utility) {
                RewardBatch.uniquePackages(packages)
            }.value
            try Task.checkCancellation()
            matches = saved
            calendar = data
        } catch {
            if !Task.isCancelled { issue = AppLocalizer.errorDescription(error) }
        }
    }

    private func start(_ days: [Int]) {
        guard let browser else { return }
        busy = true
        stopping = false
        completed = 0
        status = ""
        let generation = appModel.accountContextGeneration
        Task { @MainActor in
            defer { busy = false; claimingDay = nil }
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
