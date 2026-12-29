import Foundation
import Testing
import UIKit
import WebKit
@testable import Hanger_Express

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct EventRewardsTests {
    private func fixture(_ event: RewardEvent = .luminalia, expired: Bool = false) -> RewardEvent {
        let now = Date.now
        return RewardEvent(article: event.article, title: event.title, chineseTitle: event.chineseTitle,
                           firstGiftAt: now.addingTimeInterval(-32 * 86_400), giftCount: event.giftCount,
                           endsAt: now.addingTimeInterval(expired ? -3600 : 3600), delayedDays: event.delayedDays)
    }

    @Test func savedClaimsAreScopedToAccountAndEventAndSurviveDelayedDelivery() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = RewardHistory(defaults: defaults)
        let event = try #require(RewardEvent.decode(feed(futureCalendar)).first)
        let first = try RewardCalendar([.redeemed, .enabled], event: event)
        let second = try RewardCalendar([.disabled, .redeemed], event: event)
        history.record(first, for: "pilot", event: event)
        #expect(history.days(for: "pilot", event: event) == [1])
        #expect(history.days(for: "pilot", event: .luminalia).isEmpty)
        #expect(history.days(for: "other", event: event).isEmpty)
        history.record(second, for: "pilot", event: event)
        history.record(first, for: "other", event: event)
        #expect(RewardHistory(defaults: defaults).days(for: "pilot", event: event) == [1, 2])
        history.remove(account: "pilot")
        #expect(history.days(for: "pilot", event: event).isEmpty)
        #expect(history.days(for: "other", event: event) == [1])
        history.clear()
        #expect(history.days(for: "other", event: event).isEmpty)
    }

    @Test func pastEventRejectsEnabledCardsBeforeReadingOrSubmitting() async throws {
        let event = fixture(try #require(RewardEvent.decode(feed(futureCalendar)).first), expired: true)
        let calendar = LuminaliaCalendar(event: event)
        try attachToWindow(calendar)
        defer { calendar.stop(); calendar.webView.removeFromSuperview() }
        calendar.webView.loadHTMLString("""
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'">
        <rsi-store-component name="RewardsWidget">
        <main class="reward-card reward-card--cover reward-card--redeemed">1</main>
        <main class="reward-card reward-card--cover reward-card--enabled" onclick="document.title='clicked'">2</main>
        </rsi-store-component>
        """, baseURL: event.url)
        let state = try await calendar.waitForCalendar()
        #expect(state.available == [2])
        do {
            try await RewardBatch.run(days: [2], event: event, canContinue: { true }, read: {
                Issue.record("Past event read a live calendar")
                return state
            }, submit: { _ in
                Issue.record("Past event submitted a claim")
                return state
            }, update: { _ in })
            Issue.record("Past event accepted a batch")
        } catch RewardError.inactive {}
        do {
            _ = try await calendar.redeem(2)
            Issue.record("Past event accepted an individual claim")
        } catch RewardError.inactive {}
        #expect(calendar.webView.title != "clicked")
    }

    @Test func detailLookupOnlyLinksUniquePledgesForThisCalendar() {
        func package(_ id: Int, _ title: String) -> HangarPackage {
            .init(id: id, title: title, status: "Attributed", insurance: "", acquiredAt: .distantPast,
                  originalValueUSD: 0, currentValueUSD: 0, canGift: false, canReclaim: false,
                  canUpgrade: false, contents: [])
        }
        let gift = package(1, "Luminalia 2956 Day 05 - Gift")
        let matches = RewardBatch.uniquePackages([
            gift, package(2, "Luminalia 2955 Day 05"), package(3, "Luminalia 2956 Day 14"),
            package(4, "Luminalia 2956 Day 7"), package(5, "Luminalia 2956 Day 07"),
            package(6, "Luminalia Gift Box")
        ])
        #expect(matches == [5: gift])
    }

    @Test func giftsRejectUntrustedImageSources() {
        for image in ["https://example.invalid/i/image.webp", "https://robertsspaceindustries.com/account/",
                      "https://robertsspaceindustries.com/i/image.webp?token=private", "data:image/png,abc"] {
            #expect(LuminaliaGift(name: nil, image: image) == nil)
        }
        #expect(LuminaliaGift(name: "  Gift  ", image: nil)?.name == "Gift")
    }

    @Test func detailsReadOnlyRedeemedFacesAndVerifyPopupDay() async throws {
        let calendar = LuminaliaCalendar()
        await calendar.prepareResources()
        defer { calendar.stop() }
        let html = """
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'">
        <rsi-store-component name="RewardsWidget" id="widget-legacy"></rsi-store-component>
        <div id="store-portal-root"></div>
        <script>
        for (let i=1;i<=13;i++) {
            const group=document.createElement('div');
            group.className='flippable-zoom';
            group.innerHTML='<main class="reward-card reward-card--cover reward-card--'+(i===3?'enabled':'redeemed')+'"></main><main class="reward-card--secret reward-card--redeemed"><div class="reward-card__image-wrapper"><img src="https://robertsspaceindustries.com/i/'+i+'.webp"></div><span class="FloatingTooltip__trigger"><div class="WidgetTags__text">See details</div></span></main>';
            group.querySelector('main').onclick=()=>document.title+='CLAIM';
            group.querySelector('span').onclick=()=>{
                document.title+=String(i);
                const popup=document.getElementById('store-portal-root');
                popup.innerHTML='<div class="FloatingTooltip__popover"><div class="FloatingTooltip__title">Luminalia 2956 Day 1</div><div class="FloatingTooltip__description">Test Gift</div><button class="FloatingTooltip__closeCta">Got it</button></div>';
                popup.querySelector('button').onclick=()=>popup.replaceChildren();
            };
            document.querySelector('rsi-store-component').append(group);
        }
        </script>
        """
        calendar.webView.loadHTMLString(html, baseURL: RewardEvent.luminalia.url)
        _ = try await calendar.waitForCalendar()
        let first = await calendar.gift(for: 1)
        #expect(first?.name == "Test Gift")
        #expect(first?.artwork?.path == "/i/1.webp")
        let second = await calendar.gift(for: 2)
        #expect(second?.name == nil)
        #expect(second?.artwork?.path == "/i/2.webp")
        let hidden = await calendar.gift(for: 3)
        #expect(hidden == nil)
        let clicks = try await calendar.webView.evaluateJavaScript("document.title") as? String
        #expect(clicks == "12")
    }

    @Test func scopeAndConsent() throws {
        #expect(!FleetTool.eventRewards.requiresEarlyAccess)
        #expect(EventRewardsNotice.key(for: "a") != EventRewardsNotice.key(for: "b"))
        #expect(LuminaliaCalendar().allows(RewardEvent.luminalia.url))
        for url in ["https://robertsspaceindustries.com/en/account", "https://example.invalid/",
                    RewardEvent.luminalia.url.absoluteString + "?other=1"] {
            #expect(!LuminaliaCalendar().allows(URL(string: url)))
        }
        #expect(throws: RewardError.self) { try RewardCalendar([.enabled]) }
    }

    @Test func delayedDeliveryCannotBeAssignedToTheWrongDay() {
        #expect(RewardBatch.matchedDay(title: "Luminalia 2956 Day 07 - Gift") == 7)
        #expect(RewardBatch.matchedDay(title: "Luminalia 2956 Day 07 - Gift") != 8)
        #expect(RewardBatch.matchedDay(title: "Luminalia 2955 Day 7 - Gift") != 7)
        #expect(RewardBatch.matchedDay(title: "Luminalia Gift Box") != 7)
    }

    @Test func stopFinishesTheCurrentClaimAndSkipsTheRest() async throws {
        var state = try RewardCalendar(Array(repeating: .enabled, count: 13))
        var running = true
        var events: [String] = []
        try await RewardBatch.run(days: [5,6], event: fixture(), canContinue: { running }, read: { state }, submit: { day in
            events.append("click \(day)")
            running = false
            var states = state.states
            states[day-1] = .redeemed
            state = try RewardCalendar(states)
            return state
        }, update: { if case .claimed = $0 { events.append("claimed") } })
        #expect(events == ["click 5", "claimed"])
    }

    @Test func uncertainResponseDoesNotRetryOrAdvance() async throws {
        let state = try RewardCalendar(Array(repeating: .enabled, count: 13))
        var clicks: [Int] = []
        do {
            try await RewardBatch.run(days: [1,2], event: fixture(), canContinue: { true }, read: { state }, submit: {
                clicks.append($0)
                return state
            }, update: { _ in })
            Issue.record("Expected uncertain response")
        } catch RewardError.uncertain {}
        #expect(clicks == [1])
    }

    private func attachToWindow(_ calendar: LuminaliaCalendar) throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = try #require(scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first)
        calendar.webView.frame = window.bounds
        window.addSubview(calendar.webView)
    }

    @Test func disabledPlaceholderIsNotACompletedCalendar() async throws {
        let calendar = LuminaliaCalendar()
        try attachToWindow(calendar)
        defer { calendar.stop(); calendar.webView.removeFromSuperview() }
        let covers = String(repeating: "<main class='reward-card reward-card--cover reward-card--disabled'></main>", count: 13)
        let html = """
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'">
        <rsi-store-component name="RewardsWidget" id="widget-legacy">\(covers)</rsi-store-component>
        """
        _ = try #require(calendar.webView.loadHTMLString(html, baseURL: RewardEvent.luminalia.url))
        // The four seconds below measure placeholder handling, not cold WebKit startup.
        while calendar.webView.isLoading {
            try await Task.sleep(for: .milliseconds(50))
        }
        let disabled = try await calendar.webView.evaluateJavaScript(
            "document.querySelectorAll('main.reward-card--disabled').length"
        ) as? Int
        try #require(disabled == 13)
        do {
            _ = try await calendar.waitForCalendar(timeout: .seconds(4))
            Issue.record("All-disabled placeholders must not be shown as a final result")
        } catch RewardError.unavailable {}
        // Simulate a fresh account receiving the event data without a page reload.
        _ = try await calendar.webView.evaluateJavaScript("""
        document.querySelectorAll('main').forEach((card, i) => {
            if (i < 9) card.classList.replace('reward-card--disabled', 'reward-card--enabled');
        })
        """)
        let resolved = try await calendar.waitForCalendar()
        #expect(resolved.count == 0)
        #expect(resolved.available == Array(1...9))
        #expect(resolved[10] == .disabled)
    }

    @Test(arguments: [false, true])
    func offlineBrowserAndRealAccountCoordinator(refreshFails: Bool) async throws {
        let calendar = LuminaliaCalendar(event: fixture())
        try attachToWindow(calendar)
        defer { calendar.stop(); calendar.webView.removeFromSuperview() }
        // Local HTML only. Block all remote resources, including connections.
        let html = """
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'">
        <rsi-store-component name="RewardsWidget" id="widget-legacy"></rsi-store-component>
        <script>
        for (let n=1; n<=13; n++) {
          const card = document.createElement('main');
          const prefix = 'reward-card reward-card--cover reward-card--';
          card.className = prefix + (n<5?'redeemed':n<10?'enabled':'disabled');
          card.textContent = String(n);
          card.onclick = () => {
            document.title += String(n);
            card.className = prefix + 'loading';
            setTimeout(() => { card.className = prefix + 'redeemed'; }, 25);
          };
          document.querySelector('rsi-store-component').append(card);
        }
        </script>
        """
        calendar.webView.loadHTMLString(html, baseURL: RewardEvent.luminalia.url)
        let data = try await calendar.waitForCalendar()
        #expect(data.available == [5,6,7,8,9])
        let session = UserSession(handle: "Test", displayName: "Test", email: "test@example.invalid",
                                  authMode: .rsiNativeLogin, notes: "", credentials: nil, cookies: [], createdAt: .now)
        let snapshot = PreviewHangarRepository.sampleSnapshot
        let repository = FakeHangarRepository(snapshot: snapshot)
        let fixture = Hanger_ExpressTests()
        let model = AppModel(environment: fixture.makeTestAppEnvironment(
            sessionStore: FakeSessionStore(storedSnapshot: .init(activeSession: session, savedSessions: [session])),
            snapshotStore: FakeSnapshotStore(snapshot: snapshot), hangarRepository: repository))
        model.session = session
        model.loadState = .loaded(snapshot)
        #expect(!model.acceptedEventRewardsNotice(for: session))
        model.acceptEventRewardsNotice(for: session)
        #expect(model.acceptedEventRewardsNotice(for: session))
        var refreshes: [String] = []
        repository.hangarOverride = { _, saved in
            refreshes.append(calendar.webView.title ?? "")
            if refreshFails { throw URLError(.notConnectedToInternet) }
            return saved.updatingHangar(packages: saved.packages, fleet: saved.fleet)
        }
        defer { repository.hangarOverride = nil }
        await model.refreshAfterEventRewardsDismissal()
        #expect(refreshes.isEmpty)
        for days in [[5], [1,5,5,6,10]] {
            try await model.claimEventRewards(days: days, calendar: calendar, account: session,
                generation: model.accountContextGeneration, canContinue: { true }, update: { _ in })
            #expect(refreshes.isEmpty)
        }
        let after = try await calendar.read()
        #expect(after.count == 6)
        #expect(after[7] == .enabled)
        #expect(after[10] == .disabled)
        #expect(model.rewardHistory.days(for: session.accountKey, event: calendar.event) == Set(1...6))
        await model.refreshAfterEventRewardsDismissal()
        await model.refreshAfterEventRewardsDismissal()
        #expect(refreshes == ["56"])
        #expect((model.lastRefreshErrorMessage != nil) == refreshFails)
        #expect(!model.requiresMutationReview)
    }
}

