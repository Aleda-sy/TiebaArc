import XCTest
@testable import TiebaArc
import SwiftProtobuf

/// 协议层单测：签名、multipart 信封、CommonRequest 字段、错误探测。
/// 这些断言全部对照 Android 端源码的逐字面量核对（见各注释中的 file:line）。
final class ProtocolTests: XCTestCase {

    func testLoginOnlyAcceptsHTTPSOnTiebaPersonalCenterPath() {
        typealias Login = LoginWebView.Coordinator
        XCTAssertTrue(Login.isOnTiebaMine(URL(string: "https://tieba.baidu.com/index/tbwise/mine")!))
        XCTAssertTrue(Login.isOnTiebaMine(URL(string: "https://tiebac.baidu.com/index/tbwise/mine")!))
        XCTAssertFalse(Login.isOnTiebaMine(URL(string: "http://tieba.baidu.com/index/tbwise/mine")!))
        XCTAssertFalse(Login.isOnTiebaMine(URL(string: "https://tieba.baidu.com/index/tbwise-other/mine")!))
        XCTAssertFalse(Login.isOnTiebaMine(URL(string: "https://tieba.baidu.com.example.org/index/tbwise/mine")!))
        XCTAssertFalse(Login.isOnTiebaMine(URL(string: "https://tieba.baidu.com:444/index/tbwise/mine")!))
        XCTAssertTrue(LoginView.isBaiduCookieDomain(".baidu.com"))
        XCTAssertFalse(LoginView.isBaiduCookieDomain("notbaidu.com"))
        XCTAssertFalse(LoginView.isBaiduCookieDomain("baidu.com.example.org"))
    }

    func testLoginCookieScopeAndDuplicateResolution() throws {
        func cookie(_ name: String, _ value: String, domain: String, path: String = "/",
                    secure: Bool = false) throws -> HTTPCookie {
            var properties: [HTTPCookiePropertyKey: Any] = [
                .name: name, .value: value, .domain: domain, .path: path,
            ]
            if secure { properties[.secure] = "TRUE" }
            return try XCTUnwrap(HTTPCookie(properties: properties))
        }
        let cookies = try [
            cookie("BDUSS", "parent", domain: ".baidu.com"),
            cookie("BDUSS", "host", domain: "tieba.baidu.com"),
            cookie("bduss", "more-specific", domain: ".baidu.com", path: "/index/tbwise"),
            cookie("STOKEN", "wrong-path", domain: "tieba.baidu.com", path: "/index/tb"),
            cookie("STOKEN", "auth", domain: ".baidu.com", secure: true),
            cookie("unrelated", "sibling", domain: "wappass.baidu.com"),
        ]
        let https = URL(string: "https://tieba.baidu.com/index/tbwise/mine")!
        let selected = LoginWebView.Coordinator.cookies(for: https, from: cookies)
        XCTAssertEqual(selected.map(\.value).sorted(), ["auth", "more-specific"])
        let http = URL(string: "http://tieba.baidu.com/index/tbwise/mine")!
        XCTAssertEqual(LoginWebView.Coordinator.cookies(for: http, from: cookies).map(\.value), ["more-specific"])
    }

    func testUploadChunkPlanAndEnvelope() {
        XCTAssertEqual(ImageUploader.chunkRanges(byteCount: 512_001), [0..<512_000, 512_000..<512_001])
        XCTAssertEqual(ImageUploader.chunkRanges(byteCount: 512_000), [0..<512_000])
        XCTAssertEqual(ImageUploader.resourceID(for: Data("abc".utf8)), "900150983CD24FB0D6963F7D28E17F72512000")
        let body = ImageUploader.chunkBody(
            data: Data("abc".utf8), number: 2, isFinal: true, resourceID: "id",
            byteCount: 512_003, width: 400, height: 300, original: true,
            forumName: "测试", watermark: 0, common: ["_client_version": "12.52.1.0"])
        let wire = String(decoding: body, as: UTF8.self)
        XCTAssertTrue(wire.contains("name=\"isFinish\"\r\n\r\n1\r\n"))
        XCTAssertTrue(wire.contains("name=\"saveOrigin\"\r\n\r\n1\r\n"))
        XCTAssertTrue(wire.contains("name=\"sign\""))
        XCTAssertTrue(wire.hasSuffix("name=\"chunk\"; filename=\"file\"\r\n\r\nabc\r\n--\(ProtobufEnvelope.boundary)--\r\n"))
    }

