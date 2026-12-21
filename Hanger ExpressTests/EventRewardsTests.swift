import Foundation
import Testing
import UIKit
import WebKit
@testable import Hanger_Express

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct EventRewardsTests {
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
        defer { calendar.stop() }
        let html = """
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'">
        <div id="widget-026c1c71-92d6-467b-a0cc-b666eebb5d72"></div>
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
            document.querySelector('div').append(group);
        }
        </script>
        """
        calendar.webView.loadHTMLString(html, baseURL: LuminaliaCalendar.url)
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
        #expect(LuminaliaCalendar.allows(LuminaliaCalendar.url))
        for url in ["https://robertsspaceindustries.com/en/account", "https://example.invalid/",
                    LuminaliaCalendar.url.absoluteString + "?other=1"] {
            #expect(!LuminaliaCalendar.allows(URL(string: url)))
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
        try await RewardBatch.run(days: [5,6], canContinue: { running }, read: { state }, submit: { day in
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
            try await RewardBatch.run(days: [1,2], canContinue: { true }, read: { state }, submit: {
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
        <div id="widget-026c1c71-92d6-467b-a0cc-b666eebb5d72">\(covers)</div>
        """
        _ = try #require(calendar.webView.loadHTMLString(html, baseURL: LuminaliaCalendar.url))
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
        let calendar = LuminaliaCalendar()
        try attachToWindow(calendar)
        defer { calendar.stop(); calendar.webView.removeFromSuperview() }
        // Local HTML only. Block all remote resources, including connections.
        let html = """
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'">
        <div id="widget-026c1c71-92d6-467b-a0cc-b666eebb5d72"></div>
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
          document.querySelector('div').append(card);
        }
        </script>
        """
        calendar.webView.loadHTMLString(html, baseURL: LuminaliaCalendar.url)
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
        await model.refreshAfterEventRewardsDismissal()
        await model.refreshAfterEventRewardsDismissal()
        #expect(refreshes == ["56"])
        #expect((model.lastRefreshErrorMessage != nil) == refreshFails)
        #expect(!model.requiresMutationReview)
    }
}
