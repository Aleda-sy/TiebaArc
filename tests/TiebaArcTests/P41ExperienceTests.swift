import XCTest
@testable import TiebaArc

final class P41ExperienceTests: XCTestCase {
    func testAuthorResolverMergesLevelAndModeratorFieldsWithoutOverwritingInlineValues() {
        var known = Tieba_User()
        known.id = 41
        known.levelID = 8
        known.levelName = "核心会员"
        known.isBawu = 1
        known.bawuType = "吧主"
        known.isManager = 1
        var inline = Tieba_User()
        inline.id = 41
        inline.levelID = 2
        inline.levelName = "普通会员"

        let merged = AuthorResolver.resolve(inline, id: 41, users: [41: known])

        XCTAssertEqual(merged.levelID, 2)
        XCTAssertEqual(merged.levelName, "普通会员")
        XCTAssertEqual(merged.isBawu, 1)
        XCTAssertEqual(merged.bawuType, "吧主")
        XCTAssertEqual(merged.isManager, 1)
    }

    @MainActor
    func testOnboardingAndPostImageStylePreferencesPersist() throws {
        let suite = "com.tieba.arc.tests.p41.preferences.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = AppPreferences(defaults: defaults)

        XCTAssertFalse(prefs.hasCompletedOnboarding)
        XCTAssertTrue(prefs.clipboardLinkDetectionEnabled)
        XCTAssertEqual(prefs.postImageStyle, .fullWidth)
        prefs.hasCompletedOnboarding = true
        prefs.clipboardLinkDetectionEnabled = false
        prefs.postImageStyle = .compactGrid

        let restored = AppPreferences(defaults: defaults)
        XCTAssertTrue(restored.hasCompletedOnboarding)
        XCTAssertFalse(restored.clipboardLinkDetectionEnabled)
        XCTAssertEqual(restored.postImageStyle, .compactGrid)
    }

    func testOnlyCompactGridStyleUsesCompactImagePresentation() {
        XCTAssertFalse(PostImageStyle.fullWidth.usesCompactPresentation)
        XCTAssertTrue(PostImageStyle.compactGrid.usesCompactPresentation)
    }

    func testCompactSingleImageUsesReadableFractionOfContainerOnPhoneAndIPad() {
        XCTAssertEqual(ThreadImageLayout.compactSingleWidth(containerWidth: 390), 257.4, accuracy: 0.1)
        XCTAssertEqual(ThreadImageLayout.compactSingleWidth(containerWidth: 1024), 460, accuracy: 0.1)
    }

    func testCompactImageGridFitsSquareTilesWithoutWideInterColumnGutters() {
        XCTAssertEqual(ThreadImageLayout.compactGridWidth(containerWidth: 1024, columnCount: 3), 462)
        XCTAssertEqual(ThreadImageLayout.compactGridWidth(containerWidth: 390, columnCount: 3), 390)
        XCTAssertEqual(ThreadImageLayout.compactGridWidth(containerWidth: 390, columnCount: 2), 306)
    }

    func testExternalLinkResolverUnwrapsTiebaCheckURLAndKeepsDisplayAddress() throws {
        let original = URL(string: "https://example.com/article?id=7")!
        var components = URLComponents()
        components.scheme = "https"
        components.host = "tieba.baidu.com"
        components.path = "/mo/q/checkurl"
        components.queryItems = [URLQueryItem(name: "url", value: original.absoluteString)]
        let wrapped = try XCTUnwrap(components.url)
        let resolved = try XCTUnwrap(ThreadLinkResolver.resolve(wrapped.absoluteString))
        XCTAssertEqual(resolved.displayText, original.absoluteString)
        XCTAssertEqual(resolved.destination, .external(original))
    }

    func testTopicDeleteRequiresTopicAuthorOrCurrentForumManager() {
        XCTAssertFalse(ThreadDeletePermission.canDeleteTopic(currentUser: Tieba_User(), isAuthor: false))
        var moderator = Tieba_User()
        moderator.isManager = 1
        XCTAssertTrue(ThreadDeletePermission.canDeleteTopic(currentUser: moderator, isAuthor: false))
        XCTAssertTrue(ThreadDeletePermission.canDeleteTopic(currentUser: Tieba_User(), isAuthor: true))
    }

    @MainActor
    func testCompletedPartialAutomaticSignRunRecordsCompletionCallback() async {
        let completed = expectation(description: "completed partial run recorded")
        let manager = SignInManager(backgroundTasks: .init(begin: { _ in .invalid }, end: { _ in }),
                                    runner: { _, _, report in
            var progress = OKSigner.SignProgress(total: 2, successCount: 1, failureCount: 1,
                                                  finished: true, completedNormally: true)
            progress.errorText = "被封吧：目录异常"
            report(progress)
            return false
        })
        let account = Account(uid: "41", name: "fixture", portrait: "", bduss: "bduss",
                              stoken: "stoken", tbs: "tbs", zid: "", cookie: "")

        XCTAssertTrue(manager.start(account: account,
                                    options: .init(slowMode: false, useMSign: false, failAutoStop: false),
                                    onSuccess: { _, _ in completed.fulfill() }))
        await fulfillment(of: [completed], timeout: 2)
    }
}
