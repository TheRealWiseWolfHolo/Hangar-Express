import Foundation
import Testing
import UIKit
import WebKit
@testable import Hanger_Express

@MainActor @Suite(.serialized, .timeLimit(.minutes(1)))
struct WBCCUCheckoutScriptTests {
    @Test func repeatedCheckoutClearsTheAuthenticatedCartBeforeInserting() async throws {
        let fixture = WBCCUCartScriptFixture()
        defer { fixture.close() }
        try await fixture.load(scenario: "repeat")
        for _ in 0..<2 {
            let result = try await fixture.run(skus: [9001])
            #expect(result["status"] as? String == "ok")
            #expect(result["addedOfferIDs"] as? [String] == ["offer-9001"])
        }
        let state = try await fixture.state()
        #expect(state["cart"] as? [Int] == [9001])
        #expect(state["clearCalls"] as? Int == 2)
        #expect(state["verifyCalls"] as? Int == 4)
        #expect(state["tokenCalls"] as? Int == 2)
        let events = try #require(state["events"] as? [String])
        #expect(Array(events.prefix(4)) == ["auth", "verify-authenticated", "clear-authenticated", "verify-authenticated"])
    }

    @Test func alreadyEmptyCartDoesNotRequireAClearMutation() async throws {
        let fixture = WBCCUCartScriptFixture()
        defer { fixture.close() }
        try await fixture.load(scenario: "empty")
        let result = try await fixture.run(skus: [9001])
        #expect(result["status"] as? String == "ok")
        let state = try await fixture.state()
        #expect(state["clearCalls"] as? Int == 0)
        #expect(state["verifyCalls"] as? Int == 1)
        #expect(state["cart"] as? [Int] == [9001])
    }

    @Test func retryAfterPartialInsertionReplacesRatherThanDuplicatesPreviousItems() async throws {
        let fixture = WBCCUCartScriptFixture()
        defer { fixture.close() }
        try await fixture.load(scenario: "partial-failure")
        let failed = try await fixture.run(skus: [9001, 9002])
        #expect(failed["status"] as? String == "failed")
        #expect(failed["addedOfferIDs"] as? [String] == ["offer-9001"])
        let retry = try await fixture.run(skus: [9001, 9002])
        #expect(retry["status"] as? String == "ok")
        #expect(retry["addedOfferIDs"] as? [String] == ["offer-9001", "offer-9002"])
        let state = try await fixture.state()
        #expect(state["cart"] as? [Int] == [9001, 9002])
    }

    @Test(arguments: ["clear-false", "clear-null", "verify-null", "verify-missing", "verify-false", "not-empty", "clear-errors", "verify-null-after-clear", "verify-missing-after-clear"])
    func unconfirmedClearNeverStartsAnUpgradeInsertion(scenario: String) async throws {
        let fixture = WBCCUCartScriptFixture()
        defer { fixture.close() }
        try await fixture.load(scenario: scenario)
        let result = try await fixture.run(skus: [9001])
        #expect(result["status"] as? String == "cart-clear-failed")
        #expect(result["addedOfferIDs"] as? [String] == [])
        let state = try await fixture.state()
        #expect(state["tokenCalls"] as? Int == 0)
        #expect(state["contextCalls"] as? Int == 0)
    }