    // MARK: - 签名（Android SortAndSignInterceptor.kt:83 calculateSign）

    func testFormSignMatchesAndroidAlgorithm() {
        // sign = MD5(参数名排序后 name=value 无分隔符拼接 + "tiebaclient!!!")
        let params: [String: String] = [
            "_client_version": "12.52.1.0",
            "kw": "李毅",
            "tbs": "abc123",
        ]
        let signed = Signer.signFormParams(params)
        // 手工构造期望值
        let raw = "_client_version=12.52.1.0kw=李毅tbs=abc123"
        let expected = Signer.md5Hex(raw + "tiebaclient!!!")
        XCTAssertEqual(signed["sign"], expected)
    }

    func testNoSignWhenClientVersionAbsent() {
        let params: [String: String] = ["kw": "李毅"]
        XCTAssertNil(Signer.signFormParams(params)["sign"])
    }

    func testMultipartSignOnlyWithClientVersion() {
        // V12/V12_POST/V22 信封不含 _client_version → 不签名
        let noVersion: [(name: String, value: String)] = [("stoken", "s")]
        XCTAssertNil(Signer.signMultipart(nonFileParts: noVersion))

        let withVersion: [(name: String, value: String)] = [
            ("_client_version", "11.10.8.6"), ("stoken", "s"),
        ]
        let sign = Signer.signMultipart(nonFileParts: withVersion)
        XCTAssertNotNil(sign)
        // 排序后 _client_version 在前
        let raw = "_client_version=11.10.8.6stoken=s"
        XCTAssertEqual(sign, Signer.md5Hex(raw + "tiebaclient!!!"))
    }

    // MARK: - multipart 信封（Android ProtobufRequest.kt:28 buildProtobufRequestBody）

    func testEnvelopeV12HasNoClientVersionPart() {
        let body = ProtobufEnvelope.build(data: Data([0x0A, 0x01]), sToken: nil)
        let text = String(decoding: body, as: UTF8.self)
        XCTAssertFalse(text.contains("_client_version"), "V12 信封不应含 _client_version part")
        XCTAssertFalse(text.contains("sign"), "V12 信封不应含 sign part")
        XCTAssertTrue(text.contains("Content-Disposition: form-data; name=\"data\"; filename=\"file\""))
        XCTAssertTrue(text.hasPrefix("--\(ProtobufEnvelope.boundary)\r\n"))
        XCTAssertTrue(text.hasSuffix("--\(ProtobufEnvelope.boundary)--\r\n"))
    }

    func testEnvelopePartOrderStokenThenData() {
        let body = ProtobufEnvelope.build(data: Data([0xFF]), sToken: "STOKEN123")
        let text = String(decoding: body, as: UTF8.self)
        let stokenIdx = text.range(of: "name=\"stoken\"")!.lowerBound
        let dataIdx = text.range(of: "name=\"data\"")!.lowerBound
        XCTAssertLessThan(stokenIdx, dataIdx, "part 顺序必须是 stoken → data")
    }

    func testEnvelopeNoStokenWhenNilOrEmpty() {
        for token in [nil, ""] as [String?] {
            let text = String(decoding: ProtobufEnvelope.build(data: Data([0x01]), sToken: token), as: UTF8.self)
            XCTAssertFalse(text.contains("name=\"stoken\""))
        }
    }

    func testBoundaryIsFixed() {
        XCTAssertEqual(ProtobufEnvelope.boundary, "--------7da3d81520810*")
        XCTAssertEqual(ProtobufEnvelope.contentType,
                       "multipart/form-data; boundary=--------7da3d81520810*")
    }

