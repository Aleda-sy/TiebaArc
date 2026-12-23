import XCTest
@testable import TiebaArc

final class P71ReleasePreparationTests: XCTestCase {
    private func tab(id: Int32, name: String, type: Int32, general: Int32 = 1,
                     isDefault: Int32 = 0, sort: [(String, Int32)] = []) -> Tieba_FrsTabInfo {
        var value = Tieba_FrsTabInfo()
        value.tabID = id
        value.tabName = name
        value.tabType = type
        value.isGeneralTab = general
        value.isDefault = isDefault
        value.sortMenu = sort.map { text, sourceID in
            var option = Tieba_SortButton()
            option.text = text
            option.sourceID = sourceID
            return option
        }
        return value
    }

    func testForumCategoriesOnlyExposeSupportedGeneralTabs() {
        let tabs = [
            tab(id: 1, name: "推书", type: 15, isDefault: 1,
                sort: [("按发帖时间", 7), ("按回复时间", 8)]),
            tab(id: 2, name: "非分类标签", type: 3),
            tab(id: 3, name: "普通入口", type: 15, general: 0),
            tab(id: 4, name: "排雷", type: 15)
        ]

        let categories = ForumCategoryPolicy.categories(from: tabs)

        XCTAssertEqual(categories.map(\.id), [1, 4])
        XCTAssertEqual(categories.first?.name, "推书")
        XCTAssertEqual(categories.first?.isDefault, true)
        XCTAssertEqual(categories.first?.sortOptions.map(\.sourceID), [7, 8])
        XCTAssertEqual(categories.first?.initialSort, 7)
        XCTAssertEqual(categories.last?.initialSort, 0)
    }

    func testMissingNavTabsKeepKnownCategoriesButAnExplicitEmptyListClearsThem() {
        let current = ForumCategoryPolicy.categories(from: [
            tab(id: 1, name: "推书", type: 15)
        ])

        XCTAssertEqual(
            ForumCategoryPolicy.updatedCategories(
                current: current,
                responseHasTabs: false,
                tabs: [tab(id: 2, name: "作品", type: 15)]
            ),
            current
        )
        XCTAssertTrue(
            ForumCategoryPolicy.updatedCategories(
                current: current,
                responseHasTabs: true,
                tabs: []
            ).isEmpty
        )
    }

    func testGeneralTabRequestKeepsServerTabIdentityAndDefaultState() {
        let request = TiebaExtraEndpoints.generalTabListRequest(
            account: nil,
            tabID: 9,
            forumID: 3_401,
            page: 2,
            tabName: "推书",
            sortType: 7,
            tabType: 15,
            isDefaultNavTab: 1,
            lastThreadID: 88
        )

        XCTAssertEqual(request.data.tabID, 9)
        XCTAssertEqual(request.data.forumID, 3_401)
        XCTAssertEqual(request.data.pn, 2)
        XCTAssertEqual(request.data.tabName, "推书")
        XCTAssertEqual(request.data.sortType, 7)
        XCTAssertEqual(request.data.tabType, 15)
        XCTAssertEqual(request.data.isGeneralTab, 1)
        XCTAssertEqual(request.data.isDefaultNavtab, 1)
        XCTAssertEqual(request.data.lastThreadID, 88)
    }

    @MainActor
    func testCategoryFeedStateDeduplicatesPagesAndKeepsServerPaginationCursor() {
        let state = ForumCategoryFeedState()
        let query = ForumCategoryQuery(accountUID: "one", forumID: 3_401,
                                       categoryID: 9, sort: 7)
        state.prepare(query: query)
        state.install(response(ids: [1, 2], hasMore: true), page: 1, query: query, refreshing: true)
        state.install(response(ids: [2, 3], hasMore: false), page: 2, query: query, refreshing: false)

        XCTAssertEqual(state.threads.map(\.tid), [1, 2, 3])
        XCTAssertEqual(state.lastThreadID, 3)
        XCTAssertNil(state.cursor.nextPage(for: query))
        XCTAssertTrue(state.hasRevalidated)
    }

    @MainActor
    func testCategoryFeedStateDiscardsLateResponsesFromAnotherSort() {
        let state = ForumCategoryFeedState()
        let old = ForumCategoryQuery(accountUID: "one", forumID: 3_401,
                                     categoryID: 9, sort: 7)
        let new = ForumCategoryQuery(accountUID: "one", forumID: 3_401,
                                     categoryID: 9, sort: 8)
        state.prepare(query: old)
        let oldRequest = state.requests.begin()
        state.prepare(query: new)

        XCTAssertFalse(state.requests.isCurrent(oldRequest))
        state.install(response(ids: [1], hasMore: true), page: 1, query: old, refreshing: true)
        XCTAssertTrue(state.threads.isEmpty)
        XCTAssertEqual(state.activeQuery, new)
    }

    @MainActor
    func testCategoryRefreshStartsWithoutThePreviousPaginationAnchor() {
        let state = ForumCategoryFeedState()
        let query = ForumCategoryQuery(accountUID: "one", forumID: 3_401,
                                       categoryID: 9, sort: 7)
        state.prepare(query: query)
        state.install(response(ids: [1, 2], hasMore: true), page: 1, query: query, refreshing: true)

        XCTAssertEqual(state.paginationAnchor(refreshing: true), 0)
        XCTAssertEqual(state.paginationAnchor(refreshing: false), 2)
    }

