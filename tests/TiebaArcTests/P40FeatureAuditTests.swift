import XCTest
@testable import TiebaArc

final class P40FeatureAuditTests: XCTestCase {
    func testAboutVersionComparisonUsesNumericComponents() {
        XCTAssertEqual(AboutVersion("1.0.10").compare(to: AboutVersion("1.0.9")), .orderedDescending)
        XCTAssertEqual(AboutVersion("v1.0.1").compare(to: AboutVersion("1.0.0")), .orderedDescending)
        XCTAssertEqual(AboutVersion("1.0.0").compare(to: AboutVersion("1.0.1")), .orderedAscending)
        XCTAssertEqual(AboutVersion("1.0.0").compare(to: AboutVersion("1.0.0.0")), .orderedSame)
    }

    func testAboutReleaseFindsExpectedIPAAsset() throws {
        let json = #"""
        {
          "tag_name": "v1.0.1",
          "html_url": "https://github.com/Tesget512/TiebaArc/releases/tag/v1.0.1",
          "assets": [
            {
              "name": "legacy.ipa",
              "browser_download_url": "https://github.com/Tesget512/TiebaArc/releases/download/v1.0.1/legacy.ipa"
            },
            {
              "name": "TiebaArc-1.0.1-adhoc.ipa.sha256",
              "browser_download_url": "https://github.com/Tesget512/TiebaArc/releases/download/v1.0.1/TiebaArc-1.0.1-adhoc.ipa.sha256"
            },
            {
              "name": "TiebaArc-1.0.1-adhoc.ipa",
              "browser_download_url": "https://github.com/Tesget512/TiebaArc/releases/download/v1.0.1/TiebaArc-1.0.1-adhoc.ipa"
            }
          ]
        }
        """#
        let release = try JSONDecoder().decode(AboutRelease.self, from: Data(json.utf8))

        XCTAssertEqual(release.version.rawValue, "1.0.1")
        XCTAssertEqual(release.ipaURL?.lastPathComponent, "TiebaArc-1.0.1-adhoc.ipa")
        XCTAssertEqual(release.pageURL.absoluteString, "https://github.com/Tesget512/TiebaArc/releases/tag/v1.0.1")
    }

    func testAboutReleaseFallsBackToGenericIPAAsset() throws {
        let json = #"{"tag_name":"v1.0.1","html_url":"https://github.com/Tesget512/TiebaArc/releases/tag/v1.0.1","assets":[{"name":"TiebaArc-adhoc.ipa.sha256","browser_download_url":"https://github.com/Tesget512/TiebaArc/releases/download/v1.0.1/TiebaArc-adhoc.ipa.sha256"},{"name":"legacy.ipa","browser_download_url":"https://github.com/Tesget512/TiebaArc/releases/download/v1.0.1/legacy.ipa"}]}"#
        let release = try JSONDecoder().decode(AboutRelease.self, from: Data(json.utf8))

        XCTAssertEqual(release.ipaURL?.lastPathComponent, "legacy.ipa")
    }

    func testAboutReleaseWithoutIPADoesNotOfferDownload() throws {
        let json = #"{"tag_name":"v1.0.1","html_url":"https://github.com/Tesget512/TiebaArc/releases/tag/v1.0.1","assets":[]}"#
        let release = try JSONDecoder().decode(AboutRelease.self, from: Data(json.utf8))
        XCTAssertNil(release.ipaURL)
    }

    func testAutomaticUpdatePromptsOnlyForNewerNonIgnoredVersions() {
        let pageURL = URL(string: "https://github.com/Tesget512/TiebaArc/releases")!
        let release = AboutRelease(tagName: "v1.0.2", pageURL: pageURL, assets: [])
        XCTAssertTrue(release.shouldPrompt(currentVersion: "1.0.1", ignoredVersion: ""))
        XCTAssertFalse(release.shouldPrompt(currentVersion: "1.0.2", ignoredVersion: ""))
        XCTAssertFalse(release.shouldPrompt(currentVersion: "1.1.0", ignoredVersion: ""))
        XCTAssertFalse(release.shouldPrompt(currentVersion: "1.0.1", ignoredVersion: "1.0.2"))

        let next = AboutRelease(tagName: "v1.0.3", pageURL: pageURL, assets: [])
        XCTAssertTrue(next.shouldPrompt(currentVersion: "1.0.1", ignoredVersion: "1.0.2"))

        for tag in ["v1.1.0-beta", "v1..3", "nightly", "v2.+0"] {
            let invalid = AboutRelease(tagName: tag, pageURL: pageURL, assets: [])
            XCTAssertFalse(invalid.shouldPrompt(currentVersion: "1.0.2", ignoredVersion: ""), tag)
        }
    }

    func testProfileDraftPreservesPreviouslyUnloadedFields() {
        var user = Tieba_User()
        user.name = "username"
        user.nameShow = "昵称"
        user.intro = "原来的简介"
        user.sex = 2
        user.birthdayInfo.birthdayTime = 946_684_800
        user.birthdayInfo.birthdayShowStatus = 1

        var draft = ProfileEditDraft(user: user)
        XCTAssertEqual(draft.nickName, "昵称")
        draft.nickName = "新昵称"
        XCTAssertEqual(draft.intro, "原来的简介")
        XCTAssertEqual(draft.sex, 2)
        XCTAssertEqual(draft.birthdayTime, 946_684_800)
        XCTAssertTrue(draft.birthdayShowStatus)
    }

    func testSingleChoiceReplacesPreviousOptionAndAllowsDeselecting() {
        let selected = PollSelection.toggling(2, in: [1], allowsMultiple: false)
        XCTAssertEqual(selected, [2])
        XCTAssertEqual(PollSelection.toggling(2, in: selected, allowsMultiple: false), [])
    }

    func testMultipleChoiceKeepsOtherOptionsWhenToggling() {
        let selected = PollSelection.toggling(2, in: [1], allowsMultiple: true)
        XCTAssertEqual(selected, [1, 2])
        XCTAssertEqual(PollSelection.toggling(2, in: selected, allowsMultiple: true), [1])
    }
}
