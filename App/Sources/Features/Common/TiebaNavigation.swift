import SwiftUI

private struct OpenTiebaRouteKey: EnvironmentKey {
    static let defaultValue: (AppRoute) -> Void = { _ in }
}
extension EnvironmentValues {
    var openTiebaRoute: (AppRoute) -> Void {
        get { self[OpenTiebaRouteKey.self] }
        set { self[OpenTiebaRouteKey.self] = newValue }
    }

    var openSettingsRoute: (SettingsRoute) -> Void {
        let open = openTiebaRoute
        return { open(.settingsPage($0)) }
    }
}

/// A single routing action, with no second SwiftUI navigation state machine.
struct TiebaRouteLink<Label: View>: View {
    let value: AppRoute
    var showsDisclosure = false
    @ViewBuilder var label: () -> Label
    @Environment(\.openTiebaRoute) private var openRoute

    var body: some View {
        if showsDisclosure {
            routeButton.buttonStyle(.plain)
        } else {
            routeButton
        }
    }

    private var routeButton: some View {
        Button { openRoute(value) } label: {
            if showsDisclosure {
                HStack(spacing: 12) {
                    label()
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            } else {
                label()
            }
        }
    }
}

extension View {
    /// Register once on each stack's stable root, including independent modal stacks.
    func tiebaNavigationDestinations(path: Binding<[AppRoute]>? = nil) -> some View {
        modifier(TiebaNavigationDestinations(path: path))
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
