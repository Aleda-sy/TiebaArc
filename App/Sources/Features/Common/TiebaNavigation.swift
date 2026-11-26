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
    func tiebaNavigationDestinations(path: Binding<[AppRoute]>? = nil) -> some View {
        modifier(TiebaNavigationDestinations(path: path))
    }

    func pushedNavigationChrome(hidesDock: Bool = true) -> some View {
        modifier(PushedNavigationChrome(hidesDock: hidesDock))
    }
}

private struct TiebaNavigationDestinations: ViewModifier {
    var path: Binding<[AppRoute]>?
    @Environment(\.openTiebaRoute) private var inheritedOpen

    func body(content: Content) -> some View {
        content.navigationDestination(for: AppRoute.self) { route in
            RouteView(route: route)
        }
        .environment(\.openTiebaRoute, { route in
            if let path { path.wrappedValue.append(route) }
            else { inheritedOpen(route) }
        })
    }
}

private struct PushedNavigationChrome: ViewModifier {
    var hidesDock = true
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.toolbarVisibility(horizontalSizeClass == .compact ? .hidden : .visible, for: .tabBar)
                .dockSecondaryDestination(enabled: hidesDock)
        } else {
            content.toolbar(horizontalSizeClass == .compact ? .hidden : .visible, for: .tabBar)
                .dockSecondaryDestination(enabled: hidesDock)
        }
    }
}
