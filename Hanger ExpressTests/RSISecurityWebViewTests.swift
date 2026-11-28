import Foundation
import Testing
import UIKit
import WebKit
@testable import Hanger_Express

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct RSISecurityWebViewTests {
    @Test func trustedLoginFillsOnlyTheMainDocumentWithoutCredentialGlobals() async throws {
        let fixture = SecurityWebViewFixture()
        defer { fixture.close() }
        try await fixture.load(html: Self.loginHTML, baseURL: URL(string: "https://robertsspaceindustries.com/en/")!)
        let result = try await RSILoginAutofill.fill(in: fixture.webView, loginIdentifier: "fixture@example.invalid", password: "fixture-password")
        #expect(result?["filled"] as? Bool == true)
        let values = try await fixture.webView.callAsyncJavaScript("""
        return {
          login: document.querySelector('[name=email]').value,
          password: document.querySelector('[type=password]').value,
          globalType: typeof window.__hangerExpressBrowserLoginCredentials,
          framePassword: document.querySelector('iframe').contentDocument.querySelector('input').value
        };
        """, arguments: [:], in: nil, contentWorld: .page) as? [String: String]
        #expect(values?["login"] == "fixture@example.invalid")
        #expect(values?["password"] == "fixture-password")
        #expect(values?["globalType"] == "undefined")
        #expect(values?["framePassword"] == "")
    }

    @Test(arguments: ["https://robertsspaceindustries.com.attacker.invalid/",
                      "https://www.alipay.com/checkout", "https://wx.tenpay.com/checkout"])
    func foreignDocumentReceivesNoAutofillAndRejectsTheInDocumentRaceGuard(_ rawURL: String) async throws {
        let fixture = SecurityWebViewFixture()
        defer { fixture.close() }
        try await fixture.load(html: Self.loginHTML, baseURL: URL(string: rawURL)!)
        #expect(try await RSILoginAutofill.fill(in: fixture.webView, loginIdentifier: "fixture", password: "never-inject") == nil)
        // Observe the security decision in the document instead of depending
        // on WebKit's marshalling of an expected JavaScript exception.
        let rejected = try await fixture.webView.callAsyncJavaScript("""
        const attemptFill = () => { \(RSILoginAutofill.script) };
        try { attemptFill(); return false; }
        catch (error) { return error.message === 'Untrusted RSI document'; }
        """, arguments: ["loginIdentifier": "fixture", "password": "never-inject",
                          "expectedDocumentURL": rawURL], in: nil, contentWorld: .defaultClient) as? Bool
        #expect(rejected == true, "The document-side guard must reject a navigation race")
        let value = try await fixture.webView.evaluateJavaScript("document.querySelector('[type=password]').value") as? String
        #expect(value == "")
    }

    @Test func isolatedCheckoutNeverImportsSharedCookiesAndStopsExportingAfterDetach() async throws {
        let fixture = SecurityWebViewFixture()
        defer { fixture.close() }
        let url = URL(string: "https://robertsspaceindustries.com/en/store/pledge/cart")!
        try await fixture.load(html: "<p>Offline checkout fixture</p>", baseURL: url)
        let cookieFixture = SharedCookieSecurityFixture()
        let active = try await cookieFixture.seed()
        do {
            _ = await RSIAuthenticatedWebSession.prepare(cookies: [active], in: fixture.webView)
            let coordinator = RSICheckoutWebView.Coordinator(checkoutID: UUID(), initialURL: url, itemTitle: "Fixture",
                cookies: [active], automation: nil, onAutomationLog: { _ in }, onCookiesExported: { _ in },
                onCheckoutSucceeded: { _, _ in })
            coordinator.attach(fixture.webView)
            let exported = await coordinator.currentRSICookies()
            #expect(exported.contains { $0.name == active.name })
            #expect(!exported.contains { $0.value == "account-b" })
            coordinator.detach()
            #expect(await coordinator.currentRSICookies().isEmpty)
        }
        await cookieFixture.cleanup()
    }

    @Test func realCheckoutBridgeRejectsSubframesAndAcceptsOneCurrentConfirmation() async throws {
        let fixture = SecurityWebViewFixture()
        defer { fixture.close() }
        let url = URL(string: "https://robertsspaceindustries.com/en/store/pledge/cart/confirm/offline-order/hangar")!
        try await fixture.load(html: Self.loginHTML, baseURL: url)
        let checkoutID = UUID(), logReceived = TestGate(), completed = TestGate()
        var logs: [String] = [], completions = 0
        let coordinator = RSICheckoutWebView.Coordinator(checkoutID: checkoutID, initialURL: url, itemTitle: "Fixture",
            cookies: [], automation: nil, onAutomationLog: { text in
                logs.append(text)
                Task { await logReceived.open() }
            }, onCookiesExported: { _ in }, onCheckoutSucceeded: { _, receivedURL in
                #expect(receivedURL == url)
                completions += 1
                Task { await completed.open() }
            })
        let controller = fixture.webView.configuration.userContentController
        controller.add(coordinator, name: RSICheckoutWebView.Coordinator.checkoutAutomationMessageName)
        coordinator.attach(fixture.webView)
        defer {
            controller.removeScriptMessageHandler(forName: RSICheckoutWebView.Coordinator.checkoutAutomationMessageName)
            coordinator.detach()
        }
        let arguments: [String: Any] = ["checkoutID": checkoutID.uuidString, "documentID": coordinator.documentID.uuidString]
        _ = try await fixture.webView.callAsyncJavaScript("""
        const body = { kind: 'log', checkoutID, documentID, message: 'rejected-subframe' };
        document.querySelector('iframe').contentWindow.webkit.messageHandlers.checkoutAutomationLog.postMessage(body);
        window.webkit.messageHandlers.checkoutAutomationLog.postMessage({ ...body, message: 'accepted-main-frame' });
        """, arguments: arguments, in: nil, contentWorld: .page)
        try await logReceived.wait()
        #expect(logs == ["accepted-main-frame"])
        _ = try await fixture.webView.callAsyncJavaScript("""
        const body = { kind: 'confirmation', checkoutID, documentID, url: location.href };
        window.webkit.messageHandlers.checkoutAutomationLog.postMessage(body);
        window.webkit.messageHandlers.checkoutAutomationLog.postMessage(body);
        """, arguments: arguments, in: nil, contentWorld: .page)
        try await completed.wait()
        #expect(completions == 1)
    }

    @Test(arguments: ["weixin://pay?fixture=1", "alipays://platformapi/startapp?fixture=1"])
    func paymentIframeHandsOffToNativeOpenerWithoutReportingPurchaseSuccess(_ raw: String) async throws {
        let fixture = SecurityWebViewFixture()
        defer { fixture.close() }
        try await fixture.load(html: "<html><body><iframe srcdoc='<p>Payment</p>'></iframe></body></html>",
                               baseURL: URL(string: "https://wx.tenpay.com/checkout")!)
        let opened = TestGate(), failure = TestGate()
        var received: [URL] = []
        var completions = 0
        let coordinator = RSICheckoutWebView.Coordinator(checkoutID: UUID(),
            initialURL: URL(string: "https://robertsspaceindustries.com/en/store/pledge/cart")!,
            itemTitle: "fixture", cookies: [], automation: nil, onAutomationLog: { _ in },
            onCookiesExported: { _ in }, onCheckoutSucceeded: { _, _ in completions += 1 },
            onExternalOpenFailed: { Task { await failure.open() } }, openURL: { url in
                received.append(url)
                Task { await opened.open() }
                return false // App unavailable: checkout must remain open.
            })
        coordinator.attach(fixture.webView)
        fixture.webView.navigationDelegate = coordinator
        defer { coordinator.detach() }
        _ = try await fixture.webView.callAsyncJavaScript("document.querySelector('iframe').contentWindow.location.href = destination;",
            arguments: ["destination": raw], in: nil, contentWorld: .page)
        try await opened.wait()
        try await failure.wait()
        #expect(received == [URL(string: raw)!])
        #expect(completions == 0)
        #expect(fixture.webView.url?.host == "wx.tenpay.com")
    }

    @Test func checkoutInitialNavigationHandlesAnUninitializedSourceOrigin() async throws {
        let fixture = SecurityWebViewFixture()
        defer { fixture.close() }
        let url = URL(string: "https://robertsspaceindustries.com/en/pledge/cart")!
        let coordinator = RSICheckoutWebView.Coordinator(checkoutID: UUID(), initialURL: url,
            itemTitle: "Offline checkout", cookies: [], automation: nil, onAutomationLog: { _ in },
            onCookiesExported: { _ in }, onCheckoutSucceeded: { _, _ in })
        coordinator.attach(fixture.webView)
        defer { coordinator.detach() }
        let delegate = InitialCheckoutNavigationDelegate(loader: fixture, coordinator: coordinator)
        fixture.webView.navigationDelegate = delegate
        try await fixture.load(html: "<html><head><title>Offline checkout ready</title></head><body>Checkout</body></html>", baseURL: url)
        #expect(delegate.policyCalls > 0)
        #expect(try await fixture.webView.evaluateJavaScript("document.title") as? String == "Offline checkout ready")
    }

    @Test(arguments: ["weixin://wap/pay?fixture=1", "alipays://platformapi/startapp?fixture=1"], [false, true])
    func paymentPopupRetainsOpenerAndHandsOffToWallet(_ raw: String, fromPopup: Bool) async throws {
        let fixture = SecurityWebViewFixture(allowPopups: true)
        defer { fixture.close() }
        let url = URL(string: "https://robertsspaceindustries.com/en/pledge/cart")!
        try await fixture.load(html: "<p id='original-cart'>Offline cart</p>", baseURL: url)
        let opened = TestGate()
        var launched: [URL] = []
        var completions = 0
        let coordinator = RSICheckoutWebView.Coordinator(checkoutID: UUID(), initialURL: url, itemTitle: "Fixture",
            cookies: [], automation: nil, onAutomationLog: { _ in }, onCookiesExported: { _ in },
            onCheckoutSucceeded: { _, _ in completions += 1 }, openURL: { url in
                launched.append(url)
                await opened.open()
                return true
            })
        coordinator.attach(fixture.webView)
        fixture.webView.navigationDelegate = coordinator
        fixture.webView.uiDelegate = coordinator
        defer { coordinator.detach() }

        let hasOpener = try await fixture.webView.callAsyncJavaScript("""
        window.paymentWindow = window.open('about:blank', '_blank');
        return window.paymentWindow?.opener === window;
        """, arguments: [:], in: nil, contentWorld: .page) as? Bool
        #expect(hasOpener == true)
        let popup = try #require(coordinator.popupWebView)
        if fromPopup {
            _ = try await popup.callAsyncJavaScript("window.open(walletURL, '_blank');",
                arguments: ["walletURL": raw], in: nil, contentWorld: .page)
        } else {
            _ = try await fixture.webView.callAsyncJavaScript("window.paymentWindow.location.href = walletURL;",
                arguments: ["walletURL": raw], in: nil, contentWorld: .page)
        }
        try await opened.wait()
        #expect(launched == [URL(string: raw)!])
        #expect(completions == 0)
        _ = try await fixture.webView.callAsyncJavaScript("window.paymentWindow.close();",
            arguments: [:], in: nil, contentWorld: .page)
        for _ in 0..<30 {
            if coordinator.popupWebView == nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(coordinator.popupWebView == nil)
        #expect(try await fixture.webView.evaluateJavaScript("document.querySelector('#original-cart').textContent") as? String == "Offline cart")
    }

    @Test(arguments: ["https://ulink.alipay.com/fixture", "https://wx.tenpay.com/fixture"], [false, true])
    func nestedWalletWindowContinuesWithoutLosingItsOpener(_ raw: String, opensDirectly: Bool) async throws {
        let fixture = SecurityWebViewFixture(allowPopups: true)
        defer { fixture.close() }
        let url = URL(string: "https://robertsspaceindustries.com/en/pledge/cart")!
        try await fixture.load(html: "<p>Offline cart</p>", baseURL: url)
        let opened = TestGate()
        var launched: [URL] = []
        let coordinator = RSICheckoutWebView.Coordinator(checkoutID: UUID(), initialURL: url, itemTitle: "Fixture",
            cookies: [], automation: nil, onAutomationLog: { _ in }, onCookiesExported: { _ in },
            onCheckoutSucceeded: { _, _ in Issue.record("Wallet launch was treated as payment") },
            openUniversalURL: { url in
                launched.append(url)
                await opened.open()
                return true
            })
        coordinator.attach(fixture.webView)
        fixture.webView.navigationDelegate = coordinator
        fixture.webView.uiDelegate = coordinator
        defer { coordinator.detach() }

        let firstHasOpener = try await fixture.webView.callAsyncJavaScript("return window.open('', 'payment')?.opener === window;",
            arguments: [:], in: nil, contentWorld: .page) as? Bool
        #expect(firstHasOpener == true)
        let paymentWindow = try #require(coordinator.popupWebView)
        if opensDirectly {
            _ = try await paymentWindow.callAsyncJavaScript("window.open(destination, 'wallet');",
                arguments: ["destination": raw], in: nil, contentWorld: .page)
            try await opened.wait()
            #expect(launched == [URL(string: raw)!])
            for _ in 0..<30 {
                if coordinator.popupWebView === paymentWindow { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(coordinator.popupWebView === paymentWindow)
            #expect(fixture.webView.url == url)
            return
        }
        let secondHasOpener = try await paymentWindow.callAsyncJavaScript("return window.open('', 'wallet')?.opener === window;",
            arguments: [:], in: nil, contentWorld: .page) as? Bool
        #expect(secondHasOpener == true)
        let walletWindow = try #require(coordinator.popupWebView)
        try #require(walletWindow !== paymentWindow)
        let didBlockThirdWindow = try await walletWindow.callAsyncJavaScript("return window.open('', 'extra') === null;",
            arguments: [:], in: nil, contentWorld: .page) as? Bool
        #expect(didBlockThirdWindow == true)

        _ = try await walletWindow.callAsyncJavaScript("location.href = destination;",
            arguments: ["destination": raw], in: nil, contentWorld: .page)
        try await opened.wait()
        #expect(launched == [URL(string: raw)!])
        #expect(coordinator.popupWebView === walletWindow)
        coordinator.webViewDidClose(walletWindow)
        #expect(coordinator.popupWebView === paymentWindow)
        #expect(fixture.webView.url == url)
    }

    @Test(arguments: ["https://ulink.alipay.com/fixture", "https://wx.tenpay.com/fixture"])
    func walletHTTPSLinkUsesTheUniversalLinkOnlyOpener(_ raw: String) async throws {
        let fixture = SecurityWebViewFixture()
        defer { fixture.close() }
        let url = URL(string: "https://checkoutshopper-live.adyen.com/checkoutshopper/fixture")!
        try await fixture.load(html: "<p>Offline payment redirect</p>", baseURL: url)
        let opened = TestGate()
        var launched: [URL] = []
        let coordinator = RSICheckoutWebView.Coordinator(checkoutID: UUID(), initialURL: url, itemTitle: "Fixture",
            cookies: [], automation: nil, onAutomationLog: { _ in }, onCookiesExported: { _ in },
            onCheckoutSucceeded: { _, _ in Issue.record("Launch was treated as payment") },
            openURL: { _ in Issue.record("Universal link used the unrestricted opener"); return false },
            openUniversalURL: { url in
                launched.append(url)
                await opened.open()
                return true
            })
        coordinator.attach(fixture.webView)
        fixture.webView.navigationDelegate = coordinator
        defer { coordinator.detach() }
        _ = try await fixture.webView.callAsyncJavaScript("location.href = walletURL;",
            arguments: ["walletURL": raw], in: nil, contentWorld: .page)
        try await opened.wait()
        #expect(launched == [URL(string: raw)!])
        #expect(fixture.webView.url == url)
    }

    @Test func opaqueCheckoutBridgeMessageIsRejectedWithoutCrashing() async throws {
        let fixture = SecurityWebViewFixture()
        defer { fixture.close() }
        try await fixture.load(html: "<html><body>Opaque document</body></html>", baseURL: nil)
        var logs: [String] = []
        var completions = 0
        let checkoutID = UUID()
        let coordinator = RSICheckoutWebView.Coordinator(checkoutID: checkoutID,
            initialURL: URL(string: "https://robertsspaceindustries.com/en/pledge/cart")!,
            itemTitle: "Offline checkout", cookies: [], automation: nil, onAutomationLog: { logs.append($0) },
            onCookiesExported: { _ in }, onCheckoutSucceeded: { _, _ in completions += 1 })
        coordinator.attach(fixture.webView)
        defer { coordinator.detach() }
        let received = TestGate()
        let probe = OpaqueCheckoutMessageProbe(coordinator: coordinator, received: received)
        let content = fixture.webView.configuration.userContentController
        let name = RSICheckoutWebView.Coordinator.checkoutAutomationMessageName
        content.add(probe, name: name)
        defer { content.removeScriptMessageHandler(forName: name) }
        _ = try await fixture.webView.callAsyncJavaScript("""
        window.webkit.messageHandlers.checkoutAutomationLog.postMessage({
          kind: 'log', checkoutID, documentID, message: 'must be rejected'
        });
        """, arguments: ["checkoutID": checkoutID.uuidString,
                          "documentID": coordinator.documentID.uuidString], in: nil, contentWorld: .page)
        try await received.wait()
        #expect(probe.opaqueOriginReceived)
        #expect(logs.isEmpty)
        #expect(completions == 0)
    }

    @Test func dashboardReadsTheProfileCardAndIgnoresOtherOrganizationLinks() async throws {
        let fixture = SecurityWebViewFixture()
        defer { fixture.close() }
        try await fixture.load(html: """
        <meta http-equiv="Content-Security-Policy" content="img-src 'none'">
        <nav><a href="/en/citizens/WrongPilot">Someone else</a><a href="/en/orgs/WRONG">Other club</a></nav>
        <div class="accountDashboard__userSummary"><div class="accountUserSummary">
          <section class="accountUserSummary__top">
            <img class="orion-c-avatar__image" src="https://media.robertsspaceindustries.com/fixture.png">
            <div class="accountUserSummary__badges">
              <div title="A pledge tier"><img alt="A pledge tier"></div>
              <a class="accountBadge" href="/en/orgs/EXPLORERS"><img alt="Explorer's Club"></a>
            </div>
            <div class="accountUserSummary__identity">
              <span class="accountUserSummary__identity-displayName">Sample Pilot</span>
              <span class="a-handleName">@ PublicPilot</span>
            </div>
            <div>STORE $1,234.56 USD</div>
          </section>
          <section class="accountUserSummary__actions"><a href="/en/citizens/PublicPilot">My Citizen Dossier</a></section>
        </div></div>
        """, baseURL: URL(string: "https://robertsspaceindustries.com/en/account/dashboard")!)
        _ = try await fixture.webView.evaluateJavaScript("window.fetch = () => { throw new Error('Unexpected request'); }; void 0")
        let result = try await readDashboard(in: fixture)
        #expect(result.displayName == "Sample Pilot")
        #expect(result.handle == "PublicPilot")
        #expect(result.organization?.name == "Explorer's Club")
        #expect(result.didReadOrganization)
        #expect(result.storeCreditUSD == Decimal(string: "1234.56"))
        #expect(result.avatarURL?.lastPathComponent == "fixture.png")
    }

    @Test(arguments: ["badge", "empty", "unavailable"])
    func dashboardCanReadStructuredProfileWhenTheCardDoesNotRender(badges: String) async throws {
        let fixture = SecurityWebViewFixture()
        defer { fixture.close() }
        try await fixture.load(html: """
        <html><head><base href="https://example.invalid/"></head><body></body></html>
        """, baseURL: URL(string: "https://robertsspaceindustries.com/en/account/dashboard")!)
        _ = try await fixture.webView.callAsyncJavaScript("""
        window.fetch = async (url, options) => {
          const request = JSON.parse(options.body);
          if (url.href !== 'https://robertsspaceindustries.com/graphql' || options.redirect !== 'error' ||
              !request.query.includes('featuredBadges')) throw new Error('Unexpected dashboard request');
          return new Response(JSON.stringify({ data: { accountDashboard: { account: {
            nickname: 'PublicPilot', displayname: 'Sample Pilot',
            featuredBadges: badges === 'unavailable' ? null : badges === 'empty' ? [] : [
              { href: 'https://example.invalid/en/orgs/WRONG', image: { title: 'Wrong Club' } },
              { href: '/en/orgs/EXPLORERS', image: { title: 'Explorer’s Club' } }
            ],
            creditsData: [{ currency: 'USD', label: 'Store', value: 123456 }]
          } } } }));
        };
        """, arguments: ["badges": badges], in: nil, contentWorld: .page)
        let result = try await readDashboard(in: fixture)
        #expect(result.handle == "PublicPilot")
        #expect(result.displayName == "Sample Pilot")
        #expect(result.storeCreditUSD == Decimal(string: "1234.56"))
        #expect(result.didReadOrganization == (badges != "unavailable"))
        #expect(result.organization?.name == (badges == "badge" ? "Explorer’s Club" : nil))
    }

    private func readDashboard(in fixture: SecurityWebViewFixture) async throws -> RSIAccountDashboard {
        let value = try await fixture.webView.callAsyncJavaScript(
            RSISecurityPolicy.javaScriptOriginGuard + "\n" + RSIAccountDashboard.script,
            arguments: [:], in: nil, contentWorld: .page)
        let data = try JSONSerialization.data(withJSONObject: try #require(value))
        return try JSONDecoder().decode(RSIAccountDashboard.self, from: data)
    }

    @Test(arguments: ["quote", "legacy", "preferred-endpoint", "missing-saved-ids", "missing-price", "wrong-mode", "wrong-sku", "failed-context", "contents-error", "single-only"])
    func buybackQuoteUsesTheSelectedUpgradeContextWithoutTouchingTheCart(scenario: String) async throws {
        let fixture = SecurityWebViewFixture()
        defer { fixture.close() }
        let url = try #require(URL(string: "https://robertsspaceindustries.com/en/account/buy-back-pledges"))
        // A base element must not change the destination of authenticated requests.
        try await fixture.load(html: """
        <html><head><base href="https://example.invalid/"><meta name="csrf-token" content="fixture"></head><body>
        <article class="pledge">
        <button data-pledgeid="41" data-fromshipid="90" data-toshipid="91" data-toskuid="92"></button>
        <button data-pledgeid="42" data-fromshipid="10" data-toshipid="20" data-toskuid="21"
            data-apiurl="https://example.invalid/pledge-store/api/upgrade"></button>
        </article>
        </body></html>
        """, baseURL: url)
        _ = try await fixture.webView.callAsyncJavaScript("""
        window.requests = [];
        if (scenario === 'preferred-endpoint') {
          document.querySelector('[data-pledgeid="42"]').setAttribute('data-apiurl', '/pledge-store/api/upgrade');
        }
        window.fetch = async (url, options) => {
          const { origin, pathname } = new URL(url);
          window.requests.push(pathname);
          if (origin !== 'https://robertsspaceindustries.com' || options.redirect !== 'error') {
            throw new Error('Wrong request boundary');
          }
          const payload = JSON.parse(options.body);
          if (pathname === '/api/account/v2/setAuthToken') return new Response('{}');
          if (pathname === '/api/ship-upgrades/setContextToken') {
            if (payload.pledgeId !== 42 || payload.fromShipId !== 10 || payload.toShipId !== 20 || payload.toSkuId !== 21) {
              throw new Error('Wrong upgrade context');
            }
            return new Response(JSON.stringify({ success: scenario === 'failed-context' ? 0 : 1 }));
          }
          if (pathname === '/pledge-store/api/upgrade/v2/graphql' && scenario === 'legacy') {
            return new Response('', { status: 404 });
          }
          if (pathname !== '/pledge-store/api/upgrade/v2/graphql' && pathname !== '/pledge-store/api/upgrade/graphql') {
            throw new Error('Unexpected endpoint');
          }
          const batch = Array.isArray(payload);
          if (batch && scenario === 'single-only') return new Response('', { status: 400 });
          const reply = (request) => {
            if (request.query.includes('mutation')) throw new Error('Unexpected cart mutation');
            switch (request.operationName) {
            case 'initShipUpgrade':
              return { data: { app: { mode: scenario === 'wrong-mode' ? 'normal' : 'buyback',
                pricing: { currencyCode: scenario === 'legacy' ? 'JPY' : 'eur',
                  exponent: scenario === 'legacy' ? 0 : '2' } } } };
            case 'getPrice':
              if (request.variables.from !== 10 || request.variables.to !== 21) throw new Error('Wrong quote SKU');
              return { data: { price: { amount: scenario === 'missing-price' ? null : '1750' } } };
            case 'getShipDetails':
              if (request.variables.fromShipId !== 10 || request.variables.id !== 20) throw new Error('Wrong ship');
              return scenario === 'contents-error' ? { errors: [{ message: 'Unavailable' }] } :
                { data: { ship: { id: 20, skus: [
                  { id: scenario === 'wrong-sku' ? 22 : 21, items: [{ title: 'Lifetime Insurance' }] }
                ] } } };
            default: throw new Error('Unexpected query');
            }
          };
          return new Response(JSON.stringify(batch ? payload.map(reply) : reply(payload)));
        };
        """, arguments: ["scenario": scenario], in: nil, contentWorld: .page)
        let result = try await fixture.webView.callAsyncJavaScript(
            RSISecurityPolicy.javaScriptOriginGuard + "\n" + RSIBuybackUpgradeQuote.script,
            arguments: ["pledgeID": 42, "fromID": scenario == "missing-saved-ids" ? 0 : 10,
                        "toShipID": scenario == "missing-saved-ids" ? 0 : 20, "skuID": scenario == "missing-saved-ids" ? 0 : 21,
                        "nativeRsiToken": "", "nativeRsiDevice": ""], in: nil, contentWorld: .page
        )
        let payload = try JSONSerialization.data(withJSONObject: try #require(result))
        let details = try JSONDecoder().decode(RSIBuybackUpgradeQuote.self, from: payload).pledgeDetails()
        let requests = try #require(try await fixture.webView.evaluateJavaScript("window.requests") as? [String])
        var expected = ["/api/account/v2/setAuthToken", "/api/ship-upgrades/setContextToken"]
        let v2 = "/pledge-store/api/upgrade/v2/graphql"
        let legacy = "/pledge-store/api/upgrade/graphql"
        switch scenario {
        case "failed-context": break
        case "preferred-endpoint": expected.append(legacy)
        case "legacy", "wrong-mode": expected += [v2, legacy]
        case "single-only": expected += Array(repeating: v2, count: 4)
        default: expected.append(v2)
        }
        #expect(requests == expected)
        switch scenario {
        case "quote", "preferred-endpoint", "missing-saved-ids", "single-only":
            #expect(details.price?.amount == Decimal(string: "17.50"))
            #expect(details.price?.currencyCode == "EUR")
            #expect(details.items == ["Lifetime Insurance"])
        case "wrong-sku", "contents-error":
            #expect(details.price?.amount == Decimal(string: "17.50"))
            #expect(details.items.isEmpty)
        case "legacy":
            #expect(details.price?.amount == 1750)
            #expect(details.price?.currencyCode == "JPY")
        case "missing-price":
            #expect(details.price == nil)
            #expect(details.items == ["Lifetime Insurance"])
        default:
            #expect(details.price == nil)
            #expect(details.items.isEmpty)
        }
    }

    private static let loginHTML = """
    <!doctype html><html><body>
    <input name="email"><input type="password">
    <iframe srcdoc="<input type='password'>"></iframe>
    </body></html>
    """
}

/// No network request: HTML is loaded with a synthetic base URL and an ephemeral
/// WebKit store. The main document and same-origin iframe still use real WebKit.
@MainActor
private final class SecurityWebViewFixture: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    private var pending: CheckedContinuation<Void, Error>?
    private var timeout: Task<Void, Never>?
    private var hostWindow: UIWindow?

    init(allowPopups: Bool = false) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = allowPopups
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 700), configuration: config)
        super.init()
        webView.navigationDelegate = self
    }

    func load(html: String, baseURL: URL?) async throws {
        // A real view hierarchy gives WebKit normal visibility/lifecycle on cold
        // hosted simulators. The serialized suite owns and removes this subview.
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = try #require(scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first)
        // Add above the SwiftUI host as a sibling, never inside its managed view.
        let host = window
        hostWindow = window
        webView.frame = host.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(webView)
        try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            timeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                self?.finish(URLError(.timedOut))
            }
            webView.loadHTMLString(html, baseURL: baseURL)
        }
    }

    func close() {
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.removeFromSuperview()
        hostWindow = nil
        finish(CancellationError())
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(nil) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(error) }
    private func finish(_ error: Error?) {
        timeout?.cancel(); timeout = nil
        guard let pending else { return }; self.pending = nil
        if let error { pending.resume(throwing: error) } else { pending.resume() }
    }
}

