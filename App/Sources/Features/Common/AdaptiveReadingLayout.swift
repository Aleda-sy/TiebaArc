import SwiftUI
import UIKit

private struct AdaptiveReadingWidth: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: horizontalSizeClass == .regular ? 800 : .infinity)
            .frame(maxWidth: .infinity)
    }
}
extension View {
    func adaptiveReadingWidth() -> some View {
        modifier(AdaptiveReadingWidth())
    }
}
