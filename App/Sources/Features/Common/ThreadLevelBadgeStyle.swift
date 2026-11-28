import SwiftUI
import UIKit

enum ThreadLevelColorGroup: Equatable {
    case green
    case blue
    case gold
    case highlight
}

enum ThreadLevelBadgeStyle {
    static func group(for level: Int) -> ThreadLevelColorGroup? {
        switch level {
        case 1...3: .green
        case 4...9: .blue
        case 10...15: .gold
        case 16...: .highlight
        default: nil
        }
    }

    static func foreground(for level: Int) -> Color {
        color(for: group(for: level))
    }

    static func background(for level: Int) -> Color {
        foreground(for: level).opacity(0.14)
    }

    private static func color(for group: ThreadLevelColorGroup?) -> Color {
        switch group {
        case .green: Color(uiColor: .systemGreen)
        case .blue: Color(uiColor: .systemBlue)
        case .gold: Color(uiColor: .systemOrange)
        case .highlight: Color(uiColor: .systemPink)
        case nil: Color.secondary
        }
    }
}
