import Foundation
import Testing
import UIKit
@testable import Hanger_Express

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ResourceSecurityTests {
    let resources = TestResources()

    @Test(arguments: [nil, "1", "4096"] as [String?])
    func transferRejectsOversizeRegardlessOfDeclaredLength(_ length: String?) async throws {
        let session = resources.session { request in
            let headers = length.map { ["Content-Length": $0] }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: headers)!, Data(repeating: 65, count: 2_048))
        }
        do {
            _ = try await BoundedHTTP.data(for: URLRequest(url: URL(string: "https://example.invalid/large")!),
                session: session, maximumBytes: 1_024)
            Issue.record("Oversized response accepted")
        } catch { #expect(error as? ResourceLimitError == .tooLarge) }
    }

    @Test func boundedTransferKeepsCallerHeadersAndRejectsWrongContentType() async throws {
        let session = resources.session { request in
            #expect(request.value(forHTTPHeaderField: "X-Fixture") == "owned-request")
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                headerFields: ["Content-Type": "text/html"])!, Data("<html>Wrong feed</html>".utf8))
        }
        var request = URLRequest(url: URL(string: "https://example.invalid/feed")!)
        request.setValue("owned-request", forHTTPHeaderField: "X-Fixture")
        do {
            _ = try await BoundedHTTP.data(for: request, session: session, content: .json)
            Issue.record("HTML accepted as a feed")
        } catch { #expect(error as? ResourceLimitError == .invalidContent) }
    }

    @Test func cancellingBoundedRequestCancelsTheUnderlyingTransfer() async throws {
        let arrived = TestGate(), release = TestGate()
        defer { Task { await release.open() } }
        let session = resources.session { _ in
            await arrived.open(); try await release.wait()
            throw URLError(.cancelled)
        }
        let task = Task {
            try await BoundedHTTP.data(for: URLRequest(url: URL(string: "https://example.invalid/pending")!), session: session)
        }
        try await arrived.wait()
        task.cancel()
        do { _ = try await task.value; Issue.record("Cancelled transfer completed") }
        catch { #expect(error is CancellationError || (error as? URLError)?.code == .cancelled) }
    }

    @Test func fileAndJSONLimitsRejectLargeOrDeepDataBeforeDecoding() throws {
        let file = resources.temporaryDirectory()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 65, count: 2_048).write(to: file)
        #expect(throws: ResourceLimitError.self) { try BoundedFile.read(file, maximumBytes: 1_024) }
        #expect(throws: ResourceLimitError.self) {
            try BoundedJSON.validate(Data((String(repeating: "[", count: 65) + "0" + String(repeating: "]", count: 65)).utf8))
        }
        try BoundedJSON.validate(Data(#"{"items":["valid",1,true,null]}"#.utf8))
    }

    @Test func eventCalendarRejectsAnOversizedLegacyDiskCache() async throws {
        let root = resources.temporaryDirectory()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("events.json")
        try Data(repeating: 32, count: ResourceLimits.jsonBytes + 1).write(to: file)
        let session = resources.session { _ in throw URLError(.notConnectedToInternet) }
        let client = HostedEventCalendarClient(urlSession: session, feedURLs: [], cacheURL: file)
        #expect(await client.cachedFeed() == nil)
    }

    @Test func rasterAndOutputDimensionsAreBounded() throws {
        try RemoteImagePolicy.validate(makeSolidImageData(color: .red))
        for size in [CGSize(width: 100_000, height: 100_000), CGSize(width: 16_384, height: 16_384),
                     CGSize(width: CGFloat.infinity, height: 1), CGSize(width: -1, height: 1)] {
            #expect(throws: ResourceLimitError.self) {
                try RemoteImagePolicy.validateDimensions(width: size.width, height: size.height)
            }
        }
        let output = RemoteImagePolicy.outputSize(CGSize(width: 40_000, height: 20_000))
        #expect(output == CGSize(width: 2_048, height: 1_024))
        #expect(RemoteImagePolicy.outputSize(CGSize(width: CGFloat.infinity, height: CGFloat.nan)).width.isFinite)
    }

    @Test func svgRejectsExternalResourcesCyclesAndRenderingAmplification() throws {
        let valid = #"<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50" viewBox="0 0 100 50"><path d="M0 0h100v50H0z" fill="red"/></svg>"#
        try RemoteImagePolicy.validate(Data(valid.utf8))
        for body in [#"<image href="https://attacker.invalid/pixel"/>"#,
                     #"<script>alert(1)</script>"#,
                     #"<style><![CDATA[path { f\69lter: blur(100px) }]]></style>"#,
                     #"<style>path { filter/**/:blur(100px) }</style>"#,
                     #"<style>path { f&#105;lter:blur(100px) }</style>"#,
                     ##"<mask id="m"><path mask="url(#m)"/></mask>"##,
                     #"<path fill="url(https://attacker.invalid/a)"/>"#,
                     ##"<g id="loop"><use href="#loop"/></g>"##,
                     #"<path style="filter:blur(99999px)" d="M0 0h1v1z"/>"#] {
            #expect(throws: ResourceLimitError.self) {
                try RemoteImagePolicy.validate(Data("<svg>\(body)</svg>".utf8))
            }
        }
        try RemoteImagePolicy.validate(Data(##"<svg><style>.a { fill:red }</style><defs><linearGradient id="g"><stop offset="0" stop-color="red"/></linearGradient></defs><path class="a" fill="url(#g)" d="M0 0h1v1z"/></svg>"##.utf8))
        let repeatedPaint = String(repeating: "url(#x) ", count: 3_000)
        let groups = (0..<8).map { "<g id=\"group\($0)\">" }.joined()
        let nested = groups + "<path fill=\"\(repeatedPaint)\"/>" + String(repeating: "</g>", count: 8)
        #expect(throws: ResourceLimitError.self) {
            try RemoteImagePolicy.validate(Data("<svg>\(nested)</svg>".utf8))
        }
        var body = #"<g id="a0"><path d="M0 0h1v1z"/></g>"#
        for i in 1...18 { body += "<g id=\"a\(i)\"><use href=\"#a\(i-1)\"/><use href=\"#a\(i-1)\"/></g>" }
        body += "<use href=\"#a18\"/>"
        #expect(throws: ResourceLimitError.self) { try RemoteImagePolicy.validate(Data("<svg>\(body)</svg>".utf8)) }
    }

    @Test func diskBudgetEvictsOldEntriesAndHandlesExistingCaches() throws {
        let root = resources.temporaryDirectory()
        var budget = CacheDiskBudget(directory: root, maximumBytes: 8_192)
        let a = root.appendingPathComponent("a"), b = root.appendingPathComponent("b"), c = root.appendingPathComponent("c")
        try budget.write(Data(repeating: 1, count: 100), to: a)
        try budget.write(Data(repeating: 2, count: 100), to: b)
        try budget.write(Data(repeating: 3, count: 100), to: c)
        #expect(!FileManager.default.fileExists(atPath: a.path))
        #expect(try Data(contentsOf: b).first == 2)
        #expect(try Data(contentsOf: c).first == 3)
        try Data(repeating: 0, count: 16_384).write(to: root.appendingPathComponent("legacy-large"))
        budget.invalidateIndex()
        try budget.enforce()
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("legacy-large").path))
    }

    @Test func cancelledResourceWaiterDoesNotConsumeTheNextPermit() async throws {
        let gate = ResourceGate(limit: 1)
        try await gate.acquire()
        let waiting = Task { try await gate.acquire() }
        waiting.cancel()
        do { try await waiting.value; Issue.record("Cancelled wait acquired a permit") }
        catch { #expect(error is CancellationError) }
        await gate.release()
        try await gate.acquire()
        await gate.release()
    }
}
