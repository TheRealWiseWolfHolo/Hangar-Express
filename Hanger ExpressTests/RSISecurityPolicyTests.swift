import Foundation
import Testing
import WebKit
@testable import Hanger_Express

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RSISecurityPolicyTests {
    let resources = TestResources()

    @Test func credentialOriginsRejectLookalikesCredentialsSchemesAndPorts() throws {
        for raw in ["https://robertsspaceindustries.com/", "https://www.robertsspaceindustries.com:443/en/"] {
            #expect(RSISecurityPolicy.isTrustedOrigin(URL(string: raw)))
        }
        for raw in ["https://robertsspaceindustries.com.attacker.invalid/", "https://notrobertsspaceindustries.com/",
                    "https://cdn.robertsspaceindustries.com/", "http://robertsspaceindustries.com/",
                    "https://robertsspaceindustries.com:444/", "https://pilot:secret@robertsspaceindustries.com/",
                    "https://robertsspaceindustries.com./", "about:blank", "data:text/html,login", "file:///login"] {
            #expect(!RSISecurityPolicy.isTrustedOrigin(URL(string: raw)))
        }
        #expect(!RSISecurityPolicy.isTrustedOrigin(nil))
    }

    @Test func cookieDomainExpiryPathAndHostOnlyBoundariesAreEnforced() {
        let now = Date(timeIntervalSince1970: 1_000)
        let hostOnly = cookie(domain: "robertsspaceindustries.com", path: "/account")
        let domainCookie = cookie(domain: ".robertsspaceindustries.com", path: "/account")
        #expect(RSISecurityPolicy.cookie(hostOnly, appliesTo: url("/account"), now: now))
        #expect(RSISecurityPolicy.cookie(hostOnly, appliesTo: url("/account/pledges"), now: now))
        #expect(!RSISecurityPolicy.cookie(hostOnly, appliesTo: url("/accounting"), now: now))
        #expect(!RSISecurityPolicy.cookie(hostOnly, appliesTo: URL(string: "https://www.robertsspaceindustries.com/account")!, now: now))
        #expect(RSISecurityPolicy.cookie(domainCookie, appliesTo: URL(string: "https://www.robertsspaceindustries.com/account")!, now: now))
        #expect(!RSISecurityPolicy.cookie(domainCookie, appliesTo: URL(string: "http://robertsspaceindustries.com/account")!, now: now))
        #expect(!RSISecurityPolicy.cookie(cookie(expiresAt: now), appliesTo: url("/"), now: now))
        #expect(RSISecurityPolicy.cookie(cookie(), appliesTo: url("/"), now: now))
        #expect(!RSISecurityPolicy.cookie(hostOnly, appliesTo: url("/account%2Fpledges"), now: now))
        for domain in ["robertsspaceindustries.com.attacker.invalid", "notrobertsspaceindustries.com", "..robertsspaceindustries.com", "robertsspaceindustries.com."] {
            #expect(!RSISecurityPolicy.accepts(cookie(domain: domain), now: now))
        }
        #expect(!RSISecurityPolicy.accepts(cookie(value: "unsafe\r\nCookie: injected"), now: now))
    }

    @Test func importedCookiesAndAuthenticationValuesIgnoreForeignOrInapplicableValues() {
        let legitimate = cookie(value: "legitimate")
        let foreign = cookie(value: "foreign", domain: "robertsspaceindustries.com.attacker.invalid")
        let unrelatedPath = cookie(value: "wrong-path", path: "/unrelated")
        let expired = cookie(value: "expired", expiresAt: .distantPast)
        let merged = RSISessionCookieSet.merging(savedCookies: [legitimate], refreshedCookies: [foreign])
        #expect(merged == [legitimate])
        #expect(RSISessionCookieSet.merging(savedCookies: [legitimate], refreshedCookies: [expired]).isEmpty)
        #expect(RSISecurityPolicy.cookieValue(names: ["Rsi-Token"], in: [foreign, unrelatedPath, legitimate]) == "legitimate")
        let request = RSIAuthenticatedWebSession.request(url: url("/graphql"), cookies: [foreign, unrelatedPath, legitimate].compactMap(\.httpCookie))
        #expect(request.value(forHTTPHeaderField: "Cookie") == "Rsi-Token=legitimate")
        #expect(RSIAuthenticatedWebSession.authenticationValues(from: [foreign, expired]).rsiToken.isEmpty)
    }

    @Test func directHTTPHeaderConstructionUsesOnlyApplicableCookies() async throws {
        let legitimate = cookie(value: "legitimate")
        let session = resources.session { request in
            #expect(request.value(forHTTPHeaderField: "Cookie") == "Rsi-Token=legitimate")
            #expect(request.value(forHTTPHeaderField: "x-rsi-token") == "legitimate")
            return (HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!, Data())
        }
        let client = RSIAccountHTTPPageClient(cookies: [cookie(value: "foreign", domain: "attacker.invalid"),
            cookie(value: "wrong-path", path: "/private"), legitimate], session: session)
        do { _ = try await client.fetchPledgePage(page: 1, pageSize: 50); Issue.record("Expected fixture 503") }
        catch { #expect(error.localizedDescription.contains("503")) }
    }

    @Test func checkoutNavigationKeepsExternalPaymentAndUnknownRedirectRules() {
        #expect(RSICheckoutNavigationPolicy.decision(for: url("/en/store/pledge/cart"), isMainFrame: true) == .inApp)
        #expect(RSICheckoutNavigationPolicy.decision(for: URL(string: "https://www.paypal.com/checkout"), isMainFrame: true) == .external)
        #expect(RSICheckoutNavigationPolicy.decision(for: URL(string: "alipays://pay"), isMainFrame: true,
            sourceOrigin: url("/en/pledge/cart")) == .external)
        #expect(RSICheckoutNavigationPolicy.decision(for: URL(string: "https://attacker.invalid/"), isMainFrame: true) == .cancel)
        #expect(RSICheckoutNavigationPolicy.decision(for: URL(string: "https://attacker.invalid/"), isMainFrame: true, isUserLink: true) == .external)
        #expect(RSICheckoutNavigationPolicy.decision(for: URL(string: "https://www.paypal.com.attacker.invalid/"), isMainFrame: true) == .cancel)
        for raw in ["javascript:alert(1)", "data:text/html,login", "file:///login", "http://robertsspaceindustries.com/"] {
            #expect(RSICheckoutNavigationPolicy.decision(for: URL(string: raw), isMainFrame: true) == .cancel)
        }
        #expect(RSISecurityPolicy.isCheckoutURL(url("/en/store/pledge/cart")))
        #expect(!RSISecurityPolicy.isCheckoutURL(url("/en/store/pledge/cartoon")))
        #expect(!RSISecurityPolicy.isCheckoutURL(url("/en/account/pledges")))
    }

    @Test func checkoutAllowsAlipayAndWeChatPagesWithoutRSICredentialPrivileges() {
        for host in ["alipay.com", "www.alipay.com", "mapi.alipay.com", "alipay.hk", "alipayobjects.com",
                     "tenpay.com", "wx.tenpay.com", "wechatpay.com", "pay.wechatpay.cn", "wechatpay.com.cn", "pay.weixin.qq.com"] {
            let paymentURL = URL(string: "https://\(host)/checkout")!
            #expect(RSICheckoutNavigationPolicy.decision(for: paymentURL, isMainFrame: true) == .inApp)
            #expect(RSICheckoutNavigationPolicy.decision(for: paymentURL, isMainFrame: true, isUserLink: true) == .inApp)
            #expect(RSICheckoutNavigationPolicy.allowsResponse(for: paymentURL, isMainFrame: true))
            #expect(!RSISecurityPolicy.isTrustedOrigin(paymentURL))
            #expect(!RSISecurityPolicy.isCheckoutURL(paymentURL))
            #expect(!RSISecurityPolicy.cookie(cookie(), appliesTo: paymentURL))
            #expect(RSICheckoutBridgePolicy.event(body: ["kind": "log", "message": "payment-page",
                "checkoutID": "checkout", "documentID": "document"], isMainFrame: true,
                senderOrigin: paymentURL, frameURL: paymentURL, currentURL: paymentURL,
                checkoutID: "checkout", documentID: "document") == nil)
        }
        #expect(RSICheckoutNavigationPolicy.allowsResponse(for: URL(string: "https://WX.TENPAY.COM:443/checkout"), isMainFrame: true))
        for raw in ["https://alipay.com.attacker.invalid/", "https://notalipay.com/", "https://wx.tenpay.com.attacker.invalid/",
                    "https://nottenpay.com/", "https://pay.weixin.qq.com.attacker.invalid/", "https://unrelated.qq.com/",
                    "http://alipay.com/", "https://alipay.com:444/", "https://user:secret@wx.tenpay.com/",
                    "https://alipay.com./", "alipays://pay", "weixin://pay", "https://www.paypal.com/checkout"] {
            #expect(!RSICheckoutNavigationPolicy.allowsResponse(for: URL(string: raw), isMainFrame: true))
        }
        #expect(!RSICheckoutNavigationPolicy.allowsResponse(for: nil, isMainFrame: true))
        #expect(RSICheckoutNavigationPolicy.decision(for: URL(string: "weixin://pay"), isMainFrame: true,
            sourceOrigin: URL(string: "https://wx.tenpay.com")) == .external)
    }

    @Test func opaqueAndMalformedCheckoutSourceOriginsAreRejectedWithoutURLSetterTraps() {
        for scheme in ["", "about", "data", "null", "http", "https:", " https", "https\n", "javascript:"] {
            #expect(RSICheckoutSourceOrigin.url(scheme: scheme, host: "robertsspaceindustries.com", port: 0) == nil)
        }
        for host in ["", ".alipay.com", "alipay.com.", "a..alipay.com", "user@alipay.com", "alipay.com/path", "alipay.com:443", "alipay.com\n", "[::1]"] {
            #expect(RSICheckoutSourceOrigin.url(scheme: "https", host: host, port: 0) == nil)
        }
        for port in [-1, 65_536, Int.max] {
            #expect(RSICheckoutSourceOrigin.url(scheme: "https", host: "wx.tenpay.com", port: port) == nil)
        }
    }

    @Test func checkoutSourceConversionPreservesWalletAndOriginBoundaries() {
        for host in ["robertsspaceindustries.com", "www.robertsspaceindustries.com", "wx.tenpay.com", "mapi.alipay.com"] {
            for port in [0, 443] {
                let origin = RSICheckoutSourceOrigin.url(scheme: "HTTPS", host: host.uppercased(), port: port)
                #expect(origin?.host == host)
                #expect(RSICheckoutNavigationPolicy.decision(for: URL(string: "weixin://pay"),
                    isMainFrame: false, sourceOrigin: origin) == .external)
            }
        }
        for (host, port) in [("wx.tenpay.com.attacker.invalid", 443), ("wx.tenpay.com", 444)] {
            let origin = RSICheckoutSourceOrigin.url(scheme: "https", host: host, port: port)
            #expect(RSICheckoutNavigationPolicy.decision(for: URL(string: "weixin://pay"),
                isMainFrame: false, sourceOrigin: origin) == .cancel)
        }
        let opaque = RSICheckoutSourceOrigin.url(scheme: "", host: "", port: 0)
        #expect(RSICheckoutNavigationPolicy.decision(for: url("/en/pledge/cart"), isMainFrame: true,
            sourceOrigin: opaque) == .inApp)
        #expect(RSICheckoutNavigationPolicy.decision(for: URL(string: "weixin://pay"), isMainFrame: false,
            sourceOrigin: opaque) == .cancel)
    }

    @Test func walletAppHandoffsAllowOnlyTrustedSubframeInitiators() {
        for scheme in ["alipays", "alipay", "weixin", "wechat"] {
            let appURL = URL(string: "\(scheme)://pay?fixture=1")!
            for origin in ["https://robertsspaceindustries.com", "https://wx.tenpay.com", "https://mapi.alipay.com:443"] {
                #expect(RSICheckoutNavigationPolicy.decision(for: appURL, isMainFrame: false,
                    sourceOrigin: URL(string: origin)) == .external)
            }
            for origin in ["https://wx.tenpay.com.attacker.invalid", "https://notalipay.com", "http://wx.tenpay.com",
                           "https://wx.tenpay.com:444", "https://user:secret@alipay.com", "about:blank"] {
                #expect(RSICheckoutNavigationPolicy.decision(for: appURL, isMainFrame: false,
                    sourceOrigin: URL(string: origin)) == .cancel)
                #expect(RSICheckoutNavigationPolicy.decision(for: appURL, isMainFrame: true,
                    sourceOrigin: URL(string: origin)) == .cancel)
            }
            #expect(RSICheckoutNavigationPolicy.decision(for: appURL, isMainFrame: false) == .cancel)
        }
        for url in ["javascript:alert(1)", "unknown-wallet://pay", "weixin://user:secret@pay", "alipays://user:secret@pay"] {
            #expect(RSICheckoutNavigationPolicy.decision(for: URL(string: url), isMainFrame: false,
                sourceOrigin: URL(string: "https://wx.tenpay.com")) == .cancel)
        }
    }

    @Test(arguments: ["https://checkoutshopper-live.adyen.com/checkoutshopper/checkoutPaymentRedirect",
                      "https://live.adyen.com/hpp/checkout.shtml", "https://checkout.stripe.com/fixture",
                      "https://hooks.stripe.com/redirect/fixture", "https://pm-redirects.stripe.com/authorize/fixture"])
    func hostedPaymentPagesCanContinueToWalletLinks(_ rawGateway: String) {
        let gateway = URL(string: rawGateway)!
        let lookalike = URL(string: "https://\(gateway.host!).example.invalid/")!
        #expect(RSICheckoutNavigationPolicy.decision(for: gateway, isMainFrame: true) == .inApp)
        #expect(RSICheckoutNavigationPolicy.allowsResponse(for: gateway, isMainFrame: true))
        #expect(!RSISecurityPolicy.isTrustedOrigin(gateway))
        #expect(!RSISecurityPolicy.cookie(cookie(), appliesTo: gateway))
        for raw in ["https://ulink.alipay.com/fixture", "https://wx.tenpay.com/fixture"] {
            let wallet = URL(string: raw)!
            #expect(RSICheckoutNavigationPolicy.canTryWalletUniversalLink(wallet, sourceOrigin: gateway, httpMethod: "GET"))
            #expect(!RSICheckoutNavigationPolicy.canTryWalletUniversalLink(wallet, sourceOrigin: gateway, httpMethod: "POST"))
            #expect(!RSICheckoutNavigationPolicy.canTryWalletUniversalLink(wallet,
                sourceOrigin: lookalike, httpMethod: "GET"))
            #expect(!RSICheckoutNavigationPolicy.canTryWalletUniversalLink(wallet, sourceOrigin: nil, httpMethod: "GET"))
        }
        for raw in ["http://ulink.alipay.com/", "https://ulink.alipay.com:444/", "https://ulink.alipay.com.example.invalid/"] {
            #expect(!RSICheckoutNavigationPolicy.canTryWalletUniversalLink(URL(string: raw)!, sourceOrigin: gateway, httpMethod: "GET"))
        }
        #expect(!RSICheckoutNavigationPolicy.allowsResponse(for: lookalike, isMainFrame: true))
    }

    @Test func checkoutBridgeRejectsSpoofedStaleAndOversizedMessages() {
        let current = url("/en/store/pledge/cart/confirm/order-123/hangar")
        let valid: [String: Any] = ["kind": "confirmation", "checkoutID": "checkout", "documentID": "document", "url": current.absoluteString]
        func event(_ body: Any, main: Bool = true, origin: URL? = nil, frame: URL? = nil, checkout: String = "checkout", document: String = "document") -> RSICheckoutBridgePolicy.Event? {
            RSICheckoutBridgePolicy.event(body: body, isMainFrame: main, senderOrigin: origin ?? url("/"),
                frameURL: frame ?? current, currentURL: current, checkoutID: checkout, documentID: document)
        }
        #expect(event(valid) == .confirmation(current))
        #expect(event(valid, main: false) == nil)
        #expect(event(valid, origin: URL(string: "https://attacker.invalid/")!) == nil)
        #expect(event(valid, frame: url("/en/store/pledge/cart")) == nil)
        #expect(event(valid, checkout: "obsolete") == nil)
        #expect(event(valid, document: "old-document") == nil)
        #expect(event("Checkout confirmation URL reached: \(current.absoluteString)") == nil)
        var forged = valid; forged["url"] = "https://attacker.invalid/order"
        #expect(event(forged) == nil)
        var log: [String: Any] = ["kind": "log", "checkoutID": "checkout", "documentID": "document", "message": "Checkout confirmation URL reached: \(current.absoluteString)"]
        #expect(event(log) == .log(log["message"] as! String))
        log["message"] = String(repeating: "x", count: 2_049)
        #expect(event(log) == nil)
    }

    @Test func redirectPolicyRejectsForeignOriginsAndRebuildsScopedCredentials() {
        var original = URLRequest(url: url("/account/start"))
        original.httpMethod = "POST"
        original.httpBody = Data("password=fixture".utf8)
        original.setValue("original", forHTTPHeaderField: "x-rsi-token")
        for status in [301, 302, 303, 307, 308] {
            let response = HTTPURLResponse(url: original.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            for target in ["https://attacker.invalid/", "http://robertsspaceindustries.com/", "https://www.robertsspaceindustries.com/", "https://robertsspaceindustries.com:444/"] {
                #expect(RSIAuthenticatedRedirectPolicy.request(original: original, response: response, proposed: URLRequest(url: URL(string: target)!), cookies: [cookie()]) == nil)
            }
            var proposed = URLRequest(url: url("/account/end"))
            proposed.httpMethod = status == 307 || status == 308 ? "POST" : "GET"
            proposed.setValue("inherited-credential", forHTTPHeaderField: "Authorization")
            proposed.setValue("inherited-cookie", forHTTPHeaderField: "Cookie")
            proposed.setValue("inherited-token", forHTTPHeaderField: "x-rsi-token")
            let result = RSIAuthenticatedRedirectPolicy.request(original: original, response: response, proposed: proposed,
                cookies: [cookie(value: "scoped", path: "/account"), cookie(value: "wrong-path", path: "/unrelated")])
            #expect(result?.value(forHTTPHeaderField: "x-rsi-token") == "scoped")
            #expect(result?.value(forHTTPHeaderField: "Cookie") == "Rsi-Token=scoped")
            #expect(result?.value(forHTTPHeaderField: "Authorization") == nil)
        }
    }

    private func url(_ path: String) -> URL { URL(string: "https://robertsspaceindustries.com" + path)! }
    private func cookie(value: String = "fixture", domain: String = ".robertsspaceindustries.com", path: String = "/", expiresAt: Date? = nil) -> SessionCookie {
        SessionCookie(name: "Rsi-Token", value: value, domain: domain, path: path, expiresAt: expiresAt, isSecure: true, isHTTPOnly: true, version: 0)
    }
}
