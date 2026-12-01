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
            didCheckThisLaunch: false
        ))
        XCTAssertFalse(AutomaticUpdateCheckPolicy.shouldCheck(
            isOnboardingPresented: false,
            isChecking: true,
            didCheckThisLaunch: false
        ))
    }

    func testAutomaticCheckRunsOncePerColdLaunchWithoutForegroundCooldown() {
        XCTAssertTrue(AutomaticUpdateCheckPolicy.shouldCheck(
            isOnboardingPresented: false,
            isChecking: false,
            didCheckThisLaunch: false
        ))
        XCTAssertFalse(AutomaticUpdateCheckPolicy.shouldCheck(
            isOnboardingPresented: false,
            isChecking: false,
            didCheckThisLaunch: true
        ))
    }

    func testAutomaticCheckMarksLaunchOnlyAfterSuccess() {
        var state = AutomaticUpdateCheckState()
        XCTAssertFalse(state.shouldCheck(isOnboardingPresented: false, isChecking: false))
        state.resolveStartup()
        state.record(success: false)
        XCTAssertTrue(state.shouldCheck(isOnboardingPresented: false, isChecking: false))
        state.record(success: true)
        XCTAssertFalse(state.shouldCheck(isOnboardingPresented: false, isChecking: false))
    }

    func testUpdateStatusDoesNotRepeatReleaseBanner() {
        let release = AboutRelease(
            tagName: "1.1.4",
            summary: nil,
            body: nil,
            pageURL: URL(string: "https://example.com/1.1.4")!,
            assets: []
        )

        XCTAssertFalse(AboutUpdatePresentation.shouldShowStatusMessage(
            "发现新版本 1.1.4", release: release
        ))
        XCTAssertFalse(AboutUpdatePresentation.shouldShowStatusMessage(
            "发现新版本 1.1.4，该版本暂无 IPA 附件", release: release
        ))
        XCTAssertTrue(AboutUpdatePresentation.shouldShowStatusMessage(
            "当前已是最新版本 (1.1.4)", release: release
        ))
        XCTAssertTrue(AboutUpdatePresentation.shouldShowStatusMessage(
            "检查更新失败：网络超时", release: release
        ))
        XCTAssertTrue(AboutUpdatePresentation.shouldShowStatusMessage(
            "发现新版本 1.1.4", release: nil
        ))

        let buildRelease = AboutRelease(
            tagName: "1.1.4",
            buildNumber: 10,
            pageURL: URL(string: "https://example.com/1.1.4")!,
            assets: []
        )
        XCTAssertFalse(AboutUpdatePresentation.shouldShowStatusMessage(
            "发现新版本 1.1.4 (10)", release: buildRelease
        ))
    }

    func testUpdatePromptUsesInternalBuildWhenMarketingVersionsMatch() {
        let release = AboutRelease(
            tagName: "1.1.4",
            buildNumber: 10,
            pageURL: URL(string: "https://example.com/1.1.4")!,
            assets: []
        )

        XCTAssertTrue(release.shouldPrompt(
            currentVersion: "1.1.4", currentBuild: 9, ignoredVersion: ""
        ))
        XCTAssertFalse(release.shouldPrompt(
            currentVersion: "1.1.4", currentBuild: 10, ignoredVersion: ""
        ))
        XCTAssertTrue(release.shouldPrompt(
            currentVersion: "1.1.4", currentBuild: 9, ignoredVersion: "1.1.4#9"
        ))
        XCTAssertFalse(release.shouldPrompt(
            currentVersion: "1.1.4", currentBuild: 9, ignoredVersion: "1.1.4#10"
        ))
        XCTAssertFalse(release.shouldPrompt(
            currentVersion: "1.1.4", currentBuild: 9, ignoredVersion: "1.1.4#11"
        ))
        XCTAssertFalse(release.shouldPrompt(
            currentVersion: "1.1.4", currentBuild: 9, ignoredVersion: "1.1.4"
        ))
    }

    func testNewMarketingVersionPromptsEveryOlderInstall() {
        let release = AboutRelease(
            tagName: "1.1.5",
            buildNumber: 11,
            pageURL: URL(string: "https://example.com/1.1.5")!,
            assets: []
        )

        XCTAssertTrue(release.shouldPrompt(
            currentVersion: "1.1.4", currentBuild: 10, ignoredVersion: ""
        ))
        XCTAssertTrue(release.shouldPrompt(
            currentVersion: "1.1.4", currentBuild: 10, ignoredVersion: "1.1.4"
        ))
        XCTAssertTrue(release.shouldPrompt(
            currentVersion: "1.1.4", currentBuild: 10, ignoredVersion: "1.1.4#10"
        ))
    }

    func testReleaseMetadataDecodesInternalBuildNumber() throws {
        let json = #"""
        {
          "tag_name":"1.1.4",
          "build_number":10,
          "body":"Release notes",
          "html_url":"https://github.com/Tesget512/TiebaArc/releases/tag/1.1.4",
          "assets":[]
        }
        """#

        let release = try JSONDecoder().decode(AboutRelease.self, from: Data(json.utf8))
        XCTAssertEqual(release.buildNumber, 10)
    }

    func testInstalledBuildParsesBundleVersionPrefix() {
        XCTAssertEqual(AboutInstalledBuild.parsed("10"), 10)
        XCTAssertEqual(AboutInstalledBuild.parsed(" 11.0 "), 11)
        XCTAssertEqual(AboutInstalledBuild.parsed(nil), 0)
        XCTAssertEqual(AboutInstalledBuild.parsed("build-12"), 0)
    }

    func testMissingReleaseBuildIsUnknownInsteadOfOlder() {
        let release = AboutRelease(
            tagName: "1.1.5",
            pageURL: URL(string: "https://example.com/1.1.5")!,
            assets: []
        )

        XCTAssertNil(release.comparison(currentVersion: "1.1.5", currentBuild: 10))
        XCTAssertFalse(release.shouldPrompt(
            currentVersion: "1.1.5",
            currentBuild: 10,
            ignoredVersion: ""
        ))
    }

    func testMissingBuildIgnoreTokenStillAllowsKnownHotfix() {
        let unknownBuild = AboutRelease(
            tagName: "1.1.4",
            pageURL: URL(string: "https://example.com/1.1.4")!,
            assets: []
        )
        let hotfix = AboutRelease(
            tagName: "1.1.4",
            buildNumber: 10,
            pageURL: URL(string: "https://example.com/1.1.4")!,
            assets: []
        )

        XCTAssertEqual(unknownBuild.ignoredToken, "1.1.4#0")
        XCTAssertTrue(hotfix.shouldPrompt(
            currentVersion: "1.1.4",
            currentBuild: 0,
            ignoredVersion: unknownBuild.ignoredToken
        ))
    }

    func testReleaseIdentityIncludesInternalBuild() {
        let first = AboutRelease(
            tagName: "1.1.4",
            buildNumber: 10,
            pageURL: URL(string: "https://example.com/1.1.4")!,
            assets: []
        )
        let second = AboutRelease(
            tagName: "1.1.4",
            buildNumber: 11,
            pageURL: URL(string: "https://example.com/1.1.4")!,
            assets: []
        )

        XCTAssertNotEqual(first.id, second.id)
    }

    func testSameVersionMergePrefersHigherBuildMetadata() {
        let older = AboutRelease(
            tagName: "1.1.4",
            buildNumber: 10,
            summary: "旧构建摘要",
            body: "旧构建日志",
            pageURL: URL(string: "https://example.com/1.1.4")!,
            assets: [
                .init(
                    name: "TiebaArc-1.1.4-adhoc.ipa",
                    downloadURL: URL(string: "https://example.com/old.ipa")!,
                    size: 10
                )
            ]
        )
        let newer = AboutRelease(
            tagName: "1.1.4",
            buildNumber: 11,
            summary: "新构建摘要",
            body: "新构建日志",
            pageURL: URL(string: "https://example.com/1.1.4")!,
            assets: [
                .init(
                    name: "TiebaArc-1.1.4-adhoc.ipa",
                    downloadURL: URL(string: "https://example.com/new.ipa")!,
                    size: 11
                )
            ]
        )

        let merged = older.merged(with: newer)

        XCTAssertEqual(merged.buildNumber, 11)
        XCTAssertEqual(merged.summary, "新构建摘要")
        XCTAssertEqual(merged.body, "新构建日志")
        XCTAssertEqual(merged.ipaAsset?.size, 11)

        let sparseNewer = AboutRelease(
            tagName: "1.1.4",
            buildNumber: 11,
            pageURL: URL(string: "https://example.com/1.1.4")!,
            assets: [
                .init(
                    name: "TiebaArc-1.1.4-adhoc.ipa",
                    downloadURL: URL(string: "https://example.com/new.ipa")!,
                    size: nil
                )
            ]
        )
        XCTAssertNil(older.merged(with: sparseNewer).ipaAsset?.size)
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
    func testCheckUsesAllSourcesConcurrentlyAndReturnsValidRelease() async {
        UpdateEndpointProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UpdateEndpointProtocol.self]
        let model = AboutUpdateModel(session: URLSession(configuration: configuration))

        let release = await model.check(currentVersion: "1.0.2", prioritizeGitHubAPI: false)

        XCTAssertEqual(release?.version.rawValue, "1.1.0")
        XCTAssertEqual(Set(UpdateEndpointProtocol.requests.compactMap(\.host)), Set([
            "fastly.jsdelivr.net", "cdn.jsdelivr.net", "ghfast.top",
            "gh-proxy.com", "api.github.com"
        ]))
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
