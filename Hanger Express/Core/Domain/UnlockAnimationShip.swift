import Foundation

enum UnlockAnimationShip: String, CaseIterable, Identifiable, Sendable {
    case arrow
    case gladius
    case hornet = "hornet-mk-ii"
    case sabre
    case vanguard = "vanguard-warden"
    case blade

    var id: String { rawValue }

    var title: String {
        switch self {
        case .arrow: AppLocalizer.string("Arrow")
        case .gladius: AppLocalizer.string("Gladius")
        case .hornet: AppLocalizer.string("F7C Hornet Mk II")
        case .sabre: AppLocalizer.string("Sabre")
        case .vanguard: AppLocalizer.string("Vanguard Warden")
        case .blade: AppLocalizer.string("Esperia Blade")
        }
    }
}
