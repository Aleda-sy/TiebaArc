import XCTest
@testable import TiebaArc

@MainActor
final class P39SignTests: XCTestCase {
    private var account: Account {
        Account(uid: "39", name: "签到测试", portrait: "", bduss: "fixture-bduss",
                stoken: "fixture-stoken", tbs: "fixture-tbs", zid: "", cookie: "")
    }

    private func data(_ text: String) -> Data { Data(text.utf8) }

    func testSignFormsMatchOfficialAndroidFields() {
        let config = OKSignRequest.configuration(account: account)
        XCTAssertEqual(config.path, "/c/f/forum/getforumlist")
        XCTAssertEqual(config.parameters["BDUSS"], "fixture-bduss")
        XCTAssertEqual(config.parameters["stoken"], "fixture-stoken")
        XCTAssertEqual(config.parameters["user_id"], "39")
        let page = OKSignRequest.guide(page: 2, account: account)
        XCTAssertEqual(page.parameters["sort_type"], "3")
        XCTAssertEqual(page.parameters["call_from"], "3")
        XCTAssertEqual(page.parameters["page_no"], "2")
        XCTAssertEqual(page.parameters["res_num"], "50")
        let single = OKSignRequest.single(name: "新百合", id: 34, tbs: account.tbs, account: account,
                                          fromWidget: "1")
        XCTAssertEqual(single.path, "/c/c/forum/sign")
        XCTAssertEqual(single.parameters["kw"], "新百合")
        XCTAssertEqual(single.parameters["fid"], "34")
        XCTAssertEqual(single.parameters["from_widget"], "1")
        XCTAssertEqual(single.headers["Cookie"], "ka=open")
        let batch = OKSignRequest.batch(ids: [34, 35], account: account)
        XCTAssertEqual(batch.parameters["forum_ids"], "34,35")
        XCTAssertEqual(batch.parameters["authsid"], "null")
        XCTAssertEqual(batch.parameters["tbs"], "fixture-tbs")
        let signed = Signer.signFormParams(single.parameters)
        XCTAssertNotNil(signed["sign"])
        XCTAssertEqual(TiebaJSONChannel.official.base, "https://c.tieba.baidu.com")
    }

