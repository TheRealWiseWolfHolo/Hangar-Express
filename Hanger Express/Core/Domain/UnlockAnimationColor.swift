import Foundation

/// Opaque sRGB stored as six hex digits; independent of appearance or account.
struct UnlockAnimationColor: Equatable, Sendable {
    private let rgb: UInt32
    static let white = UnlockAnimationColor(rgb: 0xF5F5F5)

    private init(rgb: UInt32) { self.rgb = rgb }

    init?(hex: String) {
        guard hex.utf8.count == 6,
              hex.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }),
              let value = UInt32(hex, radix: 16) else { return nil }
        rgb = value
    }

    init(red: Double, green: Double, blue: Double) {
        guard red.isFinite, green.isFinite, blue.isFinite else { self = .white; return }
        func component(_ value: Double) -> UInt32 { UInt32((min(1, max(0, value)) * 255).rounded()) }
        rgb = component(red) << 16 | component(green) << 8 | component(blue)
    }

    var red: Double { Double((rgb >> 16) & 255) / 255 }
    var green: Double { Double((rgb >> 8) & 255) / 255 }
    var blue: Double { Double(rgb & 255) / 255 }
    var hex: String { String(format: "%06X", rgb) }
}

enum UnlockColorPreset: String, CaseIterable, Identifiable, Sendable {
    case white, cyan, blue, purple, pink, red, orange, green

    var id: String { rawValue }
    var title: String { AppLocalizer.string(rawValue.capitalized) }
    var color: UnlockAnimationColor {
        switch self {
        case .white: .white
        case .cyan: UnlockAnimationColor(red: 0.2, green: 0.85, blue: 0.9)
        case .blue: UnlockAnimationColor(red: 50.0 / 255, green: 155.0 / 255, blue: 245.0 / 255)
        case .purple: UnlockAnimationColor(red: 0.68, green: 0.49, blue: 1)
        case .pink: UnlockAnimationColor(red: 0.97, green: 0.5, blue: 0.71)
        case .red: UnlockAnimationColor(red: 1, green: 0.25, blue: 0.25)
        case .orange: UnlockAnimationColor(red: 1, green: 0.68, blue: 0.36)
        case .green: UnlockAnimationColor(red: 0.4, green: 0.85, blue: 0.54)
        }
    }
}
