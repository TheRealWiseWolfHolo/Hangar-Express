import UIKit
import Testing
@testable import Hanger_Express

@MainActor @Suite(.timeLimit(.minutes(1)))
struct UnlockTransitionPreloaderTests {
    @Test func preparedGraphicsStayHiddenAndAreTransferredWithoutRecreation() {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let preloader = UnlockTransitionPreloader()
        let prepared = preloader.prepare(in: container, ship: .arrow, reduceMotion: false)
        #expect(prepared.superview === container)
        #expect(prepared.isHidden && !prepared.isUserInteractionEnabled)
        #expect(!prepared.isAccessibilityElement && prepared.accessibilityElementsHidden)
        #expect(prepared.accessibilityIdentifier == nil)
        #expect(preloader.prepare(in: container, ship: .arrow, reduceMotion: false) === prepared)
        let taken = preloader.take(in: container, ship: .arrow, reduceMotion: false)
        #expect(taken === prepared)
        // Consuming graphics is not permission to show them or unlock anything.
        #expect(taken.isHidden && !taken.isUserInteractionEnabled && !taken.isAccessibilityElement)
        preloader.discard()
        #expect(taken.superview === container)
        taken.removeFromSuperview()
    }

    @Test func changedShipSizeMotionOrSceneInvalidatesThePreparedView() {
        let first = UIView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let preloader = UnlockTransitionPreloader()
        let arrow = preloader.prepare(in: first, ship: .arrow, reduceMotion: false)
        let gladius = preloader.prepare(in: first, ship: .gladius, reduceMotion: false)
        #expect(gladius !== arrow && arrow.superview == nil)
        let reduced = preloader.prepare(in: first, ship: .gladius, reduceMotion: true)
        #expect(reduced !== gladius && gladius.superview == nil)
        first.bounds.size = CGSize(width: 874, height: 402)
        let resized = preloader.prepare(in: first, ship: .gladius, reduceMotion: true)
        #expect(resized !== reduced && reduced.superview == nil)
        let second = UIView(frame: first.bounds)
        let moved = preloader.prepare(in: second, ship: .gladius, reduceMotion: true)
        #expect(moved !== resized && resized.superview == nil && moved.superview === second)
        preloader.discard()
        #expect(moved.superview == nil)
    }

    @Test func changedColorRebuildsHiddenGraphicsAndReusesTheNewPalette() throws {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let preloader = UnlockTransitionPreloader()
        let white = preloader.prepare(in: container, ship: .blade, reduceMotion: false)
        let cyan = try #require(UnlockAnimationColor(hex: "40C9FF"))
        let colored = preloader.prepare(in: container, ship: .blade, reduceMotion: false, color: cyan)
        #expect(colored !== white && white.superview == nil)
        #expect(colored.isHidden && !colored.isUserInteractionEnabled && !colored.isAccessibilityElement)
        #expect(preloader.take(in: container, ship: .blade, reduceMotion: false, color: cyan) === colored)
        colored.removeFromSuperview()
    }
}
