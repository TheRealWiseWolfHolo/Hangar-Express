import WebKit

enum RewardError: LocalizedError {
    case calendar, session, uncertain, consent, unavailable, inactive
    nonisolated var errorDescription: String? {
        switch self {
        case .inactive: AppLocalizer.string("This event is not active.")
        case .unavailable: AppLocalizer.string("RSI has not confirmed gift availability. Reload the calendar or check your sign-in on the official page.")
        case .consent: AppLocalizer.string("Reopen Event Rewards and accept the notice before claiming.")
        case .calendar: AppLocalizer.string("Could not verify the RSI calendar. Reload it or check the official page.")
        case .session: AppLocalizer.string("Sign in to RSI again to use Event Rewards.")
        case .uncertain: AppLocalizer.string("RSI did not confirm the claim. Check the calendar and review your account before retrying.")
        }
    }
}

nonisolated enum RewardState: String, Codable {
    case enabled, redeemed, disabled, loading
}

nonisolated struct RewardCalendar: Equatable {
    let states: [RewardState]
    init(_ states: [RewardState], event: RewardEvent = .luminalia) throws {
        guard states.count == event.giftCount else { throw RewardError.calendar }
        self.states = states
    }
    subscript(day: Int) -> RewardState { states[day - 1] }
    var available: [Int] { (1...states.count).filter { self[$0] == .enabled } }
    // The widget can render all disabled covers before resolving the account.
    // A new account may legitimately have zero redeemed cards.
    var hasResolvedGifts: Bool { states.contains(.enabled) || states.contains(.redeemed) }
    var count: Int { states.filter { $0 == .redeemed }.count }
}

/// Each instance owns one ephemeral document. The isolated world returns
/// calendar states and public details for redeemed cards. It never receives credentials or page-supplied scripts.
@MainActor
final class LuminaliaCalendar: NSObject, WKNavigationDelegate {
    let event: RewardEvent
    let webView: WKWebView
    private var failed = false
    private var committed = false
    private let world = WKContentWorld.world(name: "LuminaliaCalendar")
    private let document = UUID().uuidString

    init(event: RewardEvent = .luminalia) {
        self.event = event
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
    }

