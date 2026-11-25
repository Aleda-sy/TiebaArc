import Foundation

/// Shared text boundary for web summaries, JSON notifications and protobuf content.
/// It is deliberately independent of WebKit/UIKit, including on background queues.
enum TiebaTextParser {
    enum Segment: Equatable {
        case text(String)
        case emoticon(name: String, id: String?)
    }

    private static let token = try! NSRegularExpression(
        pattern: #"#\(([^()\r\n]+)\)|(?<![A-Za-z0-9_/])image_emoticon[0-9]*(?![A-Za-z0-9_])"#)
    private static let imageID = try! NSRegularExpression(pattern: #"image_emoticon[0-9]*"#)
    private static let attribute = try! NSRegularExpression(
        pattern: #"(?i)\b(alt|title)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#)
    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "ensp": " ", "emsp": " ", "thinsp": " ", "ndash": "–", "mdash": "—",
        "hellip": "…", "middot": "·", "bull": "•", "lsquo": "‘", "rsquo": "’",
        "ldquo": "“", "rdquo": "”", "copy": "©", "reg": "®", "trade": "™",
    ]
    private static let entity = try! NSRegularExpression(pattern: #"&(#(?:x|X)[0-9a-fA-F]+|#\d+|[A-Za-z]+);"#)

    /// Plain layout-safe text, preserving canonical emoticon tokens for EmoticonText.
    static func normalized(_ raw: String) -> String {
        var text = raw
        // Some older list endpoints double-escape HTML. Bound the work for hostile input.
        for _ in 0..<2 {
            let decoded = decodeEntities(text)
            if decoded == text { break }
            text = decoded
        }
        text = replacing(#"(?is)<!--.*?(?:-->|$)|<(script|style)\b[^>]*>.*?(?:</\1\s*>|$)"#,
                         in: text, with: "")
        text = htmlText(text)
        text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        text = replacing(#"[\t\x{00a0} ]+"#, in: text, with: " ")
        text = replacing(#" *\n *"#, in: text, with: "\n")
        text = replacing(#"\n{3,}"#, in: text, with: "\n\n")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Remove media placeholders only when the row actually renders its cover.
    /// Keep them in text-only / no-image mode so the summary still conveys the attachment.
    static func feedSummary(_ raw: String, showingMedia: Bool) -> String {
        let text = normalized(raw)
        guard showingMedia else { return text }
        return normalized(text.replacingOccurrences(of: "[图片]", with: " "))
    }

    static func segments(_ raw: String, parseHTML: Bool = true) -> [Segment] {
        let text = parseHTML ? normalized(raw) : raw
        let ns = text as NSString
        var result: [Segment] = []
        var cursor = 0
        for match in token.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if match.range.location > cursor {
                result.append(.text(ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))))
            }
            let value = match.range(at: 1).location == NSNotFound
                ? ns.substring(with: match.range) : ns.substring(with: match.range(at: 1))
            let id = isEmoticonID(value) ? canonicalID(value) : nil
            result.append(.emoticon(name: id == nil ? value : "表情", id: id))
            cursor = NSMaxRange(match.range)
        }
        if cursor < ns.length { result.append(.text(ns.substring(from: cursor))) }
        return result
    }

    static func emoticonToken(id: String, name: String) -> String {
        if isEmoticonID(id) { return "#(\(canonicalID(id)))" }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.hasPrefix("#("), name.hasSuffix(")") { return name }
        return name.isEmpty ? "[表情]" : "#(\(name))"
    }

    static func isEmoticonID(_ value: String) -> Bool {
        guard let range = imageID.firstMatch(in: value, range: NSRange(value.startIndex..., in: value))?.range else { return false }
        return range.location == 0 && range.length == (value as NSString).length
    }

    private static func canonicalID(_ value: String) -> String {
        value == "image_emoticon" ? "image_emoticon1" : value
    }

    /// Scan tag boundaries with quote awareness: a '>' inside an attribute is not a tag end.
    /// Only recognized HTML is stripped; ordinary angle-bracket text remains literal.
    private static func htmlText(_ text: String) -> String {
        var result = ""
        var index = text.startIndex
        let blocks: Set<String> = ["p", "div", "li", "blockquote", "h1", "h2", "h3", "h4", "h5", "h6"]
        let tags = blocks.union(["a", "abbr", "b", "br", "code", "del", "em", "font", "hr",
                                 "i", "img", "ins", "ol", "pre", "s", "small", "span", "strike",
                                 "strong", "sub", "sup", "table", "tbody", "td", "th", "thead",
                                 "tr", "u", "ul", "wbr"])
        while index < text.endIndex {
            guard text[index] == "<" else {
                result.append(text[index]); index = text.index(after: index); continue
            }
            var probe = text.index(after: index)
            let closing = probe < text.endIndex && text[probe] == "/"
            if closing { probe = text.index(after: probe) }
            guard probe < text.endIndex, text[probe].isASCII,
                  text[probe].isLetter || text[probe] == "!" else {
                result.append("<"); index = text.index(after: index); continue
            }
            let nameStart = probe
            while probe < text.endIndex, text[probe].isASCII, text[probe].isLetter || text[probe].isNumber {
                probe = text.index(after: probe)
            }
            let name = text[nameStart..<probe].lowercased()
            guard tags.contains(name), probe == text.endIndex || text[probe].isWhitespace
                    || text[probe] == "/" || text[probe] == ">" else {
                result.append("<"); index = text.index(after: index); continue
            }
            var quote: Character?
            var terminated = false
            while probe < text.endIndex {
                let character = text[probe]
                probe = text.index(after: probe)
                if let activeQuote = quote {
                    if character == activeQuote { quote = nil }
                } else if character == "\"" || character == "'" {
                    quote = character
                } else if character == ">" {
                    terminated = true
                    break
                }
            }
            // Old endpoints can truncate an image mid-attribute. Other unfinished
            // angle-bracket expressions are user text and must not swallow the tail.
            if !terminated, name != "img" {
                result += text[index...]
                break
            }
            if name == "img" {
                result += imageText(String(text[index..<probe]))
            } else if name == "br" || (closing && blocks.contains(name)) {
                result += "\n"
            }
            index = probe
        }
        return result
    }

    private static func imageText(_ tag: String) -> String {
        let whole = tag as NSString
        if let match = imageID.firstMatch(in: tag, range: NSRange(location: 0, length: whole.length)) {
            return "#(\(canonicalID(whole.substring(with: match.range))))"
        }
        for match in attribute.matches(in: tag, range: NSRange(location: 0, length: whole.length)) {
            for group in 2...4 where match.range(at: group).location != NSNotFound {
                let value = whole.substring(with: match.range(at: group)).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty else { continue }
                if value.hasPrefix("#(") { return value }
                if tag.range(of: "BDE_Smiley", options: .caseInsensitive) != nil { return "#(\(value))" }
            }
        }
        return tag.range(of: "BDE_Smiley", options: .caseInsensitive) != nil ? "[表情]" : "[图片]"
    }

    private static func decodeEntities(_ text: String) -> String {
        replaceMatches(entity, in: text) { raw in
            let key = String(raw.dropFirst().dropLast())
            if key.hasPrefix("#") {
                let hex = key.lowercased().hasPrefix("#x")
                let digits = key.dropFirst(hex ? 2 : 1)
                if let value = UInt32(digits, radix: hex ? 16 : 10), value != 0,
                   let scalar = UnicodeScalar(value) { return String(scalar) }
                return "�"
            }
            return namedEntities[key] ?? raw
        }
    }

    private static func replacing(_ pattern: String, in text: String, with replacement: String) -> String {
        text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
    }

    private static func replaceMatches(_ regex: NSRegularExpression, in text: String,
                                       transform: (String) -> String) -> String {
        let source = text as NSString
        let result = NSMutableString(string: text)
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)).reversed() {
            result.replaceCharacters(in: match.range, with: transform(source.substring(with: match.range)))
        }
        return result as String
    }
}
