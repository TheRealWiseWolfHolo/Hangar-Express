import SwiftUI

struct UnlockColorSelectionView: View {
    let settings: AppPrivacySettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(UnlockColorPreset.allCases) { preset in
            Button {
                settings.setUnlockColor(preset.color)
                dismiss()
            } label: {
                HStack(spacing: 16) {
                    UnlockShipPreview(ship: settings.unlockShip, color: preset.color)
                        .frame(width: 44, height: 48)
                        .accessibilityHidden(true)
                    Text(preset.title).foregroundStyle(.primary)
                    Spacer()
                    if settings.unlockColor == preset.color {
                        Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel(preset.title)
            .accessibilityValue(settings.unlockColor == preset.color ? AppLocalizer.string("Selected") : "")
            .accessibilityIdentifier("unlockColor.option.\(preset.rawValue)")
        }
        .navigationTitle("Unlock Color")
        .navigationBarTitleDisplayMode(.inline)
    }
}
