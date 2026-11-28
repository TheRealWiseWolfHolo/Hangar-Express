import SwiftUI

struct UnlockShipSelectionView: View {
    let settings: AppPrivacySettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(UnlockAnimationShip.allCases) { ship in
            Button {
                settings.setUnlockShip(ship)
                dismiss()
            } label: {
                HStack(spacing: 16) {
                    UnlockShipPreview(ship: ship, color: settings.unlockColor)
                        .frame(width: 44, height: 56)
                        .accessibilityHidden(true)
                    Text(ship.title).foregroundStyle(.primary)
                    Spacer()
                    if ship == settings.unlockShip {
                        Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(ship.title))
            .accessibilityValue(ship == settings.unlockShip ? AppLocalizer.string("Selected") : "")
            .accessibilityIdentifier("unlockShip.option.\(ship.rawValue)")
        }
        .navigationTitle("Unlock Ship")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct UnlockShipPreview: View {
    let ship: UnlockAnimationShip
    let color: UnlockAnimationColor

    var body: some View {
        GeometryReader { proxy in
            let artwork = ship.artwork
            let style = UnlockShipStyle(color: color)
            let height = min(proxy.size.height, proxy.size.width * artwork.aspectRatio)
            let width = height / artwork.aspectRatio
            let rect = CGRect(x: (proxy.size.width - width) / 2, y: (proxy.size.height - height) / 2,
                              width: width, height: height)
            let path = Path(artwork.path(in: rect))
            path.fill(Color(uiColor: UnlockShipStyle.hull), style: FillStyle(eoFill: true))
                .overlay {
                    path.stroke(Color(uiColor: style.edge), lineWidth: 1)
                        .shadow(color: Color(uiColor: style.glow).opacity(0.8), radius: 2)
                }
        }
    }
}
