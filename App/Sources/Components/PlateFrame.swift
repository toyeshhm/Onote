import LectureKit
import SwiftUI

/// The folder every framed surface sits in: a `sheet` fill, one hairline, and
/// rounded corners that clip what is inside, so a scene can run to the edge.
///
/// It replaced a double engraved border with corner ticks. Two rules round every
/// course, note and form put more line on the screen than content.
struct PlateFrame: ViewModifier {
    let padding: CGFloat

    private static let shape = RoundedRectangle(cornerRadius: Spacing.folderRadius)

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Palette.sheet)
            .clipShape(Self.shape)
            .overlay {
                Self.shape
                    .strokeBorder(Palette.rule, lineWidth: Spacing.hair)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    /// Puts this view in a folder.
    func plateFrame(padding: CGFloat = Spacing.lg) -> some View {
        modifier(PlateFrame(padding: padding))
    }
}

#Preview("Folder") {
    Text("Kolmogorov Complexity")
        .font(Typography.h2)
        .foregroundStyle(Palette.ink)
        .plateFrame()
        .padding(Spacing.mount)
        .background(Palette.board)
}
