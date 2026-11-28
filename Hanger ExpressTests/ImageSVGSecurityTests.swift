import Foundation
import Testing
import UIKit
@testable import Hanger_Express

@MainActor @Suite(.serialized, .timeLimit(.minutes(1)))
struct ImageSVGSecurityTests {
    let resources = TestResources()

    @Test func safeSVGStillRendersAndRetinaOutputStaysWithinPixelLimit() async throws {
        let data = Data(#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 50"><path d="M0 0h100v50H0z" fill="red"/></svg>"#.utf8)
        let session = resources.session { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                             headerFields: ["Content-Type": "image/svg+xml"])!, data)
        }
        let store = URLCachedImageStore(cache: URLCache(memoryCapacity: 0, diskCapacity: 0), session: session,
                                       storageDirectoryURL: resources.temporaryDirectory())
        let image = try await store.image(for: URL(string: "https://example.invalid/vector.svg")!, maxRetries: 1)
        let bitmap = try #require(image.cgImage)
        #expect(bitmap.width <= ResourceLimits.outputImageEdge && bitmap.height <= ResourceLimits.outputImageEdge)
        #expect(bitmap.width > 0 && bitmap.height > 0)
        #expect(colorMatches(sampledColor(from: image), UIColor.red))
    }
}
