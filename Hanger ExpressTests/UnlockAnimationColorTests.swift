import UIKit
import Testing
@testable import Hanger_Express

@MainActor @Suite(.timeLimit(.minutes(1)))
struct UnlockAnimationColorTests {
    @Test func malformedStoredColorsFallBackAndFiniteComponentsAreBounded() throws {
        for hex in ["", "FFF", "#FFFFFF", "FFFFFFFF", "-00001", "GGGGGG", "１２３４５６"] {
            #expect(UnlockAnimationColor(hex: hex) == nil)
        }
        #expect(try #require(UnlockAnimationColor(hex: "a0b1c2")).hex == "A0B1C2")
        #expect(UnlockAnimationColor(red: -1, green: 2, blue: 0.5).hex == "00FF80")
        for value in [Double.nan, .infinity, -.infinity] {
            #expect(UnlockAnimationColor(red: value, green: 0, blue: 0) == .white)
            #expect(UnlockAnimationColor(red: 0, green: value, blue: 0) == .white)
            #expect(UnlockAnimationColor(red: 0, green: 0, blue: value) == .white)
        }
    }

    @Test func nativeColorRoundTripKeepsRGBAndDiscardsOpacity() throws {
        let color = try #require(UnlockAnimationColor(hex: "40C9FF"))
        #expect(UnlockAnimationColor(uiColor: color.uiColor) == color)
        let translucent = color.uiColor.withAlphaComponent(0.2)
        #expect(UnlockAnimationColor(uiColor: translucent) == color)
        #expect(color.uiColor.cgColor.alpha == 1)
        #expect(UnlockShipStyle(color: color).edge == color.uiColor)
    }
}
