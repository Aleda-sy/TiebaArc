import Foundation

/// Parsing never reads the clipboard. The caller must supply user-selected text.
enum TiebaLinkParser {
    enum Destination: Hashable {
        case thread(Int64)
        case forum(String)

        var route: AppRoute {
            switch self {
            case .thread(let id): return .thread(id: id, title: "", forumId: 0)
            case .forum(let name): return .forum(name)
            }
        }
    }

    static func parse(_ text: String) -> Destination? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = threadID(text) { return .thread(id) }
        if let direct = URL(string: text), let result = parse(url: direct) { return result }
        // Share sheets include prose around the URL. Restrict matching to known hosts;
        // never accept a lookalike domain merely because it contains "tieba".
        let pattern = #"(?i)(?<![a-z0-9_.@/\-])(?:(?:tiebaarc|tblite)://(?:thread|forum)/|(?:https?://)?(?:tieba\.baidu\.com|tiebac\.baidu\.com|wapp\.baidu\.com)/)[^\s<>\"“”]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            let candidate = String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: "。！，、；;）)]】}>.,!\"'"))
            let normalized = candidate.contains("://") ? candidate : "https://" + candidate
            if let url = URL(string: normalized), let result = parse(url: url) { return result }
        }
        return nil
    }

    static func parse(url: URL) -> Destination? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.user == nil, components.password == nil,
              let host = components.host?.lowercased() else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        if ["tiebaarc", "tblite"].contains(components.scheme?.lowercased() ?? "") {
            guard parts.count == 1 else { return nil }
            switch host {
            case "thread": return threadID(parts[0]).map(Destination.thread)
            case "forum": return forum(parts[0])
            default: return nil
            }
        }
        guard ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              ["tieba.baidu.com", "tiebac.baidu.com", "wapp.baidu.com"].contains(host),
              components.port == nil || components.port == 80 || components.port == 443 else { return nil }
        if parts.count == 2, parts[0] == "p" { return threadID(parts[1]).map(Destination.thread) }
        var query: [String: String] = [:]
        var formQuery = URLComponents()
        // Decode form-style spaces before percent decoding, preserving an encoded literal plus.
        formQuery.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")
        for item in formQuery.queryItems ?? [] where query[item.name] == nil {
            query[item.name] = item.value
        }
        if ["/f", "/mo/q/m"].contains(url.path) {
            if let kz = query["kz"], let id = threadID(kz) { return .thread(id) }
            if let name = query["kw"] ?? query["word"] { return forum(name) }
        }
        return nil
    }

    private static func threadID(_ text: String) -> Int64? {
        guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }),
              let id = Int64(text), id > 0 else { return nil }
        return id
    }

    private static func forum(_ text: String) -> Destination? {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 100, !name.contains("\n") else { return nil }
        return .forum(name)
    }
}
