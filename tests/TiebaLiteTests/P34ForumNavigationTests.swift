import XCTest
@testable import TiebaLite

final class P34ForumNavigationTests: XCTestCase {
    func testForumButtonBurstAppendsOnlyTheFirstRoute() {
        var gate = ForumNavigationGate()
        var routes: [AppRoute] = []
        for (offset, name) in ["第一个吧", "第二个吧", "第三个吧"].enumerated() {
            if gate.accept(at: 10 + Double(offset) * 0.05) {
                routes.append(.forum(name))
            }
        }
        XCTAssertEqual(routes, [.forum("第一个吧")])
    }

    func testForumButtonAcceptsALaterDeliberateSelection() {
        var gate = ForumNavigationGate()
        XCTAssertTrue(gate.accept(at: 10))
        XCTAssertFalse(gate.accept(at: 10.2))
        XCTAssertTrue(gate.accept(at: 10.6))
    }

    func testReturningToForumEntriesAllowsImmediateSelection() {
        var gate = ForumNavigationGate()
        XCTAssertTrue(gate.accept(at: 10))
        gate.reset()
        XCTAssertTrue(gate.accept(at: 10.1))
    }

    func testForumScrollIdentityChangesWithEveryFeedQuery() {
        let identities: Set<ForumFeedIdentity> = [
            .init(accountUID: "1", isGood: false, sort: 0),
            .init(accountUID: "1", isGood: true, sort: 0),
            .init(accountUID: "1", isGood: false, sort: 1),
            .init(accountUID: "2", isGood: false, sort: 0)
        ]
        XCTAssertEqual(identities.count, 4)
    }

    @MainActor
    func testForumSegmentsRetainIndependentSnapshotsOnReturn() {
        let latest = ForumFeedState()
        let good = ForumFeedState()
        latest.prepare(accountUID: "1")
        good.prepare(accountUID: "1")
        var latestThread = Tieba_ThreadInfo()
        latestThread.id = 101
        var goodThread = Tieba_ThreadInfo()
        goodThread.id = 202
        latest.snapshot.commit([latestThread], refreshing: true)
        latest.cursor.commit(query: 0, page: 1, hasMore: true)
        good.snapshot.commit([goodThread], refreshing: true)
        good.cursor.commit(query: 0, page: 1, hasMore: false)

        latest.prepare(accountUID: "1")
        XCTAssertEqual(latest.snapshot.regular.map(\.tid), [101])
        XCTAssertEqual(good.snapshot.regular.map(\.tid), [202])
        XCTAssertEqual(latest.cursor.nextPage(for: 0), 2)
        XCTAssertNil(good.cursor.nextPage(for: 0))
    }

    @MainActor
    func testChangingAccountClearsForumSnapshotAndInvalidatesRequests() {
        let state = ForumFeedState()
        state.prepare(accountUID: "1")
        var thread = Tieba_ThreadInfo()
        thread.id = 101
        state.snapshot.commit([thread], refreshing: true)
        state.cursor.commit(query: 0, page: 1, hasMore: true)
        let request = state.requests.begin()

        state.prepare(accountUID: "2")
        XCTAssertTrue(state.snapshot.isEmpty)
        XCTAssertNil(state.cursor.query)
        XCTAssertFalse(state.requests.isCurrent(request))
    }
}
