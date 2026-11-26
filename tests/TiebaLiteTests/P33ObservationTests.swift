import XCTest
import Observation
@testable import TiebaLite

final class P33ObservationTests: XCTestCase {
    func testDisplayNamePolicyReadsDefaultsOnlyAtInitialization() throws {
        let suite = "TiebaLite.P33ObservationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "show_both_username_and_nickname")
        let policy = DisplayNamePolicy(defaults: defaults)
        defaults.set(false, forKey: "show_both_username_and_nickname")

        XCTAssertTrue(policy.showBothUsernameAndNickname)
        policy.update(showBothUsernameAndNickname: false)
        XCTAssertFalse(policy.showBothUsernameAndNickname)
    }

    func testAuthorResolverUsesTheCurrentMemoryPolicy() {
        let policy = DisplayNamePolicy.shared
        let original = policy.showBothUsernameAndNickname
        defer { policy.update(showBothUsernameAndNickname: original) }
        var author = Tieba_User()
        author.name = " username "
        author.nameShow = " nickname "

        policy.update(showBothUsernameAndNickname: false)
        XCTAssertEqual(AuthorResolver.displayName(author), "nickname")
        policy.update(showBothUsernameAndNickname: true)
        XCTAssertEqual(AuthorResolver.displayName(author), "nickname (@username)")
    }

    func testAuthorPolicyChangeInvalidatesObservedDisplayName() {
        let policy = DisplayNamePolicy.shared
        let original = policy.showBothUsernameAndNickname
        defer { policy.update(showBothUsernameAndNickname: original) }
        var author = Tieba_User()
        author.nameShow = "nickname"
        let changed = expectation(description: "author display policy changed")

        _ = withObservationTracking {
            AuthorResolver.displayName(author)
        } onChange: {
            changed.fulfill()
        }
        policy.update(showBothUsernameAndNickname: !original)
        wait(for: [changed], timeout: 1)
    }

    @MainActor
    func testPreferenceImmediatelyUpdatesPolicyAndRestoresSharedState() {
        let defaults = UserDefaults.standard
        let key = "show_both_username_and_nickname"
        let originalStoredValue = defaults.object(forKey: key)
        let policy = DisplayNamePolicy.shared
        let originalPolicy = policy.showBothUsernameAndNickname
        let prefs = AppPreferences.shared
        let original = prefs.showBothUsernameAndNickname
        defer {
            prefs.showBothUsernameAndNickname = original
            if let originalStoredValue { defaults.set(originalStoredValue, forKey: key) }
            else { defaults.removeObject(forKey: key) }
            policy.update(showBothUsernameAndNickname: originalPolicy)
        }

        prefs.showBothUsernameAndNickname = !original
        XCTAssertEqual(policy.showBothUsernameAndNickname, !original)
        XCTAssertEqual(defaults.bool(forKey: key), !original)
    }

    func testDisplayNamePolicySupportsConcurrentReadersAndWriters() throws {
        let suite = "TiebaLite.P33ObservationTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let policy = DisplayNamePolicy(defaults: defaults)

        DispatchQueue.concurrentPerform(iterations: 100) { index in
            policy.update(showBothUsernameAndNickname: index.isMultiple(of: 2))
            _ = policy.showBothUsernameAndNickname
        }
        policy.update(showBothUsernameAndNickname: true)
        XCTAssertTrue(policy.showBothUsernameAndNickname)
    }

    func testPreviewCachePreservesContentFormattingAndBoundsEntries() {
        let cache = PbContentPreviewCache(maximumCount: 2, maximumCost: 64 * 1024)
        let mixed = [content(type: 0, text: "正文"), content(type: 4, text: "用户名"),
                     content(type: 3), content(type: 20), content(type: 5), content(type: 10)]
        XCTAssertEqual(cache.text(for: mixed), "正文@用户名[图片][图片][视频][语音]")
        XCTAssertEqual(cache.text(for: mixed), "正文@用户名[图片][图片][视频][语音]")
        XCTAssertEqual(cache.count, 1)
        _ = cache.text(for: [content(type: 0, text: "第二条")])
        _ = cache.text(for: [content(type: 0, text: "第三条")])
        XCTAssertEqual(cache.count, 2)
        XCTAssertLessThanOrEqual(cache.totalCost, 64 * 1024)
    }

    func testPreviewCacheSkipsLargeTextMetadataAndNestedPayloads() {
        let cache = PbContentPreviewCache()
        let large = String(repeating: "x", count: 16 * 1024 + 1)
        XCTAssertEqual(cache.text(for: [content(type: 0, text: large)]), large)
        var image = content(type: 3)
        image.originSrc = large
        XCTAssertEqual(cache.text(for: [image]), "[图片]")
        image.originSrc = ""
        image.memeInfo.picURL = "https://example.invalid/image"
        XCTAssertEqual(cache.text(for: [image]), "[图片]")
        _ = cache.text(for: Array(repeating: content(type: 0), count: 129))
        var spareCapacity = [content(type: 0, text: "小正文")]
        spareCapacity.reserveCapacity(1024)
        XCTAssertEqual(cache.text(for: spareCapacity), "小正文")
        XCTAssertEqual(cache.count, 0)
        XCTAssertEqual(cache.totalCost, 0)
    }

    func testPreviewCacheCountsTheRetainedKeyAgainstItsBudget() {
        let cache = PbContentPreviewCache(maximumCount: 512, maximumCost: 512)
        XCTAssertEqual(cache.text(for: [content(type: 0, text: "正文")]), "正文")
        XCTAssertEqual(cache.count, 0)
        XCTAssertEqual(cache.totalCost, 0)
    }

    func testPreviewCacheKeepsEmoticonAliasesAndConcurrentResults() {
        let cache = PbContentPreviewCache()
        let manager = EmoticonManager.shared
        guard let id = manager.emoticonIds.first(where: TiebaTextParser.isEmoticonID) else {
            XCTFail("The emoticon registry must contain a valid ID")
            return
        }
        let alias = manager.mapping.first { $0.value == id }?.key ?? ""
        var emoticon = content(type: 2, text: id)
        emoticon.c = alias
        let contents = [content(type: 0, text: "你好"), emoticon]
        let expected = "你好" + TiebaTextParser.emoticonToken(id: id, name: alias)
        DispatchQueue.concurrentPerform(iterations: 40) { _ in
            XCTAssertEqual(cache.text(for: contents), expected)
        }
        if !alias.isEmpty {
            XCTAssertEqual(manager.idByName(alias), id)
            emoticon.c = ""
        } else {
            emoticon.src = "https://example.invalid/ignored-metadata"
        }
        XCTAssertEqual(cache.count, 1)
        XCTAssertEqual(cache.text(for: [content(type: 0, text: "你好"), emoticon]), expected)
        XCTAssertEqual(cache.count, 2)
    }

    private func content(type: Int32, text: String = "") -> Tieba_PbContent {
        var content = Tieba_PbContent()
        content.type = type
        content.text = text
        return content
    }
}
