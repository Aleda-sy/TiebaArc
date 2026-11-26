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

/// Root stack content owns phone tab visibility; iPad keeps its native sidebar.
@MainActor
struct NativeRootTabVisibility: ViewModifier {
    let isRoot: Bool
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.toolbarVisibility(horizontalSizeClass == .compact ? .hidden : .visible, for: .tabBar)
        } else {
            content.toolbar(horizontalSizeClass == .compact ? .hidden : .visible, for: .tabBar)
        }
    }
}