/// Shared cookie storage may synchronously consult its daemon on first access.
/// Keep fixture setup/cleanup on an actor, never the interactive WebKit thread.
private actor SharedCookieSecurityFixture {
    private let ioQueue = DispatchQueue(label: "HangarSecurityTests.CookieFixture", qos: .utility)
    private var foreign: SessionCookie?

    func seed() async throws -> SessionCookie {
        let result: (SessionCookie, SessionCookie) = try await withCheckedThrowingContinuation { continuation in
            ioQueue.async {
                guard let active = HTTPCookie(properties: [.name: "active-fixture", .value: "account-a", .domain: "robertsspaceindustries.com", .path: "/"]),
                      let other = HTTPCookie(properties: [.name: "other-fixture-\(UUID().uuidString)", .value: "account-b", .domain: "robertsspaceindustries.com", .path: "/"]) else {
                    continuation.resume(throwing: URLError(.cannotParseResponse)); return
                }
                HTTPCookieStorage.shared.setCookie(other)
                continuation.resume(returning: (SessionCookie(active), SessionCookie(other)))
            }
        }
        foreign = result.1
        return result.0
    }

    func cleanup() async {
        guard let cookie = foreign else { return }
        await withCheckedContinuation { continuation in
            ioQueue.async {
                if let stored = cookie.httpCookie { HTTPCookieStorage.shared.deleteCookie(stored) }
                continuation.resume()
            }
        }
        foreign = nil
    }
}

