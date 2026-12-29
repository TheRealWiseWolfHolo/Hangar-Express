import Foundation

/// Public calendar metadata only. The app owns the origin, browser behavior and claim checks.
nonisolated struct RewardEvent: Identifiable, Hashable, Sendable {
    let article: String
    let title: String
    let chineseTitle: String?
    let firstGiftAt: Date
    let giftCount: Int
    let endsAt: Date
    let delayedDays: Set<Int>

    var id: String { article }
    var days: ClosedRange<Int> { 1...giftCount }
    var displayTitle: String { AppLocalizer.usesChinese ? chineseTitle ?? title : title }
    var url: URL {
        URL(string: "https://robertsspaceindustries.com/en/comm-link/transmission/")!
            .appendingPathComponent(article)
    }

    func releaseDate(day: Int) -> Date {
        firstGiftAt.addingTimeInterval(Double(day - 1) * 86_400)
    }

    func isActive(at date: Date) -> Bool {
        firstGiftAt <= date && date < endsAt
    }

    // The 2956 widget expires January 11 at 20:00 UTC, after the final gift release.
    static let luminalia = RewardEvent(article: "21461-Luminalia-2956", title: "Luminalia 2956",
                                      chineseTitle: "2956 光灯节", firstGiftAt: Date(timeIntervalSince1970: 1_796_918_400),
                                      giftCount: 13, endsAt: Date(timeIntervalSince1970: 1_799_697_600), delayedDays: [7])

    private struct Feed: Decodable {
        struct Entry: Decodable {
            let article: String
            let chineseTitle: String?
            let firstGiftAt: Date
            let giftCount: Int
            let endsAt: Date?
            let delayedDays: [Int]?
        }
        let schemaVersion: Int
        let events: [Entry]
    }

    static func decode(_ data: Data) throws -> [RewardEvent] {
        try BoundedJSON.validate(data, maximumBytes: 16_384, maximumTokens: 1024, maximumStringBytes: 512)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let feed = try decoder.decode(Feed.self, from: data)
        guard feed.schemaVersion == 1, feed.events.count <= 12 else { throw ResourceLimitError.invalidContent }
        var articles = Set<String>()
        return try feed.events.map { entry in
            let parts = entry.article.split(separator: "-", omittingEmptySubsequences: false)
            let delayed = entry.delayedDays ?? []
            guard entry.article.utf8.count <= 120,
                  entry.article.wholeMatch(of: #/[1-9][0-9]{0,8}(-[A-Za-z0-9]+)+/#) != nil,
                  let number = parts.first, articles.insert(String(number)).inserted,
                  (1...31).contains(entry.giftCount),
                  delayed.allSatisfy({ (1...entry.giftCount).contains($0) }),
                  Set(delayed).count == delayed.count else { throw ResourceLimitError.invalidContent }
            if let translated = entry.chineseTitle {
                guard (1...80).contains(translated.count),
                      translated.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == " " }),
                      !translated.trimmingCharacters(in: .whitespaces).isEmpty else { throw ResourceLimitError.invalidContent }
            }
            // Older feeds omit the end. Allow a full day for the final gift.
            let lastGiftAt = entry.firstGiftAt.addingTimeInterval(Double(entry.giftCount - 1) * 86_400)
            let endsAt = entry.endsAt ?? (entry.article == luminalia.article
                ? luminalia.endsAt : lastGiftAt.addingTimeInterval(86_400))
            guard endsAt > lastGiftAt else { throw ResourceLimitError.invalidContent }
            return RewardEvent(article: entry.article, title: parts.dropFirst().joined(separator: " "),
                               chineseTitle: entry.chineseTitle, firstGiftAt: entry.firstGiftAt,
                               giftCount: entry.giftCount, endsAt: endsAt, delayedDays: Set(delayed))
        }
    }
}

nonisolated enum RewardEventCatalog {
    static func sections(_ events: [RewardEvent], at date: Date) -> (active: [RewardEvent], past: [RewardEvent]) {
        let active = events.filter { $0.isActive(at: date) }
        let past = events.filter { $0.endsAt <= date }.sorted { $0.endsAt > $1.endsAt }
        return (active, past)
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 8
        return URLSession(configuration: config)
    }()

    static func load() async throws -> [RewardEvent] {
        #if HANGAR_BENCHMARKS
        if ProcessInfo.processInfo.environment["HANGAR_REWARDS_FIXTURE"] == "1" {
            let now = Date.now
            let luminalia = RewardEvent.luminalia
            let current = RewardEvent(article: luminalia.article, title: luminalia.title,
                                      chineseTitle: luminalia.chineseTitle, firstGiftAt: now.addingTimeInterval(-8 * 86_400),
                                      giftCount: 13, endsAt: now.addingTimeInterval(5 * 86_400), delayedDays: [7])
            let past = RewardEvent(article: "10000-Winter-2955", title: "Winter 2955",
                                   chineseTitle: "2955 冬季活动", firstGiftAt: now.addingTimeInterval(-30 * 86_400),
                                   giftCount: 13, endsAt: now.addingTimeInterval(-17 * 86_400), delayedDays: [])
            return [past, current]
        }
        #endif
        guard let base = RemoteServiceConfiguration.live.referralRewardsBaseURL else {
            throw ResourceLimitError.invalidContent
        }
        return try await load(from: base, session: session)
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func load(from base: URL, session: URLSession) async throws -> [RewardEvent] {
        guard base.scheme == "https", base.host != nil, base.user == nil, base.password == nil,
              base.query == nil, base.fragment == nil else { throw ResourceLimitError.invalidContent }
        let url = base.appendingPathComponent("event-rewards.json")
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        let (data, response) = try await BoundedHTTP.data(for: request, session: session,
            delegate: NoRedirect(), maximumBytes: 16_384, content: .json)
        guard response.url == url, (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw ResourceLimitError.invalidContent
        }
        return try RewardEvent.decode(data)
    }
}
