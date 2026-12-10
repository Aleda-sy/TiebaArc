import XCTest
@testable import TiebaArc

@MainActor
final class P55ReplyAlignmentTests: XCTestCase {
    func testReplyBodyAlignmentPreferenceDefaultsToEnabledAndPersists() throws {
        let suite = "com.tieba.arc.tests.p55.reply-alignment.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let initial = AppPreferences(defaults: defaults)
        XCTAssertTrue(initial.alignReplyBodyWithUsername)

        initial.alignReplyBodyWithUsername = false
        XCTAssertFalse(AppPreferences(defaults: defaults).alignReplyBodyWithUsername)

        initial.alignReplyBodyWithUsername = true
        XCTAssertTrue(AppPreferences(defaults: defaults).alignReplyBodyWithUsername)
    }

    func testUsernameColumnLayoutAppliesOnlyToNonFirstFloorsWhenEnabled() {
        XCTAssertTrue(ThreadReplyBodyLayout.usesUsernameColumn(floor: 2, alignWithUsername: true))
        XCTAssertFalse(ThreadReplyBodyLayout.usesUsernameColumn(floor: 2, alignWithUsername: false))
        XCTAssertFalse(ThreadReplyBodyLayout.usesUsernameColumn(floor: 1, alignWithUsername: true))
        XCTAssertFalse(ThreadReplyBodyLayout.usesUsernameColumn(floor: 1, alignWithUsername: false))
    }

    func testCompactReplySpacingAvoidsStackedVerticalPadding() {
        XCTAssertLessThanOrEqual(ThreadReplyBodyLayout.authorToBodySpacing, 4)
        XCTAssertLessThanOrEqual(ThreadReplyBodyLayout.sectionSpacing, 8)
        XCTAssertLessThanOrEqual(ThreadReplyBodyLayout.cardVerticalPadding, 10)
        XCTAssertLessThanOrEqual(ThreadReplyBodyLayout.subReplyPadding, 8)
    }

    func testReplyAuthorRowSharesAvatarVerticalCenterLine() {
        XCTAssertEqual(ThreadReplyBodyLayout.authorColumnInset,
                       ThreadReplyBodyLayout.avatarSize + ThreadReplyBodyLayout.avatarSpacing)
    }
}
