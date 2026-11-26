import Foundation

/// Lock-protected memory cache with entry and estimated retained-cost limits.
final class BoundedRenderCache<Key: Hashable, Value>: @unchecked Sendable {
    private struct Entry {
        let value: Value
        let cost: Int
        var access: UInt64
    }

    private let lock = NSLock()
    private let maximumCount: Int
    private let maximumCost: Int
    private var entries: [Key: Entry] = [:]
    private var retainedCost = 0
    private var access: UInt64 = 0

    init(maximumCount: Int, maximumCost: Int) {
        self.maximumCount = max(0, maximumCount)
        self.maximumCost = max(0, maximumCost)
    }

    func value(for key: Key) -> Value? {
        lock.lock(); defer { lock.unlock() }
        guard var entry = entries[key] else { return nil }
        access &+= 1
        entry.access = access
        entries[key] = entry
        return entry.value
    }

    func insert(_ value: Value, for key: Key, cost: Int) {
        guard maximumCount > 0, cost >= 0, cost <= maximumCost else { return }
        lock.lock(); defer { lock.unlock() }
        if let previous = entries.removeValue(forKey: key) { retainedCost -= previous.cost }
        access &+= 1
        entries[key] = Entry(value: value, cost: cost, access: access)
        retainedCost += cost
        while entries.count > maximumCount || retainedCost > maximumCost {
            guard let oldest = entries.min(by: { $0.value.access < $1.value.access }) else { break }
            retainedCost -= oldest.value.cost
            entries.removeValue(forKey: oldest.key)
        }
    }

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return entries.count
    }

    var totalCost: Int {
        lock.lock(); defer { lock.unlock() }
        return retainedCost
    }

    func removeValue(for key: Key) {
        lock.lock(); defer { lock.unlock() }
        if let removed = entries.removeValue(forKey: key) { retainedCost -= removed.cost }
    }

    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        entries.removeAll()
        retainedCost = 0
    }
}

/// Shared text boundary for web summaries, JSON notifications and protobuf content.
/// It is deliberately independent of WebKit/UIKit, including on background queues.
enum TiebaTextParser {
    enum Segment: Equatable {
        case text(String)
        case emoticon(name: String, id: String?)
    }

    private struct SegmentKey: Hashable {
        let text: String
        let parseHTML: Bool
    }

    private struct SummaryKey: Hashable {
        let text: String
        let showingMedia: Bool
    }

    private static let normalizationCache = BoundedRenderCache<String, String>(
        maximumCount: 512, maximumCost: 2 * 1024 * 1024)
    private static let segmentCache = BoundedRenderCache<SegmentKey, [Segment]>(
        maximumCount: 512, maximumCost: 2 * 1024 * 1024)
    private static let summaryCache = BoundedRenderCache<SummaryKey, String>(
        maximumCount: 512, maximumCost: 2 * 1024 * 1024)
    private static let maximumCachedTextLength = 16 * 1024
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
    private static let discardedHTML = try! NSRegularExpression(
        pattern: #"(?is)<!--.*?(?:-->|$)|<(script|style)\b[^>]*>.*?(?:</\1\s*>|$)"#)
    private static let horizontalWhitespace = try! NSRegularExpression(pattern: #"[\t\x{00a0} ]+"#)
    private static let newlinePadding = try! NSRegularExpression(pattern: #" *\n *"#)
    private static let repeatedNewlines = try! NSRegularExpression(pattern: #"\n{3,}"#)
    private static let blockTags: Set<String> = ["p", "div", "li", "blockquote", "h1", "h2", "h3", "h4", "h5", "h6"]
    private static let recognizedTags = blockTags.union([
        "a", "abbr", "b", "br", "code", "del", "em", "font", "hr", "i", "img", "ins", "ol", "pre", "s",
        "small", "span", "strike", "strong", "sub", "sup", "table", "tbody", "td", "th", "thead", "tr", "u", "ul", "wbr"
    ])

    /// Plain layout-safe text, preserving canonical emoticon tokens for EmoticonText.
    static func normalized(_ raw: String) -> String {
        if let cached = normalizationCache.value(for: raw) { return cached }
        var text = raw
        // Some older list endpoints double-escape HTML. Bound the work for hostile input.
        for _ in 0..<2 {
            let decoded = decodeEntities(text)
            if decoded == text { break }
            text = decoded
        }
        text = replacing(discardedHTML, in: text, with: "")
        text = htmlText(text)
        text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        text = cleanWhitespace(text)
        if raw.utf16.count <= maximumCachedTextLength {
            normalizationCache.insert(text, for: raw, cost: textCost(raw, text))
        }
        return text
    }

    /// Remove media placeholders only when the row actually renders its cover.
    /// Keep them in text-only / no-image mode so the summary still conveys the attachment.
    static func feedSummary(_ raw: String, showingMedia: Bool) -> String {
        let key = SummaryKey(text: raw, showingMedia: showingMedia)
        if let cached = summaryCache.value(for: key) { return cached }
        let text = normalized(raw)
        let summary = showingMedia ? normalized(text.replacingOccurrences(of: "[图片]", with: " ")) : text
        if raw.utf16.count <= maximumCachedTextLength {
            summaryCache.insert(summary, for: key, cost: textCost(raw, summary))
        }
        return summary
    }

    static func segments(_ raw: String, parseHTML: Bool = true) -> [Segment] {
        let key = SegmentKey(text: raw, parseHTML: parseHTML)
        if let cached = segmentCache.value(for: key) { return cached }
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
        if raw.utf16.count <= maximumCachedTextLength {
            let cost = result.reduce(textCost(raw, "")) { cost, segment in
                switch segment {
                case .text(let value): return cost + textCost(value, "")
                case .emoticon(let name, let id): return cost + textCost(name, id ?? "")
                }
            }
            segmentCache.insert(result, for: key, cost: cost)
        }
        return result
    }

    static func emoticonToken(id: String, name: String) -> String {
        if isEmoticonID(id) { return "#(\(canonicalID(id)))" }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.hasPrefix("#("), name.hasSuffix(")") { return name }
        return name.isEmpty ? "[表情]" : "#(\(name))"
    }

    static func isEmoticonID(_ value: String) -> Bool {
        let prefix = "image_emoticon"
        return value.hasPrefix(prefix) && value.utf8.dropFirst(prefix.utf8.count).allSatisfy { (48...57).contains($0) }
    }

    private static func canonicalID(_ value: String) -> String {
        value == "image_emoticon" ? "image_emoticon1" : value
    }

    /// Scan tag boundaries with quote awareness: a '>' inside an attribute is not a tag end.
    /// Only recognized HTML is stripped; ordinary angle-bracket text remains literal.
    private static func htmlText(_ text: String) -> String {
        guard text.contains("<") else { return text }
        var result = ""
        var index = text.startIndex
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
            guard recognizedTags.contains(name), probe == text.endIndex || text[probe].isWhitespace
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
            } else if name == "br" || (closing && blockTags.contains(name)) {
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
        guard text.contains("&") else { return text }
        return replaceMatches(entity, in: text) { raw in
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

    private static func cleanWhitespace(_ text: String) -> String {
        let compacted = replacing(horizontalWhitespace, in: text, with: " ")
        let padded = replacing(newlinePadding, in: compacted, with: "\n")
        return replacing(repeatedNewlines, in: padded, with: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func textCost(_ input: String, _ output: String) -> Int {
        128 + 2 * (input.utf16.count + output.utf16.count)
    }

    private static func replacing(_ regex: NSRegularExpression, in text: String, with replacement: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: replacement)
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
