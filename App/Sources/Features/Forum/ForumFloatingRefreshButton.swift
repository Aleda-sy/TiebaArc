import SwiftUI

enum ForumFloatingRefreshVisibility {
    static func next(isVisible: Bool, previousOffset: CGFloat?, offset: CGFloat) -> Bool {
        guard let previousOffset else { return true }
        if offset <= 8 { return true }
        let delta = offset - previousOffset
        if delta > 6 { return false }
        if delta < -4 { return true }
        return isVisible
    }
}

/// Native SwiftUI button using the project's Liquid Glass surface without color tint.
struct ForumFloatingRefreshButton: View {
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.primary)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.primary)
                }
            }
            .frame(width: 50, height: 50)
            .contentShape(Circle())
            .glassSurface(in: Circle(), interactive: !isLoading)
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
        .accessibilityLabel("刷新当前吧")
        .accessibilityIdentifier("forum.floatingRefresh")
    }
}
