import CoreGraphics
import Testing
@testable import Hanger_Express

@MainActor @Suite(.timeLimit(.minutes(1)))
struct UnlockShipArtworkTests {
    @Test(arguments: UnlockAnimationShip.allCases)
    func silhouettesFitAndRevealMasksClearTheirHollowAreas(_ ship: UnlockAnimationShip) throws {
        let art = ship.artwork
        #expect(art.aspectRatio.isFinite && art.aspectRatio > 0)
        let rect = CGRect(x: 7, y: 100, width: 360, height: 360 * art.aspectRatio)
        let hull = art.path(in: rect)
        #expect(abs(hull.boundingBoxOfPath.minX - rect.minX) < 0.001)
        #expect(abs(hull.boundingBoxOfPath.maxX - rect.maxX) < 0.001)
        let mask = art.revealMask(in: rect, covering: CGRect(x: 7, y: 0, width: 360, height: rect.maxY))
        #expect(mask.contains(CGPoint(x: rect.midX, y: 1)))
        #expect(!mask.contains(CGPoint(x: rect.midX, y: rect.maxY + 1)))
        #expect(art.revealProfile.first?.0 == 0 && art.revealProfile.last?.0 == 1)
        for (a, b) in zip(art.revealProfile, art.revealProfile.dropFirst()) { #expect(a.0 <= b.0) }
        for point in art.outline + art.revealProfile + art.holes.flatMap({ $0 }) {
            #expect(point.0.isFinite && point.1.isFinite)
            #expect((0...1).contains(point.0) && (0...1).contains(point.1))
        }
        for hole in art.holes {
            let void = CGMutablePath()
            void.addLines(between: hole.map { CGPoint(x: $0.0, y: $0.1) })
            void.closeSubpath()
            let box = void.boundingBoxOfPath
            var samples = 0
            for row in 0..<40 {
                for column in 0..<40 {
                    let point = CGPoint(x: box.minX + box.width * (CGFloat(column) + 0.5) / 40,
                                        y: box.minY + box.height * (CGFloat(row) + 0.5) / 40)
                    if void.contains(point) {
                        samples += 1
                        let mapped = CGPoint(x: rect.minX + point.x * rect.width, y: rect.minY + point.y * rect.height)
                        #expect(!hull.contains(mapped, using: .evenOdd), "A ship cutout must remain transparent.")
                        #expect(!mask.contains(mapped), "The complete cutout must stay clear, including across the wipe boundary.")
                    }
                }
            }
            #expect(samples > 0)
        }
    }

    @Test func gladiusCanardsDoNotRevealRectangularWindowsAheadOfTheMainWings() {
        let art = UnlockAnimationShip.gladius.artwork
        let rect = CGRect(x: 0, y: 100, width: 400, height: 400 * art.aspectRatio)
        let forwardAir = CGPoint(x: 0.3 * rect.width, y: rect.minY + 0.45 * rect.height)
        #expect(!art.path(in: rect).contains(forwardAir, using: .evenOdd))
        let mask = art.revealMask(in: rect, covering: CGRect(x: 0, y: 0, width: 400, height: rect.maxY))
        #expect(mask.contains(forwardAir))
    }
}