    func testConfigurationRejectsServerErrorAndMissingFieldsInsteadOfDefaulting() throws {
        XCTAssertThrowsError(try OKSignConfiguration.decode(data(#"{"error_code":160002,"error_msg":"登录过期"}"#)))
        XCTAssertThrowsError(try OKSignConfiguration.decode(data(#"{"error_code":0}"#)))
        let config = try OKSignConfiguration.decode(data(#"{"error_code":"0","level":"6","msign_step_num":"2"}"#))
        XCTAssertEqual(config.minimumLevel, 6)
        XCTAssertEqual(config.batchSize, 2)
        let disabled = try OKSignConfiguration.decode(data(#"{"error_code":0,"can_use":"0"}"#))
        XCTAssertEqual(disabled.batchSize, 0)
    }

    func testGuideAcceptsBooleanHasMoreAndRejectsMissingList() throws {
        let page = try OKSignGuidePage.decode(data(#"{"error_code":0,"like_forum_has_more":true,"like_forum":[{"forum_id":"1","forum_name":"测试","level_id":"5","is_sign":"0"}]}"#))
        XCTAssertTrue(page.hasMore)
        XCTAssertEqual(page.forums.first?.id, 1)
        XCTAssertThrowsError(try OKSignGuidePage.decode(data(#"{"error_code":0}"#)))
        XCTAssertThrowsError(try OKSignGuidePage.decode(data(#"{"error_code":0,"is_login":0,"like_forum":[]}"#)))
    }

    func testSafeModeAllowsSigning() async {
        let prefs = AppPreferences.shared
        let original = prefs.safeMode
        prefs.safeMode = true
        defer { prefs.safeMode = original }
        var calls = 0
        var final: OKSigner.SignProgress?
        let client = OKSigner.Client(account: { self.account }, post: { request in
            calls += 1
            return self.data(request.path == "/c/f/forum/getforumlist"
                ? #"{"error_code":0,"can_use":0}"#
                : #"{"error_code":0,"like_forum":[]}"#)
        }, delay: {})
        let result = await OKSigner.run(account: account, client: client) { final = $0 }
        XCTAssertTrue(result)
        XCTAssertEqual(calls, 2)
        XCTAssertTrue(final?.finished == true)
        XCTAssertNil(final?.errorText)
    }

    func testMissingCredentialsHaveActionableError() async {
        var invalid = account
        invalid.tbs = ""
        var calls = 0
        var final: OKSigner.SignProgress?
        let client = OKSigner.Client(account: { invalid }, post: { _ in
            calls += 1
            return Data()
        }, delay: {})
        let result = await OKSigner.run(account: invalid, client: client) { final = $0 }
        XCTAssertFalse(result)
        XCTAssertEqual(calls, 0)
        XCTAssertTrue(final?.errorText?.contains("TBS") == true)
    }

    func testPaginationBatchPartialSuccessAndSingleFailureProgress() async {
        var guidePages: [String] = []
        var singles: [String] = []
        var progress: [OKSigner.SignProgress] = []
        let client = OKSigner.Client(account: { self.account }, post: { request in
            switch request.path {
            case "/c/f/forum/getforumlist":
                return self.data(#"{"error_code":0,"level":3,"msign_step_num":1}"#)
            case "/c/f/forum/forumGuide":
                guidePages.append(request.parameters["page_no"] ?? "")
                if request.parameters["page_no"] == "1" {
                    return self.data(#"{"error_code":0,"like_forum_has_more":true,"like_forum":[{"forum_id":1,"forum_name":"甲","level_id":5,"is_sign":0},{"forum_id":9,"forum_name":"已签","is_sign":1}]}"#)
                }
                return self.data(#"{"error_code":0,"like_forum_has_more":false,"like_forum":[{"forum_id":1,"forum_name":"甲","level_id":5,"is_sign":0},{"forum_id":2,"forum_name":"乙","level_id":1,"is_sign":0}]}"#)
            case "/c/c/forum/msign":
                XCTAssertEqual(request.parameters["forum_ids"], "1")
                return self.data(#"{"error_code":0,"info":[{"forum_id":"1","signed":"1"}]}"#)
            default:
                singles.append(request.parameters["kw"] ?? "")
                return self.data(#"{"error_code":1,"error_msg":"服务端拒绝签到"}"#)
            }
        }, delay: {})
        let result = await OKSigner.run(account: account, failAutoStop: false, client: client) { progress.append($0) }
        XCTAssertFalse(result)
        XCTAssertEqual(guidePages, ["1", "2"])
        XCTAssertEqual(singles, ["乙"])
        XCTAssertEqual(progress.last?.total, 2)
        XCTAssertEqual(progress.last?.signedCount, 2)
        XCTAssertEqual(progress.last?.failureCount, 1)
        XCTAssertTrue(progress.last?.completedNormally == true)
        XCTAssertEqual(progress.last?.successCount, 1)
        XCTAssertEqual(progress.last?.skippedCount, 1)
        XCTAssertEqual(progress.last?.failureCount, 1)
        XCTAssertTrue(progress.last?.errorText?.contains("乙") == true)
        XCTAssertTrue(progress.contains { $0.currentForum == "乙" && $0.currentIndex == 2 })
    }

    func testConfigurationErrorIsReportedWithoutRequestingGuide() async {
        var paths: [String] = []
        var final: OKSigner.SignProgress?
        let client = OKSigner.Client(account: { self.account }, post: { request in
            paths.append(request.path)
            return self.data(#"{"error_code":"160002","error_msg":"请重新登录"}"#)
        }, delay: {})
        let result = await OKSigner.run(account: account, client: client) { final = $0 }
        XCTAssertFalse(result)
        XCTAssertEqual(paths, ["/c/f/forum/getforumlist"])
        XCTAssertTrue(final?.errorText?.contains("重新登录") == true)
    }

    func testBatchFailureRecoveredBySingleDoesNotLeaveFalseFailure() async {
        var final: OKSigner.SignProgress?
        let client = OKSigner.Client(account: { self.account }, post: { request in
            switch request.path {
            case "/c/f/forum/getforumlist": return self.data(#"{"error_code":0,"level":1,"msign_step_num":2}"#)
            case "/c/f/forum/forumGuide":
                return self.data(#"{"error_code":0,"like_forum":[{"forum_id":1,"forum_name":"甲","level_id":2,"is_sign":0}]}"#)
            case "/c/c/forum/msign": return self.data(#"{"error_code":1,"error_msg":"批签暂不可用"}"#)
            default: return self.data(#"{"error_code":0,"user_info":{"is_sign_in":"1"}}"#)
            }
        }, delay: {})
        let result = await OKSigner.run(account: account, client: client) { final = $0 }
        XCTAssertTrue(result)
        XCTAssertEqual(final?.successCount, 1)
        XCTAssertEqual(final?.failureCount, 0)
        XCTAssertNil(final?.errorText)
    }

    func testAccountSwitchStopsBeforeNextRequest() async {
        var active: Account? = account
        var calls = 0
        var final: OKSigner.SignProgress?
        let client = OKSigner.Client(account: { active }, post: { _ in
            calls += 1
            active = nil
            return self.data(#"{"error_code":0,"level":1,"msign_step_num":2}"#)
        }, delay: {})
        let result = await OKSigner.run(account: account, client: client) { final = $0 }
        XCTAssertFalse(result)
        XCTAssertEqual(calls, 1)
        XCTAssertTrue(final?.errorText?.contains("账号") == true)
    }

    func testCancellationEndsWithExplicitMessage() async {
        var final: OKSigner.SignProgress?
        let client = OKSigner.Client(account: { self.account }, post: { request in
            if request.path == "/c/f/forum/forumGuide" {
                return self.data(#"{"error_code":0,"like_forum":[{"forum_id":1,"forum_name":"甲","is_sign":0},{"forum_id":2,"forum_name":"乙","is_sign":0}]}"#)
            }
            return self.data(#"{"error_code":0}"#)
        }, delay: { throw CancellationError() })
        let result = await OKSigner.run(account: account, useMSign: false, client: client) { final = $0 }
        XCTAssertFalse(result)
        XCTAssertTrue(final?.finished == true)
        XCTAssertEqual(final?.signedCount, 1)
        XCTAssertTrue(final?.errorText?.contains("停止") == true)
    }
}
