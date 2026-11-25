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
    static let readingBackground = Color(uiColor: .systemBackground)
    static let subtleFill = Color(uiColor: .tertiarySystemFill)
    static let separator = Color(uiColor: .separator)

    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .snappy(duration: 0.2)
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
