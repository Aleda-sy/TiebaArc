import XCTest
@testable import TiebaArc

final class P40SearchTests: XCTestCase {
    func testForumSearchDecodesLiveCamelCaseFieldsAndMixedNumbers() throws {
        let response = try TiebaJSONClient.decode(WebSearchForumResponse.self, from: Data(Self.forumJSON.utf8))

        XCTAssertEqual(response.forums.map(\.forum_name), ["百合", "百合小说"])
        XCTAssertEqual(response.forums.first?.forum_id?.value, 43_587)
        XCTAssertEqual(response.forums.first?.post_num?.value, "740W")
        XCTAssertEqual(response.forums.last?.concern_num?.value, "212759")
        XCTAssertEqual(response.data?.pn?.value, 1)
    }

    func testForumSearchDecodesIndexedFuzzyMatchesAndEmptyExactArray() throws {
        let json = #"{"no":0,"data":{"exactMatch":[],"fuzzyMatch":{"10":{"forum_id":"3","forum_name":"第三个吧"},"2":{"forum_id":2,"forum_name":"第二个吧"},"1":null,"0":false}}}"#
        let response = try TiebaJSONClient.decode(WebSearchForumResponse.self, from: Data(json.utf8))

        XCTAssertNil(response.data?.exact_match)
        XCTAssertEqual(response.forums.map(\.forum_name), ["第二个吧", "第三个吧"])
    }

    func testForumSearchTreatsMissingNullAndEmptyMatchesAsEmptyResults() throws {
        for data in [#"{}"#, #"{"exactMatch":null,"fuzzyMatch":null}"#,
                     #"{"exactMatch":[],"fuzzyMatch":[]}"#] {
            let json = "{\"no\":0,\"data\":\(data)}"
            let response = try TiebaJSONClient.decode(WebSearchForumResponse.self, from: Data(json.utf8))
            XCTAssertTrue(response.forums.isEmpty)
        }
    }

    func testForumSearchKeepsLegacySnakeCaseCompatibility() throws {
        let json = #"{"no":0,"data":{"exact_match":{"forum_id":2432903,"forum_name":"minecraft"},"fuzzy_match":[]}}"#
        let response = try TiebaJSONClient.decode(WebSearchForumResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.forums.map(\.forum_name), ["minecraft"])
    }

    func testForumSearchDoesNotSilentlyDiscardMalformedForumObjects() {
        let json = #"{"no":0,"data":{"exactMatch":[],"fuzzyMatch":[{"forum_name":42}]}}"#
        XCTAssertThrowsError(try TiebaJSONClient.decode(WebSearchForumResponse.self, from: Data(json.utf8)))
    }

    func testUserSearchDecodesTheSameCamelCaseAndIndexedMatchShapes() throws {
        let json = #"{"no":0,"data":{"exactMatch":{"id":106321300,"name":"百合"},"fuzzyMatch":{"0":{"id":"11","name":"百合花","fans_num":12},"1":null}}}"#
        let response = try TiebaJSONClient.decode(WebSearchUserResponse.self, from: Data(json.utf8))

        XCTAssertEqual(response.users.map { $0.id?.value }, ["106321300", "11"])
        XCTAssertEqual(response.users.last?.fans_num?.value, "12")
    }

    func testForumUserAndThreadRequestsPreserveSearchTermsAndFilters() async throws {
        let client = makeClient()
        let forum = try await client.searchForum(keyword: "百合 & minecraft")
        let user = try await client.searchUser(keyword: "百合 & minecraft")
        let thread = try await client.searchThread(keyword: "百合 & minecraft", page: 2,
                                                  sort: 5, filterTT: 2, forumName: "百合小说")

        XCTAssertEqual(forum.forums.first?.forum_name, "百合")
        XCTAssertEqual(user.users.first?.id?.value, "106321300")
        XCTAssertEqual(thread.data?.post_list?.first?.tid?.value, "11229855103")
    }

    func testSearchAPIErrorsAreReportedBeforeDecodingEmptyArrayData() async throws {
        let client = makeClient()
        do {
            _ = try await client.searchForum(keyword: "server-error")
            XCTFail("The search API error must be surfaced")
        } catch TiebaAPIError.apiError(let code, let message) {
            XCTAssertEqual(code, 4)
            XCTAssertEqual(message, "搜索失败")
        }
    }

    private func makeClient() -> TiebaJSONClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SearchRequestProtocol.self]
        return TiebaJSONClient(accountProvider: { nil }, session: URLSession(configuration: configuration))
    }

    // Sanitized subset of the anonymous /mo/q/search/forum response for 百合.
    fileprivate static let forumJSON = #"{"no":0,"error":"success","data":{"pn":1,"has_more":0,"exactMatch":{"forum_id":43587,"forum_name":"百合","post_num":"740W","concern_num":"60.2W"},"fuzzyMatch":[{"forum_id":1957820,"forum_name":"百合小说","concern_num":212759}]}}"#
}

private final class SearchRequestProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let url = try XCTUnwrap(request.url)
            let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
            let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(url.scheme, "https")
            XCTAssertEqual(url.host, "tieba.baidu.com")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Requested-With"), "com.baidu.tieba")
            XCTAssertNil(request.httpBody)
            XCTAssertNil(query["BDUSS"])
            XCTAssertNil(query["STOKEN"])

            let json: String
            if query["word"] == "server-error" {
                json = #"{"no":4,"error":"搜索失败","data":[]}"#
            } else {
                XCTAssertEqual(query["word"], "百合 & minecraft")
                let referer = try XCTUnwrap(request.value(forHTTPHeaderField: "Referer"))
                XCTAssertTrue(referer.utf8.allSatisfy { $0 < 128 })
                let refererComponents = try XCTUnwrap(URLComponents(string: referer))
                XCTAssertEqual(refererComponents.path, "/mo/q/hybrid/search")
                XCTAssertEqual(refererComponents.queryItems?.first(where: { $0.name == "keyword" })?.value,
                               "百合 & minecraft")
                switch url.path {
                case "/mo/q/search/forum":
                    XCTAssertEqual(Set(query.keys), ["word"])
                    json = P40SearchTests.forumJSON
                case "/mo/q/search/user":
                    XCTAssertEqual(Set(query.keys), ["word"])
                    json = #"{"no":0,"data":{"exactMatch":{"id":106321300,"name":"百合"},"fuzzyMatch":[]}}"#
                case "/mo/q/search/thread":
                    XCTAssertEqual(query, ["word": "百合 & minecraft", "pn": "2", "st": "5", "tt": "2",
                                           "fname": "百合小说", "ct": "1", "is_use_zonghe": "1", "cv": "99.9.101"])
                    json = #"{"no":0,"data":{"has_more":1,"current_page":2,"post_list":[{"tid":"11229855103","title":"Minecraft"}]}}"#
                default:
                    throw URLError(.unsupportedURL)
                }
            }
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                                       headerFields: ["Content-Type": "application/json"]))
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(json.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