    /// 签名通道（OFFICIAL_PROTOBUF_TIEBA_API）：commonParts 注入后信封自动签名，
    /// 且 part 顺序为「非文件 part 按 name 升序 → sign → data(file)」
    /// （Android SortAndSignInterceptor multipart 分支 + CommonParamInterceptor）
    func testEnvelopeSignedChannelPartOrder() throws {
        let body = ProtobufEnvelope.build(
            data: Data([0x0A, 0x01]), sToken: "ST",
            clientVersion: .v12,
            commonParts: [("_client_version", "12.52.1.0"), ("BDUSS", "bd"), ("kw", "李毅")])
        let text = String(decoding: body, as: UTF8.self)
        // 非文件 part 按 name 升序：BDUSS < _client_version < kw < stoken
        let bIdx = try XCTUnwrap(text.range(of: "name=\"BDUSS\"")).lowerBound
        let cvIdx = try XCTUnwrap(text.range(of: "name=\"_client_version\"")).lowerBound
        let kwIdx = try XCTUnwrap(text.range(of: "name=\"kw\"")).lowerBound
        let stIdx = try XCTUnwrap(text.range(of: "name=\"stoken\"")).lowerBound
        let signIdx = try XCTUnwrap(text.range(of: "name=\"sign\"")).lowerBound
        let dataIdx = try XCTUnwrap(text.range(of: "name=\"data\"")).lowerBound
        XCTAssertLessThan(bIdx, cvIdx)
        XCTAssertLessThan(cvIdx, kwIdx)
        XCTAssertLessThan(kwIdx, stIdx)
        XCTAssertLessThan(stIdx, signIdx)
        XCTAssertLessThan(signIdx, dataIdx)
        // 签名内容：排序后拼接（与 Android calculateSign 输入一致）
        let expected = Signer.md5Hex("BDUSS=bd_client_version=12.52.1.0kw=李毅stoken=STtiebaclient!!!")
        XCTAssertTrue(text.contains("\r\n\(expected)\r\n"), "sign part 值应为排序拼接的 MD5")
    }

    /// 无 commonParts 的 V12 信封不签名（回归保护）
    func testEnvelopeUnsignedChannelStillNoSign() {
        let body = ProtobufEnvelope.build(data: Data([0x01]), sToken: "ST",
                                          clientVersion: .v12,
                                          commonParts: [("kw", "李毅")])
        let text = String(decoding: body, as: UTF8.self)
        XCTAssertFalse(text.contains("name=\"sign\""), "无 _client_version 时不签名")
        XCTAssertFalse(text.contains("name=\"_client_version\""))
    }

    // MARK: - CommonRequest（Android ProtobufRequest.kt:103-150）

    func testV12CommonRequestConstants() {
        let r = CommonRequestBuilder.build(.v12, account: nil)
        XCTAssertEqual(r.clientVersion, "12.52.1.0")
        XCTAssertEqual(r.frameworkVer, "3340042")
        XCTAssertEqual(r.sdkVer, "2.34.0")
        XCTAssertEqual(r.swanGameVer, "1038000")
        XCTAssertEqual(r.from, "1020031h")
        XCTAssertEqual(r.clientType, 2)
        XCTAssertEqual(r.cmode, 1)
        XCTAssertEqual(r.legoLibVersion, "3.0.0")
        XCTAssertEqual(r.pversion, "1.0.3")
        XCTAssertEqual(r.netType, 1)
        XCTAssertEqual(r.isTeenager, 0)
        XCTAssertEqual(r.oaid, "")
        XCTAssertEqual(r.phoneImei, "000000000000000")
        // V12 的 android_id 是 base64 编码
        XCTAssertEqual(r.androidID, Data(DeviceIdentity.shared.androidId.utf8).base64EncodedString())
        XCTAssertFalse(r.tbs.isEmpty == false && !r.tbs.isEmpty, "V12 不设置 tbs")
    }

    func testV22CommonRequestDiffersFromV12() {
        let r = CommonRequestBuilder.build(.v22, account: nil)
        XCTAssertEqual(r.clientVersion, "22.10.1.0")
        XCTAssertEqual(r.frameworkVer, "4220001")
        XCTAssertEqual(r.sdkVer, "3.36.0")
        XCTAssertEqual(r.swanGameVer, "2035000")
    }

