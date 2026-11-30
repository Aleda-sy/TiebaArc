import XCTest
@testable import TiebaArc

private final class UpdateEndpointProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var recordedURLs: [URL] = []

    static func reset() {
        lock.lock()
        recordedURLs = []
        lock.unlock()
    }

    static var requests: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return recordedURLs
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        Self.lock.lock()
        Self.recordedURLs.append(url)
        Self.lock.unlock()

        if url.host == "cdn.jsdelivr.net" {
            let body = """
            {"tag_name":"1.1.0","body":"Release notes","html_url":"https://github.com/Tesget512/TiebaArc/releases/tag/1.1.0","assets":[{"name":"TiebaArc-1.1.0-adhoc.ipa","browser_download_url":"https://github.com/Tesget512/TiebaArc/releases/download/1.1.0/TiebaArc-1.1.0-adhoc.ipa","size":9103868}]}
            """
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
        }
    }

    override func stopLoading() {}
}

final class P55UpdateCenterTests: XCTestCase {
    func testAutomaticCheckSkipsOnboardingAndConcurrentChecks() {
        XCTAssertFalse(AutomaticUpdateCheckPolicy.shouldCheck(
            isOnboardingPresented: true,
            isChecking: false,
            didCheckThisLaunch: false,
            lastCheckInProcess: nil,
            now: 1_000
        ))
        XCTAssertFalse(AutomaticUpdateCheckPolicy.shouldCheck(
            isOnboardingPresented: false,
            isChecking: true,
            didCheckThisLaunch: false,
            lastCheckInProcess: nil,
            now: 1_000
        ))
    }

    func testAutomaticCheckAllowsColdLaunchAndThrottlesForegroundForSixHours() {
        XCTAssertTrue(AutomaticUpdateCheckPolicy.shouldCheck(
            isOnboardingPresented: false,
            isChecking: false,
            didCheckThisLaunch: false,
            lastCheckInProcess: 900_000,
            now: 900_001
        ))
        XCTAssertFalse(AutomaticUpdateCheckPolicy.shouldCheck(
            isOnboardingPresented: false,
            isChecking: false,
            didCheckThisLaunch: true,
            lastCheckInProcess: 1_000,
            now: 22_599
        ))
        XCTAssertTrue(AutomaticUpdateCheckPolicy.shouldCheck(
            isOnboardingPresented: false,
            isChecking: false,
            didCheckThisLaunch: true,
            lastCheckInProcess: 1_000,
            now: 22_600
        ))
    }

    func testAutomaticCheckTimestampIsRecordedOnlyAfterSuccess() {
        var state = AutomaticUpdateCheckState()
        XCTAssertFalse(state.shouldCheck(isOnboardingPresented: false, isChecking: false, now: 9_999))
        state.resolveStartup()
        state.record(success: false, at: 10_000)
        XCTAssertTrue(state.shouldCheck(isOnboardingPresented: false, isChecking: false, now: 10_001))
        state.record(success: true, at: 10_001)
        XCTAssertFalse(state.shouldCheck(isOnboardingPresented: false, isChecking: false, now: 10_002))
        XCTAssertTrue(state.shouldCheck(isOnboardingPresented: false, isChecking: false, now: 31_601))
    }

    func testUpdateSheetSummarySkipsMarkdownHeadingsAndKeepsOnlyShortHighlights() {
        let summary = AboutReleaseSummary.make(from: """
        # TiebaArc 1.1.0 Release Note
        ## 新功能
        ### 大屏与折叠设备
        - 支持分别设置横屏和竖屏列表栏数。
        - 设置文案会说明折叠设备闭合时的行为。
        ## 修复
        - 修复一个较长的后续条目，不应挤满更新提醒窗口。
        """)

        XCTAssertEqual(
            summary,
            "支持分别设置横屏和竖屏列表栏数。\n设置文案会说明折叠设备闭合时的行为。"
        )
        XCTAssertFalse(summary.contains("#"))
        XCTAssertFalse(summary.contains("修复"))
    }

