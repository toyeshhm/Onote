import LectureKit
import SwiftUI

/// The app's bordered button: `wash` inside a `plate` rule, cornered like the
/// folder it sits in.
///
/// Not `.borderedProminent`, which would paint the system accent into the palette.
/// Reduce Motion is a parameter because `@Environment` inside a style reads the
/// default.
struct FolderButtonStyle: ButtonStyle {
    let reduceMotion: Bool
    var fillsWidth = false

    private static let shape = RoundedRectangle(cornerRadius: Spacing.folderRadius / 2)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Typography.uiBold)
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.sm)
            .background(Palette.wash, in: Self.shape)
            .overlay(Self.shape.strokeBorder(Palette.plate, lineWidth: Spacing.hair))
            .contentShape(Self.shape)
            .opacity(configuration.isPressed ? 0.55 : 1)
            .animation(Motion.tap.animation(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}
