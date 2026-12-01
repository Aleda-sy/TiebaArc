import XCTest
@testable import TiebaArc

private final class P61UpdateProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var recorded: [URLRequest] = []

    static func reset() {
        lock.lock()
        recorded = []
        lock.unlock()
    }

    static var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        Self.lock.lock()
        Self.recorded.append(request)
        Self.lock.unlock()

        let body = """
        {"tag_name":"1.1.2","summary":"热更新","body":"修复更新检查","html_url":"https://github.com/Tesget512/TiebaArc/releases/tag/1.1.2","assets":[{"name":"TiebaArc-1.1.2-adhoc.ipa","browser_download_url":"https://github.com/Tesget512/TiebaArc/releases/download/1.1.2/TiebaArc-1.1.2-adhoc.ipa","size":9527931}]}
        """
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class P61UpdateCacheTests: XCTestCase {
    func testMetadataURLsAddUniqueCacheBusterAndKeepAPIClean() {
        let automatic = AboutUpdateEndpoints.metadataURLs(cacheToken: "12345")
        let manual = AboutUpdateEndpoints.metadataURLs(cacheToken: "12345", prioritizeAPI: true)

        XCTAssertEqual(automatic.map(\.host), [
            "fastly.jsdelivr.net",
            "cdn.jsdelivr.net",
            "ghfast.top",
            "gh-proxy.com",
            "api.github.com"
        ])
        XCTAssertEqual(manual.map(\.host), [
            "api.github.com",
            "fastly.jsdelivr.net",
            "cdn.jsdelivr.net",
            "ghfast.top",
            "gh-proxy.com"
        ])
        for url in Array(automatic.dropLast()) + Array(manual.dropFirst()) {
            XCTAssertEqual(
                URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "cache_bust" })?.value,
                "12345"
            )
        }
        XCTAssertNil(URLComponents(url: automatic.last!, resolvingAgainstBaseURL: false)?.queryItems)
    }

    @MainActor
    func testManualCheckIncludesFreshGitHubAPIAndBypassesCache() async {
        P61UpdateProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [P61UpdateProtocol.self]
        let model = AboutUpdateModel(session: URLSession(configuration: configuration))

        let release = await model.check(currentVersion: "1.1.1")

        XCTAssertEqual(release?.version.rawValue, "1.1.2")
        let requests = P61UpdateProtocol.requests
        XCTAssertTrue(requests.contains { $0.url?.host == "api.github.com" })
        for request in requests {
            XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-cache")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Pragma"), "no-cache")
        }
    }
}