    func allows(_ url: URL?) -> Bool {
        url == event.url && RSISecurityPolicy.isTrustedOrigin(url)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let frame = action.targetFrame else { decisionHandler(.cancel); return }
        if frame.isMainFrame && (committed || !allows(action.request.url)) {
            failed = true
            decisionHandler(.cancel)
        } else { decisionHandler(.allow) }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { committed = true }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed = true }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed = true }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { failed = true }

    func stop() {
        failed = true
        webView.stopLoading()
    }

    func load(_ session: UserSession) async throws -> RewardCalendar {
        guard event.isActive(at: .now) else { throw RewardError.inactive }
        guard !session.isReadOnly, session.authMode != .developerPreview else { throw RewardError.session }
        #if HANGAR_BENCHMARKS
        if ProcessInfo.processInfo.environment["HANGAR_REWARDS_FIXTURE"] == "1" {
            guard session.cookies.isEmpty, session.notes == "Offline rewards fixture" else { throw RewardError.session }
            webView.loadHTMLString("""
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'">
            <rsi-store-component name="RewardsWidget"></rsi-store-component>
            <script>
            for(let n=1;n<=13;n++){
                const card=document.createElement('main');
                const base='reward-card reward-card--cover reward-card--';
                card.className=base+'disabled';
                const group=document.createElement('div');
                group.className='flippable-zoom';
                group.append(card);
                document.querySelector('rsi-store-component').append(group);
                function reveal(){
                    card.className=base+'redeemed';
                    const face=document.createElement('main');
                    face.className='reward-card--secret reward-card--redeemed';
                    face.innerHTML='<div class="reward-card__image-wrapper"><img src="https://robertsspaceindustries.com/i/fixture.webp"></div><span class="FloatingTooltip__trigger"><div class="WidgetTags__text">See details</div></span>';
                    group.append(face);
                    face.querySelector('span').onclick=()=>{
                        const names=['Aurora Mk II Deck the Hull and IceBreak Paints',"Kastak Arms Coda 'Piconalia' Pistol",'Pop-Up Pico Luminalia Card','Defender Deck the Hull and IceBreak Paints','Luminalia Gift Box'];
                        const tip=document.createElement('div');
                        tip.id='store-portal-root';
                        tip.innerHTML='<div class="FloatingTooltip__popover"><div class="FloatingTooltip__title">Luminalia 2956 Day '+n+'</div><div class="FloatingTooltip__description">'+(names[n-1] || '光灯节礼物')+'</div><button class="FloatingTooltip__closeCta">Got it</button></div>';
                        tip.querySelector('button').onclick=()=>tip.remove();
                        document.body.append(tip);
                    };
                }
                setTimeout(()=>{if(n<=4) reveal(); else if(n<=9) card.className=base+'enabled'},1200);
                card.textContent=String(n);
                card.onclick=reveal;
            }
            </script>
            """, baseURL: event.url)
            return try await waitForCalendar()
        }
        #endif
        let prepared = await RSIAuthenticatedWebSession.prepare(cookies: session.cookies, in: webView)
        try Task.checkCancellation()
        guard !failed, prepared.cookies.contains(where: {
            $0.name.lowercased() == "rsi-token" && !$0.value.isEmpty &&
            RSISecurityPolicy.cookie(SessionCookie($0), appliesTo: event.url)
        }) else { throw RewardError.session }
        await prepareResources()
        try Task.checkCancellation()
        guard !failed else { throw RewardError.calendar }
        webView.load(URLRequest(url: event.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30))
        return try await waitForCalendar()
    }

    // The hidden page needs the widget scripts and styles. SwiftUI fetches
    // visible gift artwork separately using the URLs in the redeemed faces.
    private static let resourceRules = Task { @MainActor in
        try? await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "EventRewardsResources-v1",
            encodedContentRuleList: #"[{"trigger":{"url-filter":".*","resource-type":["image","media","font"]},"action":{"type":"block"}}]"#
        )
    }

    func prepareResources() async {
        if let rules = await Self.resourceRules.value {
            webView.configuration.userContentController.add(rules)
        }
    }

    func waitForCalendar(timeout: Duration = .seconds(45)) async throws -> RewardCalendar {
        let deadline = ContinuousClock.now + timeout
        var previous: RewardCalendar?
        var sawDisabledCovers = false
        while !failed && ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if committed, let calendar = try await inspect(bind: true), !calendar.states.contains(.loading) {
                if calendar.hasResolvedGifts {
                    if calendar == previous { return calendar }
                    previous = calendar
                } else {
                    sawDisabledCovers = true
                    previous = nil
                }
            } else {
                previous = nil
            }
            try await Task.sleep(for: .milliseconds(300))
        }
        throw sawDisabledCovers && !failed ? RewardError.unavailable : RewardError.calendar
    }

    func read() async throws -> RewardCalendar {
        guard let result = try await inspect() else { throw RewardError.calendar }
        guard result.hasResolvedGifts || result.states.contains(.loading) else { throw RewardError.unavailable }
        return result
    }

    func redeem(_ day: Int) async throws -> RewardCalendar {
        guard event.isActive(at: .now) else { throw RewardError.inactive }
        guard event.days.contains(day) else { throw RewardError.calendar }
        do {
            // One click only. A timeout or navigation must never resubmit it.
            guard let initial = try await inspect(click: day) else { throw RewardError.uncertain }
            if initial[day] == .redeemed { return initial }
            let deadline = ContinuousClock.now + .seconds(30)
            while ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(400))
                let current = try await read()
                if current[day] == .redeemed { return current }
                if current[day] == .disabled { break }
            }
        } catch is CancellationError { throw CancellationError() }
        catch { throw RewardError.uncertain }
        throw RewardError.uncertain
    }

    func gift(for day: Int) async -> LuminaliaGift? {
        guard event.days.contains(day), committed, !failed, allows(webView.url), !Task.isCancelled,
              let raw = try? await webView.callAsyncJavaScript(LuminaliaGift.script, arguments: [
                "url": event.url.absoluteString, "nonce": document, "day": day,
                "count": event.giftCount, "eventTitle": event.title
              ], in: nil, contentWorld: world) as? [String: String],
              !Task.isCancelled, !failed, allows(webView.url) else { return nil }
        return LuminaliaGift(name: raw["name"], image: raw["image"])
    }

    private func inspect(bind: Bool = false, click: Int = 0) async throws -> RewardCalendar? {
        try Task.checkCancellation()
        guard committed, !failed, allows(webView.url) else { throw RewardError.calendar }
        let value = try await webView.callAsyncJavaScript(Self.script, arguments: [
            "count": event.giftCount,
            "opens": event.firstGiftAt.timeIntervalSince1970 * 1000,
            "closes": event.endsAt.timeIntervalSince1970 * 1000,
            "url": event.url.absoluteString, "nonce": document, "bind": bind, "day": click
        ], in: nil, contentWorld: world)
        guard !failed, allows(webView.url) else { throw RewardError.calendar }
        guard let raw = value as? [String] else { return nil }
        return try RewardCalendar(raw.compactMap(RewardState.init(rawValue:)), event: event)
    }

    private static let script = """
    if (document.readyState === 'loading' || location.href !== url || window !== top ||
        document.querySelector('input[type=password]')) return null;
    // RSI regenerates widget IDs when publishing a page. Never guess between widgets.
    const widgets = document.querySelectorAll('rsi-store-component[name="RewardsWidget"]');
    if (widgets.length !== 1) return null;
    const root = widgets[0];
    const cards = Array.from(root.querySelectorAll('main.reward-card.reward-card--cover'));
    if (cards.length !== count) return null;
    const states = cards.map(card => {
        const matches = ['enabled','loading','redeemed','disabled'].filter(s => card.classList.contains('reward-card--'+s));
        return matches.length === 1 ? matches[0] : '';
    });
    if (states.includes('')) return null;
    if (bind && !day) globalThis.calendarBinding = {nonce, root};
    const binding = globalThis.calendarBinding;
    if (!binding || binding.nonce !== nonce || binding.root !== root) return null;
    if (day) {
        const card = cards[day-1];
        if (states[day-1] !== 'enabled' || states.includes('loading') ||
            document.visibilityState !== 'visible' || !card.getClientRects().length ||
            card.closest('[inert], [aria-disabled=true], a, button, form')) return null;
        const now = Date.now();
        if (now < opens || now >= closes) return null;
        card.click();
    }
    return states;
    """
}
