import SwiftUI

extension View {
    /// Register once on each stack's stable root, including independent modal stacks.
    func tiebaNavigationDestinations() -> some View {
        navigationDestination(for: AppRoute.self) { route in
            RouteView(route: route)
        }
        .settingsNavigationDestinations()
    }

    func pushedNavigationChrome() -> some View {
        modifier(PushedNavigationChrome())
    }
}

private struct PushedNavigationChrome: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.toolbarVisibility(.hidden, for: .tabBar)
        } else {
            content.toolbar(.hidden, for: .tabBar)
        }
    }
}