    func testThreadPageCursorSkipsDuplicatedPnOneAndKeepsPageAfterFailure() {
        var cursor = ThreadPageCursor()
        XCTAssertEqual(cursor.requestedPage(forNextPage: true), 0)
        cursor.commit(requestedPage: 0, responseCurrentPage: 1, hasMore: true)
        XCTAssertEqual(cursor.requestedPage(forNextPage: true), 2)
        // A failed request never calls commit, so retry must use the same pn.
        XCTAssertEqual(cursor.requestedPage(forNextPage: true), 2)
        cursor.commit(requestedPage: 2, responseCurrentPage: 2, hasMore: true)
        XCTAssertEqual(cursor.requestedPage(forNextPage: true), 3)
        XCTAssertEqual(cursor.requestedPage(forNextPage: false), 0)
    }

    func testUniqueItemsFiltersExistingAndInPageDuplicateIDs() {
        let appended = uniqueItems([("a", 1), ("b", 2), ("b duplicate", 2), ("c", 3)],
                                   existingIDs: Set([1]), id: \.1)
        XCTAssertEqual(appended.map(\.0), ["b", "c"])
    }

    func testThreadPageCursorSkipsDuplicatePnWhenLoadingPreviousPage() {
        XCTAssertEqual(ThreadPageCursor.previousPage(before: 2), 0)
        XCTAssertEqual(ThreadPageCursor.previousPage(before: 4), 3)
        XCTAssertNil(ThreadPageCursor.previousPage(before: 0))
    }

    func testSequentialPageCursorRetriesUncommittedPageAfterFailure() {
        var cursor = SequentialPageCursor()
        XCTAssertEqual(cursor.requestedPage(refresh: true), 1)
        cursor.commit(page: 1)
        XCTAssertEqual(cursor.requestedPage(refresh: false), 2)
        // A failed request does not commit; a later attempt asks for page 2 again.
        XCTAssertEqual(cursor.requestedPage(refresh: false), 2)
        cursor.commit(page: 2)
        XCTAssertEqual(cursor.requestedPage(refresh: false), 3)
        XCTAssertEqual(cursor.requestedPage(refresh: true), 1)
    }

    func testRequestGenerationInvalidatesOlderResponses() {
        var generation = RequestGeneration()
        let oldRequest = generation.begin()
        let newRequest = generation.begin()
        XCTAssertFalse(generation.isCurrent(oldRequest))
        XCTAssertTrue(generation.isCurrent(newRequest))
    }

    func testQueryPaginationRetainsCommittedQueryAfterFailedRefresh() {
        var cursor = QueryPageCursor<String>()
        XCTAssertNil(cursor.nextPage(for: "latest"))
        cursor.commit(query: "latest", page: 1, hasMore: true)
        cursor.commit(query: "latest", page: 2, hasMore: true)

        // An unsuccessful refresh for another query does not commit its first page.
        XCTAssertNil(cursor.nextPage(for: "good"))
        XCTAssertEqual(cursor.nextPage(for: "latest"), 3)
        XCTAssertEqual(cursor.nextPage(for: "latest"), 3)

        cursor.commit(query: "good", page: 1, hasMore: true)
        XCTAssertEqual(cursor.nextPage(for: "good"), 2)
        XCTAssertNil(cursor.nextPage(for: "latest"))
        cursor.commit(query: "good", page: 2, hasMore: false)
        XCTAssertNil(cursor.nextPage(for: "good"))
    }

    func testScreenMetricsDerivesStablePositivePixelDimensions() {
        let metrics = ScreenMetrics(pixelSize: CGSize(width: 1179.8, height: 2556.2))
        XCTAssertEqual(metrics.width, 1179)
        XCTAssertEqual(metrics.height, 2556)

        let invalid = ScreenMetrics(pixelSize: .zero)
        XCTAssertEqual(invalid.width, 1)
        XCTAssertEqual(invalid.height, 1)
    }