extension EventRewardsTests {
    private var futureCalendar: String {
        #"{"article":"23101-Luminalia-2957","chineseTitle":"2957 光灯节","firstGiftAt":"2027-12-10T16:00:00Z","giftCount":2,"delayedDays":[2]}"#
    }

    private func feed(_ entries: String) -> Data {
        Data(#"{"schemaVersion":1,"events":[\#(entries)]}"#.utf8)
    }

    @Test func rewardSectionsMoveAtTheEndOfTheClaimWindow() throws {
        let entry = futureCalendar.dropLast() + #","endsAt":"2028-01-10T20:00:00Z"}"#
        let event = try #require(RewardEvent.decode(feed(String(entry))).first)
        let events: [RewardEvent] = [.luminalia, event]
        let before = RewardEventCatalog.sections(events, at: event.firstGiftAt.addingTimeInterval(-1))
        #expect(before.active.isEmpty && before.past == [.luminalia])
        let start = RewardEventCatalog.sections(events, at: event.firstGiftAt)
        #expect(start.active == [event] && start.past == [.luminalia])
        let lastGift = event.releaseDate(day: event.giftCount)
        #expect(RewardEventCatalog.sections(events, at: lastGift.addingTimeInterval(86_400)).active == [event])
        #expect(event.endsAt.ISO8601Format() == "2028-01-10T20:00:00Z")
        let end = RewardEventCatalog.sections(events, at: event.endsAt)
        #expect(end.active.isEmpty && end.past == [event, .luminalia])
        let invalid = String(entry).replacingOccurrences(of: "2028-01-10T20:00:00Z", with: lastGift.ISO8601Format())
        #expect(throws: ResourceLimitError.self) { try RewardEvent.decode(feed(invalid)) }
    }

    @Test func rewardSectionsSupportExistingCloudMetadata() throws {
        let original = #"{"article":"21461-Luminalia-2956","firstGiftAt":"2026-12-10T16:00:00Z","giftCount":13}"#
        let event = try #require(RewardEvent.decode(feed(original)).first)
        #expect(event.endsAt == RewardEvent.luminalia.endsAt)
        #expect(event.endsAt.ISO8601Format() == "2027-01-11T20:00:00Z")
        let other = try #require(RewardEvent.decode(feed(futureCalendar)).first)
        #expect(other.endsAt == other.releaseDate(day: other.giftCount).addingTimeInterval(86_400))
        let empty = RewardEventCatalog.sections([], at: event.firstGiftAt)
        #expect(empty.active.isEmpty && empty.past.isEmpty)
    }

    @Test func remoteCalendarMetadataAndEmptyList() async throws {
        let resources = TestResources()
        let base = try #require(URL(string: "https://example.invalid/catalog"))
        let body = feed(futureCalendar)
        let session = resources.session { request in
            let url = base.appendingPathComponent("event-rewards.json")
            #expect(request.url == url)
            #expect(request.httpMethod == "GET")
            #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
        }
        let events = try await RewardEventCatalog.load(from: base, session: session)
        let event = try #require(events.first)
        #expect(event.url.absoluteString == "https://robertsspaceindustries.com/en/comm-link/transmission/23101-Luminalia-2957")
        #expect(event.title == "Luminalia 2957" && event.chineseTitle == "2957 光灯节")
        #expect(event.delayedDays == [2])
        #expect(event.releaseDate(day: 2).ISO8601Format() == "2027-12-11T16:00:00Z")
        #expect(RewardBatch.matchedDay(title: "Luminalia 2957 Day 02 - Reward", event: event) == 2)
        #expect(RewardBatch.matchedDay(title: "Luminalia 2956 Day 02 - Reward", event: event) == nil)
        #expect(RewardBatch.matchedDay(title: "Luminalia 2957 Day 03", event: event) == nil)
        #expect(try RewardEvent.decode(feed("")).isEmpty)
    }

    @Test func remoteCalendarRejectsInvalidMetadata() {
        let entry = futureCalendar
        for value in ["https://example.invalid", "12345-../account", "12345-a?b", "12345-X#y", "1-%2f", "1-a\n"] {
            let data = feed(entry.replacingOccurrences(of: "23101-Luminalia-2957", with: value))
            #expect(throws: (any Error).self) { try RewardEvent.decode(data) }
        }
        for invalid in [entry + "," + entry, entry.replacingOccurrences(of: "Count\":2", with: "Count\":0"),
                        entry.replacingOccurrences(of: "Count\":2", with: "Count\":32"),
                        entry.replacingOccurrences(of: "[2]", with: "[3]"),
                        entry.replacingOccurrences(of: "2027-12-10", with: "bad-date")] {
            let data = feed(invalid)
            #expect(throws: (any Error).self) { try RewardEvent.decode(data) }
        }
        #expect(throws: (any Error).self) { try RewardEvent.decode(Data(#"{"schemaVersion":2,"events":[]}"#.utf8)) }
    }

    @Test func futureWidgetAcceptsNewIDAndRejectsAmbiguousOrReplacedCalendar() async throws {
        let event = fixture(try #require(RewardEvent.decode(feed(futureCalendar)).first))
        let calendar = LuminaliaCalendar(event: event)
        try attachToWindow(calendar)
        defer { calendar.stop(); calendar.webView.removeFromSuperview() }
        #expect(!calendar.allows(RewardEvent.luminalia.url))
        let html = """
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'">
        <rsi-store-component name="RewardsWidget" id="widget-new-id">
        <main class="reward-card reward-card--cover reward-card--disabled">1</main>
        <main class="reward-card reward-card--cover reward-card--enabled">2</main>
        </rsi-store-component>
        <script>document.querySelectorAll('main')[1].onclick=function(){
          document.title="clicked"; this.classList.replace('reward-card--enabled','reward-card--redeemed');
        }</script>
        """
        calendar.webView.loadHTMLString(html, baseURL: event.url)
        let state = try await calendar.waitForCalendar()
        #expect(state.available == [2])
        #expect(try await calendar.redeem(2).count == 1)
        await #expect(throws: RewardError.self) { try await calendar.redeem(3) }
        _ = try await calendar.webView.evaluateJavaScript("""
        const first=document.querySelector('rsi-store-component');
        first.after(first.cloneNode(true)); true
        """)
        await #expect(throws: RewardError.self) { try await calendar.read() }
        _ = try await calendar.webView.evaluateJavaScript("document.querySelector('rsi-store-component').remove()")
        await #expect(throws: RewardError.self) { try await calendar.read() }
    }
}
