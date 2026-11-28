import CoreGraphics

/// Trusted, compiled vector artwork. Coordinates are nose-up and normalized.
struct UnlockShipArtwork {
    enum Detail {
        case capsule(CGRect)
        case ellipse(CGRect)
    }

    let aspectRatio: CGFloat
    let outline: [(CGFloat, CGFloat)]
    let holes: [[(CGFloat, CGFloat)]]
    let revealProfile: [(CGFloat, CGFloat)]
    let details: [Detail]
    let exhausts: [(CGFloat, CGFloat)]

    var revealEdgeFraction: CGFloat { revealProfile.map(\.1).max() ?? 1 }

    func path(in rect: CGRect) -> CGPath {
        let result = CGMutablePath()
        for contour in [outline] + holes {
            for (index, point) in contour.enumerated() {
                let position = map(point, in: rect)
                if index == 0 { result.move(to: position) } else { result.addLine(to: position) }
            }
            result.closeSubpath()
        }
        return result
    }

    func revealMask(in shipRect: CGRect, covering bounds: CGRect) -> CGPath {
        let result = CGMutablePath()
        result.move(to: CGPoint(x: bounds.minX, y: bounds.minY))
        result.addLine(to: CGPoint(x: bounds.maxX, y: bounds.minY))
        // Profiles run left to right along the rear hull between the widest
        // wing points. Forward canards must not punch rectangular windows.
        for point in revealProfile.reversed() { result.addLine(to: map(point, in: shipRect)) }
        result.closeSubpath()
        guard !holes.isEmpty else { return result }
        let voids = CGMutablePath()
        for hole in holes {
            for (index, point) in hole.enumerated() {
                let position = map(point, in: shipRect)
                if index == 0 { voids.move(to: position) } else { voids.addLine(to: position) }
            }
            voids.closeSubpath()
        }
        // Boolean subtraction clears the complete hole even when it straddles
        // the wipe boundary; even-odd appending could fill it again below it.
        return result.subtracting(voids, using: .winding)
    }

    func detailPath(in rect: CGRect) -> CGPath {
        let result = CGMutablePath()
        for detail in details {
            let normalized: CGRect
            switch detail {
            case .capsule(let bounds), .ellipse(let bounds): normalized = bounds
            }
            let bounds = CGRect(x: rect.minX + normalized.minX * rect.width,
                                y: rect.minY + normalized.minY * rect.height,
                                width: normalized.width * rect.width, height: normalized.height * rect.height)
            switch detail {
            case .capsule:
                let radius = min(bounds.width, bounds.height) / 2
                result.addRoundedRect(in: bounds, cornerWidth: radius, cornerHeight: radius)
            case .ellipse: result.addEllipse(in: bounds)
            }
        }
        return result
    }

    private func map(_ point: (CGFloat, CGFloat), in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + point.0 * rect.width, y: rect.minY + point.1 * rect.height)
    }
}

extension UnlockAnimationShip {
    var artwork: UnlockShipArtwork {
        switch self {
        case .arrow: .arrow
        case .gladius: .gladius
        case .hornet: .hornet
        case .sabre: .sabre
        case .vanguard: .vanguard
        case .blade: .blade
        }
    }
}

// Preserve the previously reviewed Arrow geometry and rear-contour reveal.
extension UnlockShipArtwork {
    static let arrow = UnlockShipArtwork(
        aspectRatio: 1000.0 / 676.0,
        outline: [
            (0.526785714, 0.008000000), (0.541666667, 0.048000000), (0.638392857, 0.260000000), (0.758928571, 0.400000000),
            (0.767857143, 0.465000000), (1.000000000, 0.797000000), (1.000000000, 0.846000000), (0.842261905, 0.731000000),
            (0.733630952, 0.765000000), (0.730654762, 0.810000000), (0.846726190, 0.940000000), (0.842261905, 0.991000000),
            (0.651785714, 0.905000000), (0.645833333, 0.742000000), (0.580357143, 0.697000000), (0.568452381, 0.763000000),
            (0.434523810, 0.763000000), (0.424107143, 0.697000000), (0.354166667, 0.742000000), (0.349702381, 0.905000000),
            (0.148809524, 0.991000000), (0.150297619, 0.944000000), (0.269345238, 0.811000000), (0.270833333, 0.766000000),
            (0.165178571, 0.738000000), (0.000000000, 0.850000000), (0.000000000, 0.804000000), (0.232142857, 0.465000000),
            (0.241071429, 0.400000000), (0.361607143, 0.260000000), (0.456845238, 0.048000000), (0.480654762, 0.008000000)
        ],
        holes: [],
        revealProfile: [
            (0.000000000, 0.825000000), (0.165178571, 0.738000000), (0.270833333, 0.766000000), (0.354166667, 0.742000000),
            (0.424107143, 0.697000000), (0.434523810, 0.763000000), (0.568452381, 0.763000000), (0.580357143, 0.697000000),
            (0.645833333, 0.742000000), (0.733630952, 0.765000000), (0.842261905, 0.731000000), (1.000000000, 0.825000000)
        ],
        details: [],
        exhausts: [(0.5, 0.76)]
    )
}
