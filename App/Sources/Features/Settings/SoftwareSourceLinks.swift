import Foundation

enum SoftwareSourceLinks {
    static let sourceURL = URL(
        string: "https://raw.githubusercontent.com/Tesget512/TiebaArc/main/docs/apps.json"
    )!

    /// SideStore handles `sidestore://source?url=<percent-encoded source URL>`.
    static let sideStoreAddURL: URL = {
        var components = URLComponents()
        components.scheme = "sidestore"
        components.host = "source"
        components.queryItems = [URLQueryItem(name: "url", value: sourceURL.absoluteString)]
        return components.url!
    }()
}