    func testReleaseSummaryPrefersPlainTextSummaryFromMetadata() throws {
        let json = #"""
        {
          "tag_name":"1.1.1",
          "summary":"更新检查更可靠，下载进度清晰可见。",
          "body":"## 新功能\n\n- 原始 Markdown 更新说明",
          "html_url":"https://github.com/Tesget512/TiebaArc/releases/tag/1.1.1",
          "assets":[]
        }
        """#
        let release = try JSONDecoder().decode(AboutRelease.self, from: Data(json.utf8))

        XCTAssertEqual(release.displaySummary, "更新检查更可靠，下载进度清晰可见。")
    }

    func testReleaseSummaryCleansMarkdownFromBodyWhenMetadataSummaryIsMissing() throws {
        let json = #"""
        {
          "tag_name":"1.1.1",
          "body":"## 新功能\n\n- **下载进度** 更清晰，见 `关于` 页面。",
          "html_url":"https://github.com/Tesget512/TiebaArc/releases/tag/1.1.1",
          "assets":[]
        }
        """#
        let release = try JSONDecoder().decode(AboutRelease.self, from: Data(json.utf8))

        XCTAssertEqual(release.displaySummary, "下载进度 更清晰，见 关于 页面。")
        XCTAssertFalse(release.displaySummary.contains("**"))
        XCTAssertFalse(release.displaySummary.contains("`"))
    }

    func testFullReleaseNotesExposeCompleteBodyAndHideEmptyBody() throws {
        let withNotes = AboutRelease(
            tagName: "1.1.1",
            summary: "更新摘要",
            body: "## 新功能\n\n- 完整更新条目\n- 第二条详细说明",
            pageURL: URL(string: "https://example.com/release")!,
            assets: []
        )
        let withoutNotes = AboutRelease(
            tagName: "1.1.1",
            summary: "更新摘要",
            body: " \n\t ",
            pageURL: URL(string: "https://example.com/release")!,
            assets: []
        )

        XCTAssertEqual(withNotes.fullReleaseNotes, "## 新功能\n\n- 完整更新条目\n- 第二条详细说明")
        XCTAssertNil(withoutNotes.fullReleaseNotes)
    }

    func testCDNCheckOrderPlacesGitHubAPILast() {
        XCTAssertEqual(AboutUpdateEndpoints.checkURLs.map(\.host), [
            "fastly.jsdelivr.net",
            "cdn.jsdelivr.net",
            "ghfast.top",
            "gh-proxy.com",
            "api.github.com"
        ])
    }

    @MainActor
    func testCheckFallsBackAcrossSourcesAndReturnsValidRelease() async {
        UpdateEndpointProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UpdateEndpointProtocol.self]
        let model = AboutUpdateModel(session: URLSession(configuration: configuration))

        let release = await model.check(currentVersion: "1.0.2", prioritizeGitHubAPI: false)

        XCTAssertEqual(release?.version.rawValue, "1.1.0")
        XCTAssertEqual(UpdateEndpointProtocol.requests.map(\.host), [
            "fastly.jsdelivr.net", "cdn.jsdelivr.net"
        ])
        XCTAssertEqual(model.statusMessage, "发现新版本 1.1.0")
    }

    func testDownloadRoutesPreferAcceleratorsThenOfficialDirectLink() throws {
        let json = #"""
        {
          "tag_name":"1.1.1",
          "body":"Release notes",
          "html_url":"https://github.com/Tesget512/TiebaArc/releases/tag/1.1.1",
          "assets":[
            {
              "name":"TiebaArc-1.1.1-adhoc.ipa",
              "browser_download_url":"https://github.com/Tesget512/TiebaArc/releases/download/1.1.1/TiebaArc-1.1.1-adhoc.ipa",
              "size":null
            }
          ]
        }
        """#
        let release = try JSONDecoder().decode(AboutRelease.self, from: Data(json.utf8))

        XCTAssertNil(release.ipaAsset?.size)
        XCTAssertEqual(AboutUpdateEndpoints.downloadURLs(for: release).map(\.host), [
            "ghfast.top", "gh-proxy.com", "github.com"
        ])
        XCTAssertEqual(AboutUpdateEndpoints.downloadURLs(for: release).last?.absoluteString,
                       release.ipaAsset?.downloadURL.absoluteString)
    }

    func testDownloadProgressUsesContentLengthBeforeAssetSizeAndNormalizes() {
        XCTAssertEqual(UpdateProgress.fraction(downloadedBytes: 5, totalBytes: 10), 0.5)
        XCTAssertEqual(UpdateProgress.fraction(downloadedBytes: 20, totalBytes: 10), 1)
        XCTAssertNil(UpdateProgress.fraction(downloadedBytes: 10, totalBytes: nil))
        XCTAssertEqual(UpdateProgress.expectedBytes(responseLength: 0, assetSize: 200), 200)
        XCTAssertEqual(UpdateProgress.expectedBytes(responseLength: 100, assetSize: 200), 100)
    }

    func testIPAValidationRejectsHTMLAndAcceptsZIPLocalFileHeader() {
        XCTAssertTrue(IPADownloadValidation.hasValidArchiveHeader(
            Data([0x50, 0x4B, 0x03, 0x04, 0x00])
        ))
        XCTAssertFalse(IPADownloadValidation.hasValidArchiveHeader(
            Data("<html>not an IPA</html>".utf8)
        ))
        XCTAssertFalse(IPADownloadValidation.hasValidArchiveHeader(
            Data([0x50, 0x4B, 0x05, 0x06])
        ))
    }
}
