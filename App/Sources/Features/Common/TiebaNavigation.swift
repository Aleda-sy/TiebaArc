import SwiftUI

private struct OpenTiebaRouteKey: EnvironmentKey {
    static let defaultValue: (AppRoute) -> Void = { _ in }
}

extension EnvironmentValues {
    var openTiebaRoute: (AppRoute) -> Void {
        get { self[OpenTiebaRouteKey.self] }
        set { self[OpenTiebaRouteKey.self] = newValue }
    }
}

extension View {
    /// Register once on each stack's stable root, including independent modal stacks.
    func tiebaNavigationDestinations(path: Binding<NavigationPath>? = nil) -> some View {
        modifier(TiebaNavigationDestinations(path: path))
    }

    func pushedNavigationChrome() -> some View {
        modifier(PushedNavigationChrome())
    }
}

private struct TiebaNavigationDestinations: ViewModifier {
    var path: Binding<NavigationPath>?
    @Environment(\.openTiebaRoute) private var inheritedOpen

    func body(content: Content) -> some View {
        content.navigationDestination(for: AppRoute.self) { route in
            RouteView(route: route)
        }
        .settingsNavigationDestinations()
        .environment(\.openTiebaRoute, { route in
            if let path { path.wrappedValue.append(route) }
            else { inheritedOpen(route) }
        })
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