    @Test(arguments: ["auth-failure", "denied"])
    func failedAuthenticationOrClearDoesNotInsertItems(scenario: String) async throws {
        let fixture = WBCCUCartScriptFixture()
        defer { fixture.close() }
        try await fixture.load(scenario: scenario)
        let result = try await fixture.run(skus: [9001])
        #expect(result["status"] as? String == (scenario == "denied" ? "access-denied" : "failed"))
        let state = try await fixture.state()
        #expect(state["tokenCalls"] as? Int == 0)
        if scenario == "auth-failure" { #expect(state["clearCalls"] as? Int == 0) }
    }
}

/// Executes the shipping script with actual WebKit and intercepted fetch. All
/// routes are fixtures; no RSI request, account login or cart mutation occurs.
@MainActor
private final class WBCCUCartScriptFixture: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    private var pending: CheckedContinuation<Void, Error>?
    private var timeout: Task<Void, Never>?
    private let url = URL(string: "https://robertsspaceindustries.com/en/pledge/cart")!

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 700), configuration: configuration)
        super.init()
        webView.navigationDelegate = self
    }

    func load(scenario: String) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = try #require(scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first)
        webView.frame = window.bounds
        window.addSubview(webView)
        try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            timeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                self?.finish(URLError(.timedOut))
            }
            webView.loadHTMLString("<html><head><title>Offline cart fixture</title></head><body>Cart</body></html>", baseURL: url)
        }
        _ = try await webView.callAsyncJavaScript(Self.mockFetch, arguments: ["scenario": scenario], in: nil, contentWorld: .page)
    }

    func run(skus: [Int]) async throws -> [String: Any] {
        let items: [[String: Any]] = skus.map { ["offerID": "offer-\($0)", "sourceShipID": 1, "targetShipID": $0 + 100, "targetSkuID": $0] }
        return try #require(try await webView.callAsyncJavaScript(
            // Each checkout creates a fresh hidden browser; preserve the server
            // cart but recreate the upgrade-auth context between attempts.
            "window.cartFixture.authenticated = false;\n" + RSISecurityPolicy.javaScriptOriginGuard + "\nif (location.href !== expectedDocumentURL) { throw new Error('RSI document changed'); }\n" + RSIAccountPageBrowser.prepareWBCCUCheckoutScript,
            arguments: ["checkoutItems": items, "expectedDocumentURL": url.absoluteString,
                        "nativeRsiToken": "fixture-token", "nativeRsiDevice": "fixture-device"],
            in: nil, contentWorld: .page) as? [String: Any])
    }

    func state() async throws -> [String: Any] {
        try #require(try await webView.callAsyncJavaScript("return window.cartFixture;", arguments: [:], in: nil, contentWorld: .page) as? [String: Any])
    }

    func close() {
        webView.stopLoading(); webView.navigationDelegate = nil; webView.removeFromSuperview()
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

    private static let mockFetch = """
    window.cartFixture = { cart: scenario === 'repeat' ? [9001] : ['partial-failure', 'empty'].includes(scenario) ? [] : [8999], anonymousCart: [], authenticated: false,
      clearCalls: 0, verifyCalls: 0, tokenCalls: 0, contextCalls: 0, failedOnce: false, events: [] };
    window.fetch = async (path, options) => {
      const state = window.cartFixture;
      const body = JSON.parse(options.body);
      const response = (payload, status = 200) => ({ ok: status >= 200 && status < 300, status,
        text: async () => JSON.stringify(payload) });
      if (path === '/api/account/v2/setAuthToken') {
        state.events.push('auth');
        if (scenario === 'auth-failure') return response({ success: 0, msg: 'fixture auth failure' });
        state.authenticated = true;
        return response({ success: 1 });
      }
      if (path === '/graphql' && body.operationName === 'ClearCartMutation') {
        state.clearCalls++;
        state.events.push(state.authenticated ? 'clear-authenticated' : 'clear-anonymous');
        if (scenario === 'denied') return response({}, 403);
        const clear = scenario === 'clear-false' ? false : scenario === 'clear-null' ? null : true;
        if (clear === true && scenario !== 'not-empty') {
          if (state.authenticated) state.cart = []; else state.anonymousCart = [];
        }
        return response({ data: { store: { cart: { mutations: { clear }, lineItemsQties: scenario === 'clear-null' ? null : 0 } } },
          ...(scenario === 'clear-errors' ? { errors: [{ message: 'fixture clear failed' }] } : {}) });
      }
      if (path === '/graphql' && body.operationName === 'VerifyWBCCUCartQuery') {
        state.verifyCalls++;
        state.events.push(state.authenticated ? 'verify-authenticated' : 'verify-anonymous');
        if (scenario === 'verify-missing' || (scenario === 'verify-missing-after-clear' && state.clearCalls > 0)) return response({ data: { store: { cart: {} } } });
        const count = scenario === 'verify-null' || (scenario === 'verify-null-after-clear' && state.clearCalls > 0) ? null : scenario === 'verify-false' ? false : state.cart.length;
        return response({ data: { store: { cart: { lineItemsQties: count } } } });
      }
      if (path === '/api/ship-upgrades/setContextToken') {
        state.contextCalls++;
        return response({ success: 1 });
      }
      if (path === '/pledge-store/api/upgrade/v2/graphql') {
        return response({ data: { addToCart: { jwt: String(body.variables.to) } } });
      }
      if (path === '/api/store/v2/cart/token') {
        state.tokenCalls++;
        const sku = Number(body.jwt);
        if (state.cart.includes(sku)) return response({ success: 0, code: 'ErrCartValidation', msg: 'Invalid cart: duplicate item' });
        if (scenario === 'partial-failure' && sku === 9002 && !state.failedOnce) {
          state.failedOnce = true;
          return response({ success: 0, msg: 'fixture partial failure' });
        }
        state.cart.push(sku);
        return response({ success: 1 });
      }
      throw new Error('Unexpected fixture request: ' + path);
    };
    """
}
