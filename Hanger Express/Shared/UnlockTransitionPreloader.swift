import UIKit

/// Owns only hidden procedural graphics, never account screenshots or credentials.
/// Taking a prepared view does not display it or authorize an unlock.
@MainActor final class UnlockTransitionPreloader {
    private struct Key: Equatable {
        let bounds: CGRect
        let scale: CGFloat
        let ship: UnlockAnimationShip
        let color: UnlockAnimationColor
        let reduceMotion: Bool
    }

    private var key: Key?
    private var preparedView: ShipUnlockTransitionView?

    func prepare(in container: UIView, ship: UnlockAnimationShip, reduceMotion: Bool, color: UnlockAnimationColor = .white) -> ShipUnlockTransitionView {
        let requested = Key(bounds: container.bounds, scale: max(1, container.traitCollection.displayScale),
                            ship: ship, color: color, reduceMotion: reduceMotion)
        if key == requested, let preparedView, preparedView.superview === container { return preparedView }
        discard()
        let view = ShipUnlockTransitionView(frame: container.bounds, reduceMotion: reduceMotion, ship: ship, color: color)
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.isHidden = true
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        view.accessibilityIdentifier = nil
        container.insertSubview(view, at: 0)
        // Build hull/detail paths, boolean cutout masks, shadows and exhaust
        // layers with the real window traits before authentication completes.
        view.setNeedsLayout()
        view.layoutIfNeeded()
        view.layer.displayIfNeeded()
        key = requested
        preparedView = view
        return view
    }

    func take(in container: UIView, ship: UnlockAnimationShip, reduceMotion: Bool, color: UnlockAnimationColor = .white) -> ShipUnlockTransitionView {
        let view = prepare(in: container, ship: ship, reduceMotion: reduceMotion, color: color)
        key = nil
        preparedView = nil
        return view
    }

    func discard() {
        preparedView?.removeFromSuperview()
        preparedView = nil
        key = nil
    }
}