@MainActor
private final class InitialCheckoutNavigationDelegate: NSObject, WKNavigationDelegate {
    let loader: SecurityWebViewFixture
    let coordinator: RSICheckoutWebView.Coordinator
    private(set) var policyCalls = 0
    init(loader: SecurityWebViewFixture, coordinator: RSICheckoutWebView.Coordinator) {
        self.loader = loader; self.coordinator = coordinator
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        policyCalls += 1
        coordinator.webView(webView, decidePolicyFor: action, decisionHandler: decisionHandler)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        coordinator.webView(webView, didFinish: navigation)
        loader.webView(webView, didFinish: navigation)
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loader.webView(webView, didFail: navigation, withError: error)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loader.webView(webView, didFailProvisionalNavigation: navigation, withError: error)
    }
}

@MainActor
private final class OpaqueCheckoutMessageProbe: NSObject, WKScriptMessageHandler {
    let coordinator: RSICheckoutWebView.Coordinator
    let received: TestGate
    private(set) var opaqueOriginReceived = false
    init(coordinator: RSICheckoutWebView.Coordinator, received: TestGate) {
        self.coordinator = coordinator; self.received = received
    }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        opaqueOriginReceived = message.frameInfo.securityOrigin.protocol.isEmpty
        coordinator.userContentController(controller, didReceive: message)
        Task { await received.open() }
    }
}