    func testRootTabVisibilitySupportsHidingExploreAndNotificationsIndependently() {
        XCTAssertEqual(RootTabVisibility.visibleTabs(hideExplore: false, hideNotifications: false),
                       [.explore, .forums, .notifications, .profile])
        XCTAssertEqual(RootTabVisibility.visibleTabs(hideExplore: true, hideNotifications: false),
                       [.forums, .notifications, .profile])
        XCTAssertEqual(RootTabVisibility.visibleTabs(hideExplore: false, hideNotifications: true),
                       [.explore, .forums, .profile])
        XCTAssertEqual(RootTabVisibility.visibleTabs(hideExplore: true, hideNotifications: true),
                       [.forums, .profile])
    }

    func testHiddenStartAndDeepLinkTabsResolveToAVisibleTab() {
        XCTAssertEqual(RootTabVisibility.resolve(.explore, hideExplore: true, hideNotifications: false),
                       .forums)
        XCTAssertEqual(RootTabVisibility.resolve(.notifications, hideExplore: false, hideNotifications: true),
                       .explore)
        XCTAssertEqual(RootTabVisibility.resolve(.notifications, hideExplore: true, hideNotifications: true),
                       .forums)
        XCTAssertEqual(RootTabVisibility.resolve(.profile, hideExplore: true, hideNotifications: true),
                       .profile)
    }

    @MainActor
    func testHideNotificationsDefaultsOffAndPersists() {
        let suite = "com.tieba.arc.tests.p71.notifications.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = AppPreferences(defaults: defaults)
        XCTAssertFalse(preferences.hideNotifications)
        preferences.hideNotifications = true
        XCTAssertTrue(AppPreferences(defaults: defaults).hideNotifications)
    }

    func testSoftwareSourceProvidesSideStoreDeepLinkAndCopyAddress() {
        let source = SoftwareSourceLinks.sourceURL
        XCTAssertEqual(source.absoluteString,
                       "https://raw.githubusercontent.com/Tesget512/TiebaArc/main/docs/apps.json")
        XCTAssertEqual(SoftwareSourceLinks.sideStoreAddURL.scheme, "sidestore")
        XCTAssertEqual(SoftwareSourceLinks.sideStoreAddURL.host, "source")
        let components = try? XCTUnwrap(URLComponents(
            url: SoftwareSourceLinks.sideStoreAddURL,
            resolvingAgainstBaseURL: false
        ))
        XCTAssertEqual(
            components?.queryItems?.first(where: { $0.name == "url" })?.value,
            source.absoluteString
        )
    }

    func testHeroTransitionInterruptsWhenAnimationCallbacksAreLost() {
        var state = PhotoHeroTransitionState(interactive: false)
        XCTAssertTrue(state.forceFinish(defaultCancellation: false))
        XCTAssertFalse(state.forceFinish(defaultCancellation: true))
        XCTAssertEqual(state.finalCancellation, false)
    }

    func testInteractiveHeroTransitionCancelsWhenGestureNeverEnds() {
        var state = PhotoHeroTransitionState(interactive: true)
        XCTAssertTrue(state.forceFinish(defaultCancellation: true))
        XCTAssertFalse(state.markBackdropCompleted())
        XCTAssertFalse(state.markSettleCompleted())
        XCTAssertEqual(state.finalCancellation, true)
    }

    func testConfirmedInteractiveDismissalKeepsItsResultWhenInterrupted() {
        var state = PhotoHeroTransitionState(interactive: true)
        state.beginSettle(cancelled: false)
        XCTAssertTrue(state.forceFinish(defaultCancellation: true))
        XCTAssertEqual(state.finalCancellation, false)
    }

    func testHeroTransitionCompletesOnceAfterBothCallbacks() {
        var state = PhotoHeroTransitionState(interactive: true)
        state.beginSettle(cancelled: true)
        XCTAssertFalse(state.markBackdropCompleted())
        XCTAssertTrue(state.markSettleCompleted())
        XCTAssertFalse(state.markSettleCompleted())
        XCTAssertEqual(state.finalCancellation, true)
    }

    func testPagerTransitionLockCanBeReleasedWhenTheControllerDisappears() {
        var state = PhotoPagerTransitionState()
        state.begin()
        XCTAssertTrue(state.isTransitioning)
        state.reset()
        XCTAssertFalse(state.isTransitioning)
    }

    func testHeroWatchdogFinishesTheIntendedDirection() {
        XCTAssertFalse(PhotoHeroWatchdogPolicy.defaultCancellation(presenting: true))
        XCTAssertFalse(PhotoHeroWatchdogPolicy.defaultCancellation(presenting: false))
    }

    func testCancelledPresentationClosesThePhotoSession() {
        XCTAssertTrue(PhotoHeroPresentationPolicy.shouldCloseSession(
            presenting: true, cancelled: true
        ))
        XCTAssertFalse(PhotoHeroPresentationPolicy.shouldCloseSession(
            presenting: true, cancelled: false
        ))
        XCTAssertFalse(PhotoHeroPresentationPolicy.shouldCloseSession(
            presenting: false, cancelled: true
        ))
    }

    func testOnlyConfirmedDismissalRejectsLateGalleryResponses() {
        XCTAssertFalse(PhotoDismissClosingPolicy.isClosing(after: .pending))
        XCTAssertFalse(PhotoDismissClosingPolicy.isClosing(after: .cancelled))
        XCTAssertTrue(PhotoDismissClosingPolicy.isClosing(after: .confirmed))
    }

    private func response(ids: [Int64], hasMore: Bool) -> Tieba_GeneralTabList_GeneralTabListResponseData {
        var response = Tieba_GeneralTabList_GeneralTabListResponseData()
        response.generalList = ids.map { id in
            var thread = Tieba_ThreadInfo()
            thread.id = id
            thread.title = "帖子 \(id)"
            return thread
        }
        response.hasMore_p = hasMore ? 1 : 0
        return response
    }
}
