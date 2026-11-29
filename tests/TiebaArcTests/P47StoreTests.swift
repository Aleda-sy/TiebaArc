import Foundation
import XCTest
@testable import TiebaArc

final class P47StoreTests: XCTestCase {
    func testAddStoreSendsOfficialPayloadAndKaOpenCookie() async throws {
        StoreRequestProtocol.respond(#"{"error_code":"0"}"#)
        let client = makeClient()

        try await TiebaWriteEndpoints.addStore(threadId: 987_654, postId: 321_123, client: client)

        let request = try XCTUnwrap(StoreRequestProtocol.lastRequest)
        XCTAssertEqual(request.url?.host, "c.tieba.baidu.com")
        XCTAssertEqual(request.url?.path, "/c/c/post/addstore")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "ka=open")
        XCTAssertEqual(request.value(forHTTPHeaderField: "client_user_token"), Self.account.uid)

        let form = try formValues(from: request)
        XCTAssertEqual(form["data"], #"[{"tid":"987654","pid":"321123","status":1}]"#)
        XCTAssertEqual(form["stoken"], Self.account.stoken)
        XCTAssertEqual(form["user_id"], Self.account.uid)
    }

    func testRemoveStoreKeepsUserIdInFormButClientTokenInHeader() async throws {
        StoreRequestProtocol.respond(#"{"error_code":"0"}"#)
        let client = makeClient()

        try await TiebaWriteEndpoints.removeStore(threadId: 987_654, client: client)

        let request = try XCTUnwrap(StoreRequestProtocol.lastRequest)
        XCTAssertEqual(request.url?.path, "/c/c/post/rmstore")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "ka=open")
        XCTAssertEqual(request.value(forHTTPHeaderField: "client_user_token"), Self.account.uid)

        let form = try formValues(from: request)
        XCTAssertEqual(form["tid"], "987654")
        XCTAssertEqual(form["fid"], "null")
        XCTAssertEqual(form["tbs"], Self.account.tbs)
        XCTAssertEqual(form["stoken"], Self.account.stoken)
        XCTAssertEqual(form["user_id"], Self.account.uid)
        XCTAssertNil(form["client_user_token"])
    }

    func testThreadStoreKeepsOfficialPagingAndSessionFields() async throws {
        StoreRequestProtocol.respond(#"{"error_code":"0","store_thread":[]}"#)
        let client = makeClient()

        _ = try await TiebaWriteEndpoints.threadStore(offset: 40, pageSize: 20, client: client)

        let request = try XCTUnwrap(StoreRequestProtocol.lastRequest)
        XCTAssertEqual(request.url?.path, "/c/f/post/threadstore")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "ka=open")

        let form = try formValues(from: request)
        XCTAssertEqual(form["offset"], "40")
        XCTAssertEqual(form["rn"], "20")
        XCTAssertEqual(form["stoken"], Self.account.stoken)
        XCTAssertEqual(form["user_id"], Self.account.uid)
        XCTAssertEqual(form["_client_version"], ClientVersion.v12.rawValue)
    }

    func testJSONErrorsSurfaceTopLevelAndNestedServerMessages() throws {
        try assertAPIError(#"{"error":{"no":4,"usermsg":"请先登录"}}"#, code: 4, message: "请先登录")
        try assertAPIError(#"{"errno":"9","error":{"errmsg":"收藏失败"}}"#, code: 9, message: "收藏失败")
        try assertAPIError(#"{"error_code":1,"error_msg":{"errmsg":"系统繁忙"}}"#, code: 1, message: "系统繁忙")
        try assertAPIError(#"{"error_code":"1","error":"请稍后重试"}"#, code: 1, message: "请稍后重试")
        try assertAPIError(#"{"error_code":7,"errmsg":"目标帖子不存在"}"#, code: 7, message: "目标帖子不存在")
    }

    func testStoreTargetUsesVisiblePostThenFallsBackToFirstLoadedPost() {
        XCTAssertEqual(TiebaStoreTarget.postID(loadedPostIDs: [101, 202, 303], lastVisiblePostID: 202), 202)
        XCTAssertEqual(TiebaStoreTarget.postID(loadedPostIDs: [101, 202, 303], lastVisiblePostID: 999), 101)
        XCTAssertEqual(TiebaStoreTarget.postID(loadedPostIDs: [101, 202, 303], lastVisiblePostID: nil), 101)
        XCTAssertEqual(TiebaStoreTarget.postID(loadedPostIDs: [], lastVisiblePostID: 202), 0)
    }

    private static let account = Account(uid: "12345", name: "收藏测试", portrait: "",
                                         bduss: "BDUSS", stoken: "STOKEN", tbs: "TBS",
                                         zid: "", cookie: "")

    private func makeClient() -> TiebaJSONClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StoreRequestProtocol.self]
        return TiebaJSONClient(accountProvider: { Self.account },
                               session: URLSession(configuration: configuration))
    }

    private func assertAPIError(_ json: String, code: Int, message: String,
                                file: StaticString = #filePath, line: UInt = #line) throws {
        do {
            _ = try TiebaJSONClient.decode(SimpleErrorResponse.self, from: Data(json.utf8))
            XCTFail("Expected API error for \(json)", file: file, line: line)
        } catch TiebaAPIError.apiError(let actualCode, let actualMessage) {
            XCTAssertEqual(actualCode, code, file: file, line: line)
            XCTAssertEqual(actualMessage, message, file: file, line: line)
        } catch {
            XCTFail("Expected TiebaAPIError.apiError, got \(error)", file: file, line: line)
        }
    }

    private func formValues(from request: URLRequest) throws -> [String: String] {
        let body: Data
        if let data = request.httpBody {
            body = data
        } else {
            let stream = try XCTUnwrap(request.httpBodyStream)
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4_096)
            while true {
                let count = buffer.withUnsafeMutableBytes {
                    stream.read($0.baseAddress!.assumingMemoryBound(to: UInt8.self), maxLength: $0.count)
                }
                guard count > 0 else { break }
                data.append(buffer, count: count)
            }
            body = data
        }
        let encoded = try XCTUnwrap(String(data: body, encoding: .utf8))
        let components = try XCTUnwrap(URLComponents(string: "https://capture.invalid/?\(encoded)"))
        return Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }
}

private final class StoreRequestProtocol: URLProtocol {
    nonisolated(unsafe) private static var responseJSON = #"{"error_code":"0"}"#
    nonisolated(unsafe) static var lastRequest: URLRequest?

    static func respond(_ json: String) {
        responseJSON = json
        lastRequest = nil
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.responseJSON.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
