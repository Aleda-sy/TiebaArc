import SwiftUI
import UIKit

enum CommunityDesign {
    static let horizontalInset: CGFloat = 16
    static let cardInset: CGFloat = 16
    static let cardRadius: CGFloat = 16
    static let imageRadius: CGFloat = 12
    static let badgeRadius: CGFloat = 6
    static let background = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let subtleFill = Color(uiColor: .tertiarySystemFill)
    static let separator = Color(uiColor: .separator)

    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .snappy(duration: 0.25)
    }
}

struct CommunityBadge: View {
    let title: String
    var tint: Color = .accentColor

    var body: some View {
        Text(title)
            .font(.caption2.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: CommunityDesign.badgeRadius))
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct CommunityIconLabel: View {
    let title: String
    let systemImage: String
    var tint: Color = .accentColor

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .foregroundStyle(tint)
                .frame(width: 26, alignment: .center)
                .accessibilityHidden(true)
            Text(title).foregroundStyle(.primary)
        }
        .padding(.vertical, 2)
    }
}

extension View {
    /// Apply outside a pushed page-style TabView so the native edge-pop retains its touch region.
    func nativePagingNavigation() -> some View {
        overlay(alignment: .leading) {
            NavigationEdgeBoundary()
                .frame(width: 20)
                .accessibilityHidden(true)
        }
    }
}

private struct NavigationEdgeBoundary: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        // A sibling hit target excludes the pager's recognizers while preserving the navigation
        // controller's native gesture, delegate, interactive transition, and cancellation behavior.
        let view = UIView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}
