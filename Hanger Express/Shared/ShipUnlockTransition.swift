import UIKit

struct UnlockShipStyle {
    static let hull = UIColor(white: 0.025, alpha: 1)
    static let inset = UIColor(white: 0.015, alpha: 1)
    let edge: UIColor
    let glow: UIColor
    let detailEdge: UIColor

    init(color: UnlockAnimationColor) {
        edge = color.uiColor
        glow = UIColor(red: color.red * 0.78, green: color.green * 0.78, blue: color.blue * 0.78, alpha: 1)
        detailEdge = UIColor(red: color.red * 0.68, green: color.green * 0.68, blue: color.blue * 0.68, alpha: 1)
    }
}

extension UnlockAnimationColor {
    var uiColor: UIColor { UIColor(red: red, green: green, blue: blue, alpha: 1) }

    init(uiColor: UIColor) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { self = .white; return }
        self.init(red: Double(red), green: Double(green), blue: Double(blue))
    }
}

/// Opaque ahead of the selected ship, clear through its wing and tail cutouts.
/// Prepared hidden while locked; displayed only after successful authentication.
@MainActor final class ShipUnlockTransitionView: UIView {
    static let duration: TimeInterval = 0.85
    private let artwork: UnlockShipArtwork
    private let curtain = UIView()
    private let curtainMask = CAShapeLayer()
    private let flight = UIView()
    private let silhouette = CAShapeLayer()
    private let details = CAShapeLayer()
    private let detailMask = CAShapeLayer()
    private var wakes: [CAGradientLayer] = []
    private var geometryBounds: CGRect?
    private var geometryScale: CGFloat?

    init(frame: CGRect, reduceMotion: Bool, ship: UnlockAnimationShip, color: UnlockAnimationColor = .white) {
        artwork = ship.artwork
        super.init(frame: frame)
        let style = UnlockShipStyle(color: color)
        backgroundColor = .clear
        isAccessibilityElement = true
        accessibilityLabel = AppLocalizer.string("Hangar Express")
        accessibilityValue = ship.title
        accessibilityIdentifier = "privacy.unlockTransition"
        curtain.backgroundColor = .black
        curtainMask.fillColor = UIColor.black.cgColor
        curtain.layer.mask = curtainMask
        addSubview(curtain)
        guard !reduceMotion else { return }
        addSubview(flight)
        for _ in artwork.exhausts {
            let wake = CAGradientLayer()
            wake.colors = [style.edge.withAlphaComponent(0.5).cgColor,
                           style.glow.withAlphaComponent(0.08).cgColor,
                           UIColor.clear.cgColor]
            wake.locations = [0, 0.25, 1]
            wake.startPoint = CGPoint(x: 0.5, y: 0)
            wake.endPoint = CGPoint(x: 0.5, y: 1)
            flight.layer.addSublayer(wake)
            wakes.append(wake)
        }
        flight.layer.addSublayer(silhouette)
        flight.layer.addSublayer(details)
        silhouette.fillRule = .evenOdd
        silhouette.fillColor = UnlockShipStyle.hull.cgColor
        silhouette.strokeColor = style.edge.cgColor
        silhouette.lineWidth = 1.5
        silhouette.shadowColor = style.glow.cgColor
        silhouette.shadowRadius = 14
        silhouette.shadowOpacity = 0.85
        silhouette.shadowOffset = .zero
        details.fillColor = UnlockShipStyle.inset.cgColor
        details.strokeColor = style.detailEdge.cgColor
        details.lineWidth = 0.7
        detailMask.fillRule = .evenOdd
        detailMask.fillColor = UIColor.black.cgColor
        details.mask = detailMask
        layoutIfNeeded()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = max(1, traitCollection.displayScale)
        guard geometryBounds != bounds || geometryScale != scale else { return }
        geometryBounds = bounds
        geometryScale = scale
        let width = bounds.width, height = width * artwork.aspectRatio
        flight.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        silhouette.frame = flight.bounds
        silhouette.path = artwork.path(in: flight.bounds)
        silhouette.shadowPath = silhouette.path
        let noseOffset = height / 2 - (silhouette.path?.boundingBoxOfPath.minY ?? 0)
        flight.center = CGPoint(x: bounds.midX, y: bounds.height + noseOffset - 8)
        let shipRect = CGRect(x: 0, y: flight.center.y - height / 2, width: width, height: height)
        let revealEdgeY = shipRect.minY + height * artwork.revealEdgeFraction
        curtain.bounds = CGRect(x: 0, y: 0, width: width, height: revealEdgeY)
        curtain.center = CGPoint(x: bounds.midX, y: revealEdgeY / 2)
        curtainMask.frame = curtain.bounds
        curtainMask.contentsScale = scale
        curtainMask.path = artwork.revealMask(in: shipRect, covering: curtain.bounds)
        details.frame = flight.bounds
        details.path = artwork.detailPath(in: flight.bounds)
        detailMask.frame = flight.bounds
        detailMask.path = silhouette.path
        let wakeWidth = width * (wakes.count == 1 ? 0.11 : 0.07)
        for (wake, exhaust) in zip(wakes, artwork.exhausts) {
            wake.frame = CGRect(x: width * exhaust.0 - wakeWidth / 2, y: height * exhaust.1,
                                width: wakeWidth, height: height * 0.9)
        }
        CATransaction.commit()
    }

    func reveal(reduceMotion: Bool, progress: CGFloat = 1) {
        if reduceMotion {
            alpha = 1 - progress
        } else {
            let movement = CGAffineTransform(translationX: 0, y: -(flight.center.y + flight.bounds.height * 0.65) * progress)
            flight.transform = movement
            curtain.transform = movement
        }
    }
}
