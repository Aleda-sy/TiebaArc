import SwiftUI

// MARK: - 吧详情（对应 Android ForumDetailPage）

@MainActor
struct ForumDetailPage: View {
    let forumId: Int64
    let forumName: String
    @Bindable private var prefs = AppPreferences.shared
    @Environment(AppState.self) private var appState

    @State private var info: Tieba_RecommendForumInfo?
    @State private var team: Tieba_BawuTeam?
    @State private var levels: Tieba_GetLevelInfo_GetLevelInfoResponseData?
    @State private var resolvedForumID: Int64?
    @State private var loading: Set<ForumDetailPart> = []
    @State private var errors: [ForumDetailPart: String] = [:]
    @State private var requestGeneration = RequestGeneration()

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    AvatarView(url: tiebaImageURL(info?.avatar ?? ""), size: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(displayForumName)
                            .font(.headline)
                        if let id = resolvedForumID { Text("FID：\(id)").font(.caption2).foregroundStyle(.secondary) }
                        if !prefs.hideForumIntroAndStat, let info, !info.slogan.isEmpty {
                            EmoticonText(text: info.slogan, font: .caption, pointSize: 12, color: .secondary)
                        }
                    }
                }
                if !prefs.hideForumIntroAndStat, let info {
                    HStack {
                        stat("关注", info.memberCount)
                        Divider().frame(height: 28)
                        stat("帖子", info.threadCount)
                    }
                    .padding(.vertical, 6)
                }
            }
            if !prefs.hideForumIntroAndStat {
                Section("吧简介") {
                    if let info, !info.content.isEmpty {
                        PbContentView(contents: info.content, fontSize: .footnote)
                    } else if info != nil && errors[.introduction] == nil {
                        Text("暂无吧简介").font(.footnote).foregroundStyle(.secondary)
                    }
                    loadStatus(.introduction)
                }
            } else {
                Section { loadStatus(.introduction) }
            }
            Section("吧务团队") {
                if let team {
                    if team.bawuTeamList.allSatisfy({ $0.roleInfo.isEmpty }) {
                        Text("暂无吧务成员").font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(Array(team.bawuTeamList.enumerated()), id: \.offset) { _, role in
                        if !role.roleInfo.isEmpty {
                            if !role.roleName.isEmpty { Text(role.roleName).font(.subheadline.weight(.semibold)) }
                            ForEach(Array(role.roleInfo.enumerated()), id: \.offset) { _, user in
                                if let route = ForumDetailPresentation.userRoute(user) {
                                    NavigationLink(value: route) { teamMember(user, role: role.roleName) }
                                } else {
                                    teamMember(user, role: role.roleName)
                                }
                            }
                        }
                    }
                }
                loadStatus(.team)
            }
            Section("等级头衔") {
                if let levels {
                    if levels.userLevel > 0 {
                        LabeledContent("我的等级", value: "\(levels.userLevel)级 \(levels.levelName)")
                            .font(.subheadline)
                    }
                    let rows = ForumDetailPresentation.levels(levels.levelInfo)
                    if rows.isEmpty { Text("暂无等级头衔").font(.footnote).foregroundStyle(.secondary) }
                    ForEach(rows, id: \.id) { level in
                        HStack(spacing: 12) {
                            Text("\(level.id)级").font(.subheadline.monospacedDigit()).frame(minWidth: 42, alignment: .leading)
                            Text(level.name.isEmpty ? "未命名头衔" : level.name).font(.subheadline)
                            Spacer()
                            Text("经验 \(level.score)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                loadStatus(.levels)
            }
            Section {
                if let id = resolvedForumID {
                    NavigationLink(value: AppRoute.forumRule(id: id)) { Label("吧规", systemImage: "doc.text") }
                } else {
                    Label("吧规", systemImage: "doc.text").foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(CommunityDesign.background)
        .navigationTitle(forumName.isEmpty ? "吧详情" : forumName)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(forumId)-\(forumName)-\(appState.account?.uid ?? "")") { await load() }
        .refreshable { await load() }
    }

    private var displayForumName: String {
        let name = info?.forumName ?? ""
        return name.isEmpty ? (forumName.isEmpty ? "吧详情" : forumName) : name
    }

    private func teamMember(_ user: Tieba_BawuRoleInfoPub, role: String) -> some View {
        let identity = UserProfileIdentity(uid: user.userID, preview: UserPreview(username: user.userName,
                                                                                nickname: user.nameShow, portrait: user.portrait),
                                           showBoth: prefs.showBothUsernameAndNickname)
        return HStack(spacing: 10) {
            AvatarView(url: Tieba_ThreadInfo.portraitURL(user.portrait), size: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(identity.name).font(.subheadline)
                Text(user.roleName.isEmpty ? role : user.roleName).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if user.userLevel > 0 {
                Text("\(user.userLevel)级 \(user.levelName)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func loadStatus(_ part: ForumDetailPart) -> some View {
        if let error = errors[part] {
            Text(error).font(.footnote).foregroundStyle(.secondary)
            Button("重试") { Task { await load() } }
        } else if loading.contains(part) {
            HStack { Spacer(); ProgressView(); Spacer() }
        } else if (part == .introduction && info == nil) || (part == .team && team == nil) || (part == .levels && levels == nil) {
            Button("加载详情") { Task { await load() } }
        }
    }

    private func stat(_ title: String, _ value: UInt32) -> some View {
        VStack(spacing: 4) {
            Text(shortNum(Int64(value))).font(.headline)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func load() async {
        guard !Task.isCancelled else { return }
        let generation = requestGeneration.begin()
        let account = appState.account
        loading = Set(ForumDetailPart.allCases)
        errors = [:]
        defer {
            if requestGeneration.isCurrent(generation) {
                if Task.isCancelled {
                    for part in loading { errors[part] = "加载已中断，请重试" }
                }
                loading = []
            }
        }
        do {
            var id = forumId
            if id <= 0, !forumName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let page = try await TiebaEndpoints.frsPage(client: .shared, forumName: forumName,
                                                           page: 1, sortType: 0, isGood: false)
                id = page.forum.id
            }
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), appState.account == account else { return }
            guard id > 0 else { throw TiebaAPIError.apiError(code: -1, message: "无法获取有效吧 ID，请重试") }
            let resolvedID = id
            resolvedForumID = resolvedID
            async let introduction: Void = load(.introduction, forumID: resolvedID, generation: generation, account: account)
            async let team: Void = load(.team, forumID: resolvedID, generation: generation, account: account)
            async let levels: Void = load(.levels, forumID: resolvedID, generation: generation, account: account)
            _ = await (introduction, team, levels)
        } catch {
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), appState.account == account else { return }
            for part in ForumDetailPart.allCases { errors[part] = error.localizedDescription }
        }
    }

    private func load(_ part: ForumDetailPart, forumID: Int64, generation: UInt64, account: Account?) async {
        defer {
            if requestGeneration.isCurrent(generation) {
                if Task.isCancelled { errors[part] = "加载已中断，请重试" }
                loading.remove(part)
            }
        }
        func isCurrent() -> Bool {
            !Task.isCancelled && requestGeneration.isCurrent(generation) && appState.account == account
        }
        do {
            switch part {
            case .introduction:
                let value = try await ForumDetailEndpoints.introduction(client: .shared, forumID: forumID)
                guard isCurrent() else { return }
                info = value
            case .team:
                let value = try await ForumDetailEndpoints.team(client: .shared, forumID: forumID)
                guard isCurrent() else { return }
                team = value
            case .levels:
                let value = try await ForumDetailEndpoints.levels(client: .shared, forumID: forumID)
                guard isCurrent() else { return }
                levels = value
            }
        } catch {
            guard isCurrent() else { return }
            errors[part] = error.localizedDescription
        }
    }
}

// MARK: - 吧规（对应 Android ForumRuleDetailPage）

@MainActor
struct ForumRulePage: View {
    let forumId: Int64
    @Environment(AppState.self) private var appState

    @State private var data: Tieba_ForumRuleDetail_ForumRuleDetailResponseData?
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var requestGeneration = RequestGeneration()

    var body: some View {
        Group {
            if isLoading && data == nil {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = errorText, data == nil {
                UnavailableView(title: "加载失败", systemImage: "doc.text", description: err,
                                retry: { Task { await load() } })
            } else if let data {
                if data.title.isEmpty && data.preface.isEmpty && data.rules.isEmpty {
                    UnavailableView(title: "暂无吧规", systemImage: "doc.text",
                                    description: "该吧暂未发布可查看的吧规", retry: { Task { await load() } })
                } else {
                    ruleContent(data)
                }
            } else {
                UnavailableView(title: "吧规", systemImage: "doc.text",
                                description: "轻点加载吧规", retry: { Task { await load() } })
            }
        }
        .background(CommunityDesign.background)
        .navigationTitle("吧规")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(forumId)-\(appState.account?.uid ?? "")") { await load() }
    }

    private func ruleContent(_ data: Tieba_ForumRuleDetail_ForumRuleDetailResponseData) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                EmoticonText(text: data.title, font: .title3.bold(), pointSize: 20)
                HStack {
                    if !data.publishTime.isEmpty {
                        Text("发布于 \(data.publishTime)")
                    }
                    if data.hasBazhu, let route = ForumDetailPresentation.userRoute(data.bazhu) {
                        NavigationLink(value: route) {
                            Text("吧主 \(data.bazhu.nameShow.isEmpty ? data.bazhu.userName : data.bazhu.nameShow)")
                        }
                    } else if data.hasBazhu {
                        Text("吧主 \(data.bazhu.nameShow.isEmpty ? data.bazhu.userName : data.bazhu.nameShow)")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)

                if let errorText {
                    Text(errorText).font(.footnote).foregroundStyle(.secondary)
                    Button("重试") { Task { await load() } }
                }

                if !data.preface.isEmpty {
                    EmoticonText(text: data.preface, font: .subheadline, pointSize: 15)
                }

                ForEach(Array(data.rules.enumerated()), id: \.offset) { idx, rule in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(idx + 1). \(rule.title)").font(.subheadline.weight(.semibold))
                        PbContentView(contents: rule.content, fontSize: .footnote)
                    }
                    .padding(.vertical, 4)
                }
            }
            .padding(16)
        }
        .refreshable { await load() }
    }

    private func load() async {
        guard !Task.isCancelled else { return }
        let generation = requestGeneration.begin()
        let account = appState.account
        isLoading = true
        errorText = nil
        defer {
            if requestGeneration.isCurrent(generation) {
                isLoading = false
                if Task.isCancelled, data == nil { errorText = "加载已中断，请重试" }
            }
        }
        do {
            guard forumId > 0 else { throw TiebaAPIError.apiError(code: -1, message: "吧 ID 无效，请返回吧详情后重试") }
            let response = try await TiebaExtraEndpoints.forumRule(client: .shared, forumId: forumId)
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), appState.account == account else { return }
            data = response
        } catch {
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), appState.account == account else { return }
            errorText = error.localizedDescription
        }
    }
}

// MARK: - 热议话题列表（对应 Android HotTopicListPage）

@MainActor
struct TopicListPage: View {
    @State private var topics: [Tieba_TopicList_NewTopicList] = []
    @State private var isLoading = false
    @State private var errorText: String?

    var body: some View {
        Group {
            Group {
                if isLoading && topics.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let err = errorText, topics.isEmpty {
                    UnavailableView(title: "加载失败", systemImage: "flame", description: err)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(Array(topics.enumerated()), id: \.offset) { idx, t in
                                topicRow(t, index: idx)
                            }
                        }
                        .padding(16)
                    }
                    .refreshable { await load() }
                }
            }
            .navigationTitle("热议话题")
            .task { if topics.isEmpty { await load() } }
        }
    }

    @ViewBuilder
    private func topicRow(_ t: Tieba_TopicList_NewTopicList, index: Int) -> some View {
        NavigationLink(value: AppRoute.topicDetail(id: "\(t.topicID)", name: t.topicName)) {
            HStack(alignment: .top, spacing: 12) {
                if !t.topicImage.isEmpty {
                    RemoteImage(url: URL(string: t.topicImage))
                        .frame(width: index < 3 ? 72 : 56, height: index < 3 ? 72 : 56)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        if index < 3 {
                            Text("\(index + 1)")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .frame(width: 18, height: 18)
                                .background(index == 0 ? Color.red : (index == 1 ? .orange : .yellow),
                                            in: RoundedRectangle(cornerRadius: 4))
                        }
                        if t.topicTag == 2 {
                            Text("热").font(.caption2).padding(.horizontal, 4)
                                .background(Color.red.opacity(0.15), in: RoundedRectangle(cornerRadius: 3))
                                .foregroundStyle(.red)
                        } else if t.topicTag == 1 {
                            Text("新").font(.caption2).padding(.horizontal, 4)
                                .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 3))
                                .foregroundStyle(.orange)
                        }
                        Text(t.topicName).font(.subheadline.weight(.medium)).lineLimit(1)
                    }
                    if !t.topicDesc.isEmpty {
                        EmoticonText(text: t.topicDesc, font: .caption, pointSize: 12, color: .secondary)
                            .lineLimit(index < 3 ? 3 : 1)
                    }
                    Text("\(shortNum(t.discussNum)) 讨论").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await TiebaExtraEndpoints.topicList(client: .shared)
            topics = data.topicList
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - 热议话题详情（对应 Android TopicDetailPage，HYBRID 通道）

@MainActor
struct TopicDetailPage: View {
    let topicId: String
    let topicName: String

    private static let pageSize = 10
    @State private var data: TopicDetailResponse?
    @State private var threads: [TopicDetailResponse.ThreadItem] = []
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorText: String?
    @State private var paginationFailed = false
    @State private var cursor = SequentialPageCursor()
    @State private var requests = RequestGeneration()
    @State private var lastId = ""
    @State private var hasMore = false

    var body: some View {
        Group {
            Group {
                if isLoading && threads.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let err = errorText, threads.isEmpty {
                    UnavailableView(title: "加载失败", systemImage: "flame", description: err,
                                    retry: { Task { await load(refresh: true) } })
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            header
                            if let errorText, !threads.isEmpty {
                                Text("刷新失败：\(errorText)")
                                    .font(.footnote).foregroundStyle(.secondary).padding(12)
                            }
                            ForEach(threads, id: \.thread_info?.tid?.value) { item in
                                threadRow(item)
                                Divider()
                            }
                            if hasMore, !isLoading {
                                if paginationFailed {
                                    Button("加载下一页失败，重试") { Task { await load(refresh: false) } }
                                        .disabled(isLoadingMore)
                                        .padding(12)
                                } else {
                                    LoadMoreFooter { await load(refresh: false) }.id(cursor.page)
                                }
                            }
                        }
                    }
                    .refreshable { await load(refresh: true) }
                }
            }
            .navigationTitle(topicName)
            .navigationBarTitleDisplayMode(.inline)
            .task { if cursor.page == 0 { await load(refresh: true) } }
        }
    }

    @ViewBuilder
    private var header: some View {
        if let info = data?.data?.topic_info {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    if let img = info.topic_image, !img.isEmpty {
                        RemoteImage(url: URL(string: img))
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(info.topic_name ?? topicName).font(.headline)
                        Text("\(shortNum(Int64(info.discuss_num?.value ?? 0))) 讨论")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let desc = info.topic_desc, !desc.isEmpty {
                    EmoticonText(text: desc, font: .footnote, pointSize: 13, color: .secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground))
        }
    }

    private func threadRow(_ item: TopicDetailResponse.ThreadItem) -> some View {
        NavigationLink(value: AppRoute.thread(id: Int64(item.thread_info?.tid?.value ?? 0),
                                        title: item.thread_info?.title ?? "",
                                        forumId: Int64(item.thread_info?.forum_id?.value ?? 0))) {
            VStack(alignment: .leading, spacing: 6) {
                EmoticonText(text: item.thread_info?.title ?? "", font: .headline, pointSize: 17, lineLimit: 2)
                if let abs = item.thread_info?.abstract, !abs.isEmpty {
                    EmoticonText(text: abs, font: .subheadline, pointSize: 15, color: .secondary, lineLimit: 3)
                }
                HStack(spacing: 10) {
                    if let f = item.thread_info?.forum_name, !f.isEmpty {
                        Text(f).font(.caption2).foregroundStyle(.blue)
                    }
                    if let r = item.thread_info?.reply_num {
                        Text("回复 \(r.value)").font(.caption2).foregroundStyle(.secondary)
                    }
                    if let a = item.thread_info?.agree_num {
                        Text("赞 \(a.value)").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func load(refresh: Bool) async {
        guard !Task.isCancelled, refresh || (!isLoading && !isLoadingMore && hasMore) else { return }
        let page = cursor.requestedPage(refresh: refresh)
        let requestedLastID = refresh ? "" : lastId
        let generation = requests.begin()
        isLoading = refresh
        isLoadingMore = !refresh
        defer {
            if requests.isCurrent(generation) {
                isLoading = false
                isLoadingMore = false
            }
        }
        do {
            let resp = try await TiebaJSONClient.shared.getTopicDetail(
                topicId: topicId, topicName: topicName, page: page,
                offset: (page - 1) * Self.pageSize, lastId: requestedLastID)
            guard !Task.isCancelled, requests.isCurrent(generation) else { return }
            let rows = resp.data?.relate_thread?.thread_list ?? []
            let existing = refresh ? [] : threads
            let valid = rows.filter { ($0.thread_info?.tid?.value ?? 0) > 0 }
            threads = existing + uniqueItems(valid,
                existingIDs: Set(existing.map { $0.thread_info?.tid?.value }), id: \.thread_info?.tid?.value)
            if refresh {
                data = resp
                errorText = nil
            }
            let nextLastID = String(rows.last?.feed_id?.value ?? 0)
            let responsePage = resp.data?.wreq?.pn?.int ?? page
            hasMore = resp.data?.has_more == true && responsePage == page &&
                nextLastID != "0" && nextLastID != requestedLastID
            lastId = nextLastID
            cursor.commit(page: page)
            paginationFailed = false
        } catch {
            guard !Task.isCancelled, requests.isCurrent(generation) else { return }
            if refresh {
                errorText = error.localizedDescription
            } else {
                paginationFailed = true
            }
        }
    }
}

// MARK: - 关注/粉丝列表（对应 Android FollowListPage / FansListPage）

@MainActor
struct FollowListView: View {
    /// true=关注列表 false=粉丝列表
    let isFollow: Bool
    let uid: Int64

    @State private var users: [FollowUser] = []
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorText: String?
    @State private var paginationFailed = false
    @State private var cursor = SequentialPageCursor()
    @State private var requests = RequestGeneration()
    @State private var hasMore = false
    @Bindable private var prefs = AppPreferences.shared

    struct FollowUser: Decodable {
        let id: FlexibleInt?
        let name: String?
        let name_show: String?
        let portrait: String?
        let intro: String?
        let has_concerned: FlexibleInt?
    }

    var body: some View {
        Group {
            Group {
                if isLoading && users.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let err = errorText, users.isEmpty {
                    UnavailableView(title: "加载失败", systemImage: "person.2", description: err,
                                    retry: { Task { await load(refresh: true) } })
                } else {
                    List {
                        if let errorText {
                            Text("刷新失败：\(errorText)")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else if users.isEmpty, !hasMore {
                            UnavailableView(title: isFollow ? "还没有关注的人" : "还没有粉丝",
                                            systemImage: "person.2")
                        }
                        ForEach(users, id: \.id?.value) { u in
                            NavigationLink(value: AppRoute.user(uid: u.id?.value ?? 0)) {
                                userRow(u)
                            }
                        }
                        if hasMore, !isLoading {
                            if paginationFailed {
                                Button("加载下一页失败，重试") { Task { await load(refresh: false) } }
                                    .disabled(isLoadingMore)
                            } else {
                                LoadMoreFooter { await load(refresh: false) }.id(cursor.page)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .refreshable { await load(refresh: true) }
                }
            }
            .navigationTitle(isFollow ? "关注" : "粉丝")
            .navigationBarTitleDisplayMode(.inline)
            .task { if cursor.page == 0 { await load(refresh: true) } }
        }
    }

    private func userRow(_ u: FollowUser) -> some View {
        HStack(spacing: 12) {
            AvatarView(url: Tieba_ThreadInfo.portraitURL(u.portrait ?? ""), size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(displayAccountName(username: u.name ?? "", nickname: u.name_show ?? "",
                                        showBoth: prefs.showBothUsernameAndNickname))
                    .font(.subheadline.weight(.medium))
                if let intro = u.intro, !intro.isEmpty {
                    EmoticonText(text: intro, font: .caption, pointSize: 12, color: .secondary, lineLimit: 1)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func load(refresh: Bool) async {
        guard !Task.isCancelled, refresh || (!isLoading && !isLoadingMore && hasMore) else { return }
        let page = cursor.requestedPage(refresh: refresh)
        let generation = requests.begin()
        isLoading = refresh
        isLoadingMore = !refresh
        defer {
            if requests.isCurrent(generation) {
                isLoading = false
                isLoadingMore = false
            }
        }
        do {
            let response = try await fetch(page: page)
            guard !Task.isCancelled, requests.isCurrent(generation) else { return }
            let existing = refresh ? [] : users
            let valid = response.users.filter { ($0.id?.value ?? 0) > 0 }
            let added = uniqueItems(valid, existingIDs: Set(existing.map { $0.id?.value }), id: \.id?.value)
            users = existing + added
            cursor.commit(page: page)
            hasMore = response.hasMore && response.currentPage == page && !response.users.isEmpty
            paginationFailed = false
            if refresh { errorText = nil }
        } catch {
            guard !Task.isCancelled, requests.isCurrent(generation) else { return }
            if refresh {
                errorText = error.localizedDescription
            } else {
                paginationFailed = true
            }
        }
    }

    private func fetch(page: Int) async throws -> (users: [FollowUser], currentPage: Int, hasMore: Bool) {
        struct Resp: Decodable {
            let pn: FlexibleInt?
            let follow_list: [FollowUser]?
            let user_list: [FollowUser]?
            let has_more: FlexibleInt?
            let page: PageInfo?
            struct PageInfo: Decodable {
                let current_page: FlexibleInt?
                let has_more: FlexibleInt?
            }
        }
        let path = isFollow ? "/c/u/follow/followList" : "/c/u/fans/page"
        var params: [String: String] = ["pn": "\(page)", "_client_version": ClientVersion.v12.rawValue]
        if uid != 0 { params["uid"] = "\(uid)" }
        let data = try await TiebaJSONClient.shared.post(path: path, params: params,
                                                         channel: .official, forceLogin: true)
        let resp = try TiebaJSONClient.decode(Resp.self, from: data)
        if isFollow {
            return (resp.follow_list ?? [], resp.pn?.int ?? page, resp.has_more?.value == 1)
        }
        return (resp.user_list ?? [], resp.page?.current_page?.int ?? page, resp.page?.has_more?.value == 1)
    }
}

// MARK: - 关注吧列表（他人可见，对应 Android UserLikeForumPage）

@MainActor
struct UserLikeForumListPage: View {
    let uid: Int64

    @State private var forums: [ForumItem] = []
    @State private var isLoading = false
    @State private var errorText: String?

    struct ForumItem: Decodable {
        let id: String?
        let name: String?
        let avatar: String?
        let slogan: String?
        let level_id: FlexibleString?
    }

    var body: some View {
        Group {
            Group {
                if isLoading && forums.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if forums.isEmpty {
                    UnavailableView(title: "暂无关注的吧", systemImage: "square.grid.2x2")
                } else {
                    List(forums, id: \.id) { f in
                        NavigationLink(value: AppRoute.forum(f.name ?? "")) {
                            HStack(spacing: 12) {
                                RemoteImage(url: URL(string: f.avatar ?? ""))
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.name ?? "").font(.subheadline.weight(.medium))
                                    if let s = f.slogan, !s.isEmpty {
                                        EmoticonText(text: s, font: .caption, pointSize: 12, color: .secondary, lineLimit: 1)
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .refreshable { await load() }
                }
            }
            .navigationTitle("关注的吧")
            .navigationBarTitleDisplayMode(.inline)
            .task { if forums.isEmpty { await load() } }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            struct Resp: Decodable {
                struct ForumList: Decodable {
                    let nonGconforum: [ForumItem]?
                    enum CodingKeys: String, CodingKey {
                        case nonGconforum = "non-gconforum"
                    }
                }
                let error_code: FlexibleString?
                let forum_list: ForumList?
            }
            var params: [String: String] = [
                "page_no": "1", "page_size": "50",
                "_client_version": ClientVersion.v12.rawValue,
            ]
            let myUid = TiebaJSONClient.shared.accountProvider()?.uid ?? ""
            if !uid.description.isEmpty, "\(uid)" != myUid {
                params["friend_uid"] = "\(uid)"
                params["is_guest"] = "1"
            } else {
                params["uid"] = myUid
            }
            let data = try await TiebaJSONClient.shared.post(path: "/c/f/forum/like",
                                                             params: params, channel: .official,
                                                             forceLogin: true)
            let resp = try TiebaJSONClient.decode(Resp.self, from: data)
            forums = resp.forum_list?.nonGconforum ?? []
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}