    func testMSignSplitsEligibleUniqueIDsInOrder() {
        let forums: [(id: Int64?, level: Int64)] = [(1, 5), (2, 2), (3, 7), (nil, 9), (3, 9), (4, 6), (5, 8), (6, 7)]
        XCTAssertEqual(mSignBatches(forums, minimumLevel: 5, maximumCount: 2, id: \.id, level: \.level),
                       [[1, 3], [4, 5], [6]])
    }

    func testMSignEligibilityHandlesNonPositiveMaximum() {
        let forums: [(id: Int64?, level: Int64)] = [(1, 10), (2, 10)]
        XCTAssertTrue(mSignBatches(forums, minimumLevel: 1, maximumCount: 0, id: \.id, level: \.level).isEmpty)
    }

    func testMSignReadsTopLevelConfirmedResults() throws {
        let payload = #"{"error_code":"0","info":[{"forum_id":"4","signed":"1"},{"forum_id":"5","signed":"0"},{"forum_id":"4","signed":"1"}]}"#
        let response = try TiebaJSONClient.decode(MultiSignResponse.self, from: Data(payload.utf8))
        XCTAssertEqual(response.confirmedSignedIDs, [4])
    }

    @MainActor
    func testBlockRulesApplyKeywordsToCommentsAndRejectDuplicateAuthors() throws {
        let suite = "TiebaArcTests.Blocks.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let blocks = BlockManager(defaults: defaults)
        let blacklist = BlockManager.categoryBlackList
        XCTAssertTrue(blocks.add(category: blacklist, keywords: ["示例"], isRegex: false))
        XCTAssertFalse(blocks.add(category: blacklist, keywords: ["("], isRegex: true))
        XCTAssertTrue(blocks.addUser(category: blacklist, username: "someone", uid: "10"))
        XCTAssertFalse(blocks.addUser(category: blacklist, username: "renamed", uid: "10"))
        XCTAssertEqual(blocks.visibility(authorID: 0, authorName: nil, comment: nil, hideBlocked: false), .visible)
        XCTAssertEqual(blocks.visibility(authorID: 0, authorName: nil, comment: "示例评论", hideBlocked: false), .hidden)
        XCTAssertEqual(blocks.visibility(authorID: 10, authorName: nil, comment: "示例评论", hideBlocked: false), .blocked)
        XCTAssertEqual(blocks.visibility(authorID: 10, authorName: nil, comment: nil, hideBlocked: true), .hidden)
    }

    func testV12PostHasTbsAndDeviceScore() {
        let acc = Account(uid: "1", name: "n", portrait: "", bduss: "b", stoken: "s",
                          tbs: "TBSVAL", zid: "", cookie: "")
        let r = CommonRequestBuilder.build(.v12Post, account: acc)
        XCTAssertEqual(r.clientVersion, "12.35.1.0")
        XCTAssertEqual(r.tbs, "TBSVAL")
        XCTAssertFalse(r.deviceScore.isEmpty)
        // V12_POST 的 android_id 不做 base64
        XCTAssertEqual(r.androidID, DeviceIdentity.shared.androidId)
    }

    func testUserAgentAppendsClientVersion() {
        let ua = CommonRequestBuilder.userAgent("tieba/12.52.1.0")
        XCTAssertTrue(ua.hasSuffix(" tieba/12.52.1.0"))
        XCTAssertEqual(CommonRequestBuilder.userAgent(nil), CommonRequestBuilder.defaultUserAgent)
    }

    // MARK: - 设备指纹（与 Android CuidUtils / UIDUtil 一致）

    func testCuidFormat() {
        let d = DeviceIdentity.shared
        XCTAssertEqual(d.cUID.count, 32, "cUID 是 MD5 十六进制串")
        XCTAssertTrue(d.cUID.allSatisfy { $0.isHexDigit })
        XCTAssertTrue(d.newCUID.hasPrefix(d.cUID + "|V"))
        XCTAssertTrue(d.c3Aid.hasPrefix("A00-"))
        let parts = d.c3Aid.split(separator: "-")
        XCTAssertEqual(parts.count, 3, "c3_aid 形如 A00-XXX-YYY")
        XCTAssertEqual(parts[0], "A00")
        XCTAssertEqual(d.finalCUID, "\(d.cUID)|000000000000000")
    }

