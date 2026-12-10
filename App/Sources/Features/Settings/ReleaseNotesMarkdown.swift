import Foundation
import SwiftUI

enum ReleaseNoteMarkdownBlock: Equatable {
    case heading(level: Int, text: String)
    case bullet(String)
    case numbered(number: Int, text: String)
    case quote(String)
    case code(String)
    case rule
    case paragraph(String)
}

enum ReleaseNoteMarkdownParser {
    static func parse(_ markdown: String) -> [ReleaseNoteMarkdownBlock] {
        var blocks: [ReleaseNoteMarkdownBlock] = []
        var codeLines: [String]?

        for rawLine in markdown.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if let captured = codeLines {
                    blocks.append(.code(captured.joined(separator: "\n")))
                    codeLines = nil
                } else {
                    codeLines = []
                }
                continue
            }
            if codeLines != nil {
                codeLines?.append(rawLine)
                continue
            }
            guard !line.isEmpty else { continue }
            if line == "---" || line == "***" {
                blocks.append(.rule)
                continue
            }
            if let heading = heading(from: line) {
                blocks.append(heading)
                continue
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") {
                blocks.append(.bullet(String(line.dropFirst(2))))
                continue
            }
            if let ordered = orderedItem(from: line) {
                blocks.append(ordered)
                continue
            }
            if line.hasPrefix("> ") {
                blocks.append(.quote(String(line.dropFirst(2))))
                continue
            }
            blocks.append(.paragraph(line))
        }
        if let codeLines { blocks.append(.code(codeLines.joined(separator: "\n"))) }
        return blocks
    }

    private static func heading(from line: String) -> ReleaseNoteMarkdownBlock? {
        for level in (1...6).reversed() {
            let prefix = String(repeating: "#", count: level) + " "
            if line.hasPrefix(prefix) {
                return .heading(level: level, text: String(line.dropFirst(prefix.count)))
            }
        }
        return nil
    }

    private static func orderedItem(from line: String) -> ReleaseNoteMarkdownBlock? {
        guard let period = line.firstIndex(of: ".") else { return nil }
        guard let number = Int(line[..<period]),
              line[line.index(after: period)...].hasPrefix(" ") else { return nil }
        let textStart = line.index(period, offsetBy: 2)
        return .numbered(number: number, text: String(line[textStart...]))
    }
}

struct ReleaseNoteMarkdownView: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(ReleaseNoteMarkdownParser.parse(markdown).enumerated()),
                    id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ block: ReleaseNoteMarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            inlineText(text)
                .font(headingFont(level))
                .padding(.top, level <= 2 ? 8 : 4)
        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•").foregroundStyle(.secondary)
                inlineText(text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .numbered(let number, let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(number).")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                inlineText(text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .quote(let text):
            HStack(alignment: .top, spacing: 10) {
                Capsule()
                    .fill(Color.accentColor.opacity(0.45))
                    .frame(width: 3)
                inlineText(text).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .code(let text):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(.system(.caption, design: .monospaced))
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(10)
            }
            .background(Color(.tertiarySystemFill),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .rule:
            Divider()
        case .paragraph(let text):
            inlineText(text)
                .lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .title2.weight(.bold)
        case 2: return .title3.weight(.bold)
        case 3: return .headline
        default: return .subheadline.weight(.semibold)
        }
    }

    private func inlineText(_ text: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attributed = try? AttributedString(markdown: text, options: options) {
            return Text(attributed)
        }
        return Text(text)
    }
}
