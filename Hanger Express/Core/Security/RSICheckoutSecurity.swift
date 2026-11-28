import Foundation

nonisolated enum RSICheckoutSourceOrigin {
    /// An initial about:blank/opaque frame can have no usable scheme or host.
    /// URLComponents setters trap on invalid values, so never pass them raw
    /// WebKit origin fields. This conversion grants no origin trust by itself.
    static func url(scheme: String, host: String, port: Int) -> URL? {
        let scheme = scheme.lowercased()
        let host = host.lowercased()
        guard scheme == "https", !host.isEmpty,
              !host.hasPrefix("."), !host.hasSuffix("."), !host.contains(".."),
              host.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 }),
              (0...65_535).contains(port) else { return nil }
        let portSuffix = port == 0 ? "" : ":\(port)"
        guard let url = URL(string: "https://\(host)\(portSuffix)"),
              url.host?.lowercased() == host, url.user == nil, url.password == nil else { return nil }
        return url
    }
}

nonisolated enum RSICheckoutNavigationPolicy {
    enum Decision { case inApp, external, cancel }

    static func decision(for url: URL?, isMainFrame: Bool, isUserLink: Bool = false, sourceOrigin: URL? = nil) -> Decision {
        guard let url, let scheme = url.scheme?.lowercased(), url.user == nil, url.password == nil else { return .cancel }
        // The destination frame does not identify who initiated a wallet launch.
        if walletSchemes.contains(scheme) {
            return isPaymentAppSource(sourceOrigin) ? .external : .cancel
        }
        if !isMainFrame {
            return scheme == "https" || url.absoluteString == "about:blank" ? .inApp : .cancel
        }
        if RSISecurityPolicy.isTrustedOrigin(url) { return .inApp }
        if scheme == "https", let host = url.host?.lowercased(), url.port == nil || url.port == 443 {
            if isEmbeddedPaymentHost(host) { return .inApp }
            if isUserLink || externalPaymentDomains.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return .external }
        }
        if scheme == "paypal" { return .external }
        return .cancel
    }

    static func allowsResponse(for url: URL?, isMainFrame: Bool) -> Bool {
        !isMainFrame || decision(for: url, isMainFrame: true) == .inApp
    }

    static func canTryWalletUniversalLink(_ url: URL, sourceOrigin: URL?, httpMethod: String?) -> Bool {
        guard httpMethod == "GET", isPaymentAppSource(sourceOrigin),
              url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        return walletLinkHosts.contains(host)
    }

    static func isPaymentAppSource(_ url: URL?) -> Bool {
        if RSISecurityPolicy.isTrustedOrigin(url) { return true }
        guard let url, url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        return isEmbeddedPaymentHost(host)
    }

    private static func isEmbeddedPaymentHost(_ host: String) -> Bool {
        hostedCheckoutHosts.contains(host)
            || embeddedPaymentDomains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    private static let walletSchemes: Set<String> = ["alipays", "alipay", "weixin", "wechat"]
    private static let walletLinkHosts: Set<String> = ["ds.alipay.com", "ulink.alipay.com", "wx.tenpay.com", "pay.weixin.qq.com"]
    // Exact production hosts for the payment processors RSI documents.
    private static let hostedCheckoutHosts: Set<String> = ["checkoutshopper-live.adyen.com", "checkoutshopper-live-us.adyen.com",
        "checkoutshopper-live-au.adyen.com", "checkoutshopper-live-nea.adyen.com", "checkoutshopper-live-in.adyen.com",
        "live.adyen.com", "checkout.stripe.com", "hooks.stripe.com", "pm-redirects.stripe.com"]

    // Browsing permission does not grant native RSI credentials or automation.
    private static let embeddedPaymentDomains: Set<String> = ["alipay.com", "alipay.hk", "alipayobjects.com",
        "tenpay.com", "wechatpay.com", "wechatpay.cn", "wechatpay.com.cn", "pay.weixin.qq.com"]
    private static let externalPaymentDomains: Set<String> = ["paypal.com", "paypalobjects.com", "unionpay.com", "95516.com"]
}

nonisolated enum RSICheckoutBridgePolicy {
    enum Event: Equatable { case log(String), confirmation(URL) }

    static func event(body: Any, isMainFrame: Bool, senderOrigin: URL?, frameURL: URL?, currentURL: URL?,
                      checkoutID: String, documentID: String) -> Event? {
        guard isMainFrame, RSISecurityPolicy.sameOrigin(senderOrigin, currentURL),
              RSISecurityPolicy.sameOrigin(frameURL, currentURL),
              RSISecurityPolicy.isCheckoutURL(currentURL),
              let value = body as? [String: Any], value.count == 4,
              value["checkoutID"] as? String == checkoutID,
              value["documentID"] as? String == documentID,
              let kind = value["kind"] as? String else { return nil }
        switch kind {
        case "log":
            guard let message = value["message"] as? String, message.utf8.count <= 2_048 else { return nil }
            return .log(message)
        case "confirmation":
            guard let raw = value["url"] as? String, raw.utf8.count <= 2_048, let url = URL(string: raw),
                  RSISecurityPolicy.isCheckoutConfirmationURL(url),
                  url == currentURL, url == frameURL else { return nil }
            return .confirmation(url)
        default: return nil
        }
    }
}