    func testDeviceIdentityIsStable() {
        // 单例 + UserDefaults 持久化：重复读取必须一致
        XCTAssertEqual(DeviceIdentity.shared.cUID, DeviceIdentity.shared.cUID)
        XCTAssertEqual(DeviceIdentity.shared.newCUID, DeviceIdentity.shared.newCUID)
        XCTAssertEqual(DeviceIdentity.shared.c3Aid, DeviceIdentity.shared.c3Aid)
    }

    // MARK: - 错误码探测（Android ProtoFailureResponseInterceptor.kt）

    func testErrorProbeReadsErrorCode() throws {
        var err = Tieba_Error()
        err.errorCode = 340006
        err.errorMsg = "未知错误"
        var resp = Tieba_ProtoCommonResponse()
        resp.error = err
        let data = try resp.serializedData()
        let decoded = try Tieba_ProtoCommonResponse(serializedBytes: data)
        XCTAssertTrue(decoded.hasError)
        XCTAssertEqual(decoded.error.errorCode, 340006)
        XCTAssertEqual(TiebaAPIError.message(from: decoded.error), "未知错误")
    }

    // MARK: - 登录持久化（App 重启不丢登录）

    /// AccountStore 写入后必须能读回（模拟 App 重启后的 keychain/兜底读取）。
    /// 若此测试失败，说明登录持久化有 bug（用户验收曾报告重启丢登录）。
    func testAccountStoreRoundtrip() {
        let store = AccountStore()
        let acc = Account(uid: "99991", name: "验收测试", portrait: "", bduss: "TEST_BDUSS",
                          stoken: "ST", tbs: "TBS", zid: "", cookie: "BDUSS=TEST_BDUSS")
        store.save(acc)
        // 新实例 = 模拟重启后的全新读取
        let reloaded = AccountStore().load()
        XCTAssertNotNil(reloaded, "保存后读回应非 nil（keychain 或兜底必须有一个生效）")
        XCTAssertEqual(reloaded?.uid, "99991")
        XCTAssertEqual(reloaded?.bduss, "TEST_BDUSS")
        XCTAssertEqual(reloaded?.tbs, "TBS")
        // 清理测试数据
        store.remove(uid: "99991")
        XCTAssertNil(AccountStore().all().first { $0.uid == "99991" })
    }

    /// 多账号切换持久化
    func testAccountStoreMultiAccount() {
        let store = AccountStore()
        let originalUIDs = Set(store.all().map(\.uid))
        let originalCurrentUID = store.currentUid()
        let a = Account(uid: "80001", name: "A", portrait: "", bduss: "BA", stoken: "S",
                        tbs: "", zid: "", cookie: "")
        let b = Account(uid: "80002", name: "B", portrait: "", bduss: "BB", stoken: "S",
                        tbs: "", zid: "", cookie: "")
        defer {
            store.remove(uid: a.uid)
            store.remove(uid: b.uid)
            if originalUIDs.contains(originalCurrentUID) {
                store.setCurrent(uid: originalCurrentUID)
            }
        }
        store.save(a)
        store.save(b)
        XCTAssertEqual(store.all().count, originalUIDs.count + 2)
        store.setCurrent(uid: "80001")
        XCTAssertEqual(AccountStore().load()?.uid, "80001")
        store.remove(uid: "80001")
        let remainingUIDs = Set(store.all().map(\.uid))
        XCTAssertTrue(remainingUIDs.contains("80002"))
        XCTAssertTrue(remainingUIDs.contains(store.load()?.uid ?? ""),
                      "移除当前账号后应自动切到剩余账号")
        store.remove(uid: "80002")
        XCTAssertFalse(store.all().contains { $0.uid == a.uid || $0.uid == b.uid })
        XCTAssertEqual(Set(store.all().map(\.uid)), originalUIDs)
    }
}
