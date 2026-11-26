import SwiftUI
import UIKit

private struct AdaptiveReadingWidth: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: horizontalSizeClass == .regular ? 740 : .infinity)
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

    @ViewBuilder
    func body(content: Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .phone {
            if #available(iOS 18, *) {
                content.toolbarVisibility(isRoot ? .visible : .hidden, for: .tabBar)
            } else {
                content.toolbar(isRoot ? .visible : .hidden, for: .tabBar)
            }
        } else {
            content
        }
    }
}
