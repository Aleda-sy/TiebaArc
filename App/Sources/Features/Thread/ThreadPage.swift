import SwiftUI
import UIKit
import PhotosUI
import AVKit
import ImageIO

private struct ThreadFontScaleKey: EnvironmentKey { static let defaultValue: Double? = nil }
private extension EnvironmentValues {
    var threadFontScale: Double? {
        get { self[ThreadFontScaleKey.self] }
        set { self[ThreadFontScaleKey.self] = newValue }
    }
}

enum ThreadFontScaleResolver {
    static func resolve(override: Double?, global: Double) -> Double {
        override ?? global
    }
}

private struct CompactImageRowLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let available = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 320
        let width = ThreadImageLayout.compactSingleWidth(containerWidth: available)
        let child = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
        return CGSize(width: available, height: child.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        let width = ThreadImageLayout.compactSingleWidth(containerWidth: bounds.width)
        subview.place(at: bounds.origin, anchor: .topLeading,
                      proposal: ProposedViewSize(width: width, height: nil))
    }
}

enum ThreadImageLayout {
    static func compactSingleWidth(containerWidth: CGFloat) -> CGFloat {
        min(containerWidth * 0.66, 460)
    }

    static func compactGridWidth(containerWidth: CGFloat, columnCount: Int) -> CGFloat {
        let columns = max(columnCount, 1)
        let preferredWidth = CGFloat(columns) * 150 + CGFloat(columns - 1) * 6
        return min(containerWidth, preferredWidth)
    }
}

enum ThreadReplyBodyLayout {
    static let avatarSize: CGFloat = 36
    static let avatarSpacing: CGFloat = 8
    static let authorToBodySpacing: CGFloat = 4
    static let sectionSpacing: CGFloat = 8
    static let cardVerticalPadding: CGFloat = 10
    static let subReplySpacing: CGFloat = 6
    static let subReplyPadding: CGFloat = 8
    static var authorColumnInset: CGFloat { avatarSize + avatarSpacing }

    static func usesUsernameColumn(floor: Int, alignWithUsername: Bool) -> Bool {
        floor > 1 && alignWithUsername
    }
}

/// 楼主 / 吧主 / 小吧主 徽章。沿用上游与原有楼主标识的主题色，吧务徽章底色略深，
/// 同一行同时出现时仍可区分。
struct ThreadAuthorBadgeView: View {
    let badge: ThreadAuthorBadge

    var body: some View {
        Text(badge.title)
            .font(.caption2.weight(.medium))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Color.accentColor.opacity(badge == .threadAuthor ? 0.1 : 0.18),
                        in: RoundedRectangle(cornerRadius: 6))
            .accessibilityLabel(badge.title)
    }
}

/// PbContent 富文本渲染（对应 Android PbContentRender 的 iOS 版）：
/// type 0/9/27/35/40=文字、1=链接、2=表情、3/20=图片、4=@用户、5=视频、10=语音
@MainActor
struct PbContentView: View {
    @Bindable private var preferences = AppPreferences.shared
    @Environment(\.openTiebaRoute) private var openRoute
    @Environment(\.threadFontScale) private var threadFontScale
    @State private var safariURL: URL?
    let contents: [Tieba_PbContent]
    var fontSize: Font = .body
    /// 沉浸阅读：不渲染图片/视频段
    var hideImages: Bool = false
    /// 点击图片回调（对齐 Android PbContentRender：点击进 PhotoViewActivity）
    /// 参数 = 本段全部图片条目（picId/展示/原图）+ 被点图片下标
    var onImageTap: (([PicViewItem], Int) -> Void)? = nil
    var photoPostID: UInt64 = 0
    var photoTransition: PhotoTransitionState? = nil
    var videoFallback: TiebaVideoDescriptor? = nil

    private enum Item {
        struct ImageValue {
            let url: URL?
            let aspect: CGFloat
            let index: Int?
        }
        case text(String)
        case image(ImageValue)
        case imageGroup([ImageValue])
        case link(String, String?)
        case video(TiebaVideoDescriptor)
        case voice(Int32)
    }

    private func renderContent() -> (items: [Item], photos: [PicViewItem]) {
        var result: [Item] = []
        var photos: [PicViewItem] = []
        var textBuffer = ""
        func flush() {
            if !textBuffer.isEmpty {
                result.append(.text(textBuffer))
                textBuffer = ""
            }
        }
        for c in contents {
            switch Int(c.type) {
            case 0, 9, 27, 35, 40:
                textBuffer += c.text
            case 1:
                flush()
                result.append(.link(c.link.isEmpty ? c.text : c.link, c.text.isEmpty ? nil : c.text))
            case 2:
                // Android：registerEmoticon(text, c) 后渲染 `#(c)`（text=id, c=名字）
                EmoticonManager.shared.register(id: c.text, name: c.c)
                textBuffer += TiebaTextParser.emoticonToken(id: c.text, name: c.c)
            case 3, 20:
                guard !hideImages else { break }
                flush()
                let display = Self.picURL(c, mode: preferences.imageLoadMode)
                let index = display == nil ? nil : photos.count
                if let display {
                    let origin = Self.normalizePicURL(c.originSrc.isEmpty ? c.bigSrc : c.originSrc) ?? display
                    photos.append(PicViewItem(id: tiebaPicId(from: origin.absoluteString),
                                              url: display.absoluteString, originUrl: origin.absoluteString))
                }
                result.append(.image(.init(url: display, aspect: Self.aspect(c), index: index)))
            case 4:
                textBuffer += "@\(c.text) "
            case 5:
                guard !hideImages else { break }
                flush()
                if let video = TiebaVideoDescriptor.inline(c, fallback: videoFallback) { result.append(.video(video)) }
            case 10:
                flush()
                result.append(.voice(Int32(c.duringTime)))
            default:
                break
            }
        }
        flush()
        guard preferences.postImageStyle == .compactGrid else { return (result, photos) }
        var compact: [Item] = []
        var index = 0
        while index < result.count {
            guard case .image = result[index] else { compact.append(result[index]); index += 1; continue }
            var group: [Item.ImageValue] = []
            while index < result.count, case .image(let value) = result[index] {
                group.append(value)
                index += 1
            }
            compact.append(group.count > 1 ? .imageGroup(group) : .image(group[0]))
        }
        return (compact, photos)
    }

    var body: some View {
        let rendered = renderContent()
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(rendered.items.enumerated()), id: \.offset) { _, item in
                switch item {
                case .text(let t):
                    if let destination = ThreadLinkResolver.firstURL(in: t) {
                        Button { openLink(destination) } label: {
                            EmoticonText(text: t, font: scaledFont, pointSize: fontSizePointSize,
                                         color: .primary, parseHTML: false)
                        }.buttonStyle(.plain)
                    } else {
                        EmoticonText(text: t, font: scaledFont, pointSize: fontSizePointSize,
                                     color: .primary, parseHTML: false)
                    }
                case .image(let image):
                    imageItem(url: image.url, aspect: image.aspect, ordinal: image.index,
                              photos: rendered.photos,
                              compact: preferences.postImageStyle.usesCompactPresentation)
                case .imageGroup(let images):
                    let columnCount = images.count >= 3 ? 3 : 2
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6),
                                             count: columnCount), spacing: 6) {
                        ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                            imageItem(url: image.url, aspect: 1, ordinal: image.index,
                                      photos: rendered.photos, compact: true, squareCrop: true)
                        }
                    }
                    .frame(maxWidth: ThreadImageLayout.compactGridWidth(
                               containerWidth: 462, columnCount: columnCount),
                           alignment: .leading)
                case .link(let raw, let visibleText):
                    if let destination = ThreadLinkResolver.resolve(raw, visibleText: visibleText) {
                        Button { openLink(destination) } label: {
                            EmoticonText(text: destination.displayText, font: scaledFont,
                                         pointSize: fontSizePointSize, color: .accentColor, parseHTML: false)
                        }.buttonStyle(.plain)
                    }
                case .video(let video):
                    NativeVideoCard(video: video)
                case .voice(let sec):
                    Label("语音 \(sec)″", systemImage: "waveform")
                        .font(scaledFont).foregroundStyle(.secondary)
                }
            }
        }
        .sheet(isPresented: Binding(get: { safariURL != nil }, set: { if !$0 { safariURL = nil } })) {
            if let safariURL { ExternalSafariSheet(url: safariURL).ignoresSafeArea() }
        }
    }

    private func openLink(_ resolved: ThreadLinkResolver.Resolved) {
        switch resolved.destination {
        case .tieba(let destination): openRoute(destination.route)
        case .external(let url): safariURL = url
        }
    }

    /// 贴吧图片 URL 归一化：服务端常返回 `//imgsrc.baidu.com/...` 协议相对地址
    /// （Android Glide 原生支持、URL(string:) 不支持）→ 补 https:；再百分号编码兜底
    static func normalizePicURL(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if !s.hasPrefix("//"), !s.contains("://"), s.hasPrefix("imgsrc.") || s.hasPrefix("tb") {
            s = "//" + s
        }
        return tiebaImageURL(s)
    }

    /// 图片 URL：originSrc > bigCdnSrc > bigSrc > cdnSrc > src（Android ImageUtil.getUrl 顺序）；
    /// 全部原图模式 origin 优先、全部不加载返回 nil
    static func picURL(_ c: Tieba_PbContent, mode: Int) -> URL? {
        guard mode != 2 else { return nil }
        let candidates = mode == 1
            ? [c.originSrc, c.bigCdnSrc, c.bigSrc, c.cdnSrc, c.src]
            : [c.bigCdnSrc, c.bigSrc, c.originSrc, c.cdnSrc, c.src]
        let s = candidates.first { !$0.isEmpty } ?? ""
        return Self.normalizePicURL(s)
    }

    /// 单张图片：有点击回调且 URL 有效时仅在图片自身热区挂手势
    /// （URL 为 nil 的占位块不可进查看器，避免打开空列表显示「无图片」）
    @ViewBuilder
    private func imageItem(url: URL?, aspect: CGFloat, ordinal: Int?, photos: [PicViewItem],
                           compact: Bool = false, squareCrop: Bool = false) -> some View {
        let image = Color.clear
            .aspectRatio(squareCrop ? 1 : aspect, contentMode: .fit)
            .overlay {
                RemoteImage(url: url, contentMode: squareCrop ? .fill : .fit,
                            allowsRetry: onImageTap == nil)
            }
        let img = Group {
            if compact && !squareCrop {
                CompactImageRowLayout {
                    image
                }
            } else {
                image.frame(maxWidth: .infinity)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        if let onImageTap, let ordinal, url != nil {
            Button { onImageTap(photos, ordinal) } label: {
                img.contentShape(Rectangle())
                    .photoTransitionSource(PhotoSourceID(postID: photoPostID, index: ordinal),
                                           photoID: photos[ordinal].id, state: photoTransition)
            }
                .buttonStyle(.plain)
                .accessibilityLabel("查看图片 \(ordinal + 1)")
        } else {
            img
        }
    }

    /// bsize "宽,高" → aspect ratio
    static func aspect(_ c: Tieba_PbContent) -> CGFloat {
        let parts = c.bsize.split(separator: ",")
        guard parts.count == 2,
              let w = Double(parts[0]), w > 0,
              let h = Double(parts[1]), h > 0 else { return 4.0 / 3.0 }
        return CGFloat(w / h)
    }

    /// SwiftUI Font → 近似点值（EmoticonText 行内图缩放用）
    var fontSizePointSize: CGFloat {
        let base: CGFloat
        if fontSize == .caption2 || fontSize == .caption { base = 12 }
        else if fontSize == .footnote { base = 13 }
        else if fontSize == .subheadline { base = 15 }
        else if fontSize == .callout { base = 16 }
        else if fontSize == .title3 || fontSize == .headline { base = 20 }
        else if fontSize == .title2 { base = 22 }
        else if fontSize == .title { base = 28 }
        else { base = 17 }
        return base * ThreadFontScaleResolver.resolve(override: threadFontScale,
                                                       global: preferences.fontScale)
    }

    private var scaledFont: Font { .system(size: fontSizePointSize) }
}

// MARK: - 帖子详情页

/// PbPage.r 的排序值；热门首页还需要 pn=1，由请求构造器处理。
enum ThreadReplyOrder: Int32, CaseIterable, Hashable, Identifiable {
    case ascending = 0
    case descending = 1
    case hot = 2

    var id: Int32 { rawValue }

    var title: String {
        switch self {
        case .ascending: return "正序"
        case .descending: return "倒序"
        case .hot: return "热门"
        }
    }

    var systemImage: String {
        switch self {
        case .ascending: return "arrow.up"
        case .descending: return "arrow.down"
        case .hot: return "flame"
        }
    }
}

struct ThreadReplyFilter: Hashable {
    var onlyAuthor = false
    var order: ThreadReplyOrder = .ascending

    /// 首楼独立置顶，回复继续使用服务端顺序，倒序/热门均不在本地反转或重排。
    static func posts(from data: Tieba_PbPage_PbPageResponseData, pinFirstFloor: Bool,
                      knownFloors: [UInt64: UInt32] = [:],
                      retainingFirstFloor: Tieba_Post? = nil) -> [Tieba_Post] {
        var posts = uniqueItems(data.postList, existingIDs: [], id: \.id)
        // 热门回复省略 floor；只恢复已经由服务端确认的楼层号，不能把排名当楼层。
        for index in posts.indices where posts[index].floor == 0 {
            posts[index].floor = knownFloors[posts[index].id] ?? 0
        }
        guard pinFirstFloor else { return posts }
        let firstFloorIndex = posts.firstIndex { $0.floor == 1 }
        guard var firstFloor = retainingFirstFloor ?? firstFloorIndex.map({ posts[$0] })
                ?? (data.hasFirstFloorPost && data.firstFloorPost.id != 0 ? data.firstFloorPost : nil) else {
            return posts
        }
        if firstFloor.floor == 0 { firstFloor.floor = 1 }
        if firstFloor.authorID == 0 { firstFloor.authorID = data.thread.author.id }
        if !firstFloor.hasAuthor { firstFloor.author = data.thread.author }
        posts.removeAll { $0.id == firstFloor.id }
        posts.insert(firstFloor, at: 0)
        return posts
    }
}

/// 帖子页（对应 Android `ThreadPage`）：楼层列表 + 分页 + 楼中楼入口
@MainActor
struct ThreadPage: View {
    let threadID: Int64
    let title: String
    var forumId: Int64 = 0
    /// 初始只看楼主/倒序（收藏页「自动只看楼主/倒序」设置传入）
    var initialOnlyLz = false
    var initialSortDesc = false
    var preview: ThreadPreview? = nil

    @Environment(AppState.self) private var appState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.openTiebaRoute) private var openRoute
    @ObservedObject private var blocker = BlockManager.shared
    @Bindable private var prefs = AppPreferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var posts: [Tieba_Post] = []
    @State private var knownFloors: [UInt64: UInt32] = [:]
    @State private var resolvedTitle = ""
    @State private var threadAuthorID: Int64 = 0
    @State private var responseUser = Tieba_User()
    @State private var temporaryFontScale: Double?
    @State private var forumName = ""
    @State private var forumAvatar = ""
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorText: String?
    @State private var pageCursor = ThreadPageCursor()
    @State private var requestGeneration = RequestGeneration()
    @State private var loadedFilter: ThreadReplyFilter?
    @State private var paginationFailed = false
    @State private var filter = ThreadReplyFilter()
    /// 已加载的最低页（pn，正序时支持「加载上一页」）
    @State private var lowestPage = 0
    /// 沉浸阅读（Android immersiveMode：隐藏图片与楼中楼预览，纯文字阅读）
    @State private var immersive = false
    /// 从响应里补全的 forum id（首页请求可能未带）
    @State private var resolvedForumId: Int64 = 0
    @State private var isStored = false
    @State private var lastVisiblePostID: UInt64?
    @State private var toast: String?
    @State private var showReply = false
    @State private var photoPresentation: PhotoPresentation?
    @State private var photoTransition = PhotoTransitionState()
    @State private var showReport = false
    @State private var showShare = false
    @State private var reportURL: URL?
    @State private var showJumpPage = false
    @State private var jumpPageInput = ""
    @State private var selectedPollOptions: Set<UInt64> = []
    @State private var pollVoted = false
    @State private var pollVoting = false
    /// 主题贴的投票信息（PbPage 响应的 thread.poll_info）
    @State private var pollInfo: Tieba_PollInfo?
    /// 全帖点赞状态（PbPage 响应的 thread.agree，Android BottomBar 同源）
    @State private var threadAgree: Tieba_Agree?
    @State private var topicVideo: TiebaVideoDescriptor?
    /// 指定楼层回复（楼层 contextMenu「回复」）
    @State private var replyToFloor: Tieba_Post?
    /// 回复完成后滚动锚点
    @State private var scrollTarget: String?
    /// 仅当本次打开的回复 sheet 真的发送成功才刷新+滚动（关闭取消不该动列表）
    @State private var replyPosted = false

    var body: some View {
        ZStack { content }
            .environment(\.threadFontScale, Optional(temporaryFontScale ?? prefs.fontScale))
            .background(Color(.systemBackground))
            .navigationTitle(horizontalSizeClass == .regular ? "" : forumDisplayName(displayForumName, fallback: "帖子"))
            .navigationBarTitleDisplayMode(.inline)
            .nativeLeadingTitle(forumDisplayName(displayForumName, fallback: "帖子"),
                                action: regularForumAction)
            // 导航栏中央吧名：点击进对应贴吧（Android 顶栏吧名可点对齐）
            .toolbar {
                if horizontalSizeClass != .regular,
                   let route = ThreadNavigationContext(forumName: displayForumName,
                                                       forumAvatar: forumAvatar.isEmpty ? (preview?.forumAvatar ?? "") : forumAvatar).forumRoute {
                    ToolbarItem(placement: .principal) {
                        TiebaRouteLink(value: route) {
                            HStack(spacing: 6) {
                                forumToolbarAvatar
                                Text(forumDisplayName(displayForumName))
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                            }
                            .foregroundStyle(.primary)
                        }
                        .tint(.primary)
                        .accessibilityIdentifier("thread.openForum")
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if showsReplyControls {
                    replyBar
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    // 回帖入口在底部回复栏（Android BottomBar 对齐）
                    Menu {
                        Menu("筛选与排序") { replyFilterMenu }
                        Menu("字号") {
                            Picker("当前帖子字号", selection: $temporaryFontScale) {
                                Text("跟随全局").tag(nil as Double?)
                                ForEach(FontScaleOption.scales, id: \.self) { scale in
                                    Text(FontScaleOption.label(for: scale)).tag(Optional(scale))
                                }
                            }
                            Button("设为全局默认") {
                                prefs.fontScale = temporaryFontScale ?? prefs.fontScale
                                temporaryFontScale = nil
                            }
                        }
                        Button {
                            immersive.toggle()
                        } label: {
                            Label(immersive ? "退出沉浸阅读" : "沉浸阅读",
                                  systemImage: immersive ? "text.page" : "book")
                        }
                        Button {
                            showJumpPage = true
                        } label: {
                            Label("跳页", systemImage: "arrow.right.to.line")
                        }
                        Button {
                            Task { await toggleStore() }
                        } label: {
                            Label(isStored ? "取消收藏" : "收藏", systemImage: isStored ? "star.fill" : "star")
                        }
                        Button {
                            UIPasteboard.general.string = "https://tieba.baidu.com/p/\(threadID)"
                            toast = "链接已复制"
                        } label: {
                            Label("复制链接", systemImage: "link")
                        }
                        Button { showShare = true } label: {
                            Label("分享", systemImage: "square.and.arrow.up")
                        }
                        if appState.isLoggedIn {
                            Divider()
                            Button {
                                Task { await reportThread() }
                            } label: {
                                Label("举报主题贴", systemImage: "exclamationmark.bubble")
                            }
                            if canDeleteTopic {
                                Button(role: .destructive) {
                                    Task { await deleteThread() }
                                } label: {
                                    Label("删除主题贴", systemImage: "trash")
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(.primary)
                    }
                    .tint(.primary)
                }
            }
            .photoViewer(presentation: $photoPresentation, transition: photoTransition)
            .sheet(isPresented: $showShare) {
                ThreadShareSheet(text: TiebaShareText.thread(title: displayTitle, tid: threadID))
            }
            .sheet(isPresented: $showReport) {
                if let reportURL {
                    NavigationStack { WebViewPage(url: reportURL).tiebaNavigationDestinations() }
                }
            }
            .alert("跳页", isPresented: $showJumpPage) {
                TextField("页码（1 起）", text: $jumpPageInput)
                    .keyboardType(.numberPad)
                Button("跳转") {
                    guard let target = Int32(jumpPageInput), target > 0 else { return }
                    let pn = target == 1 ? 0 : Int(target)
                    Task { await reload(page: pn) }
                }
                Button("取消", role: .cancel) { }
            } message: {
                Text("当前第 \(max(1, pageCursor.currentPage)) 页")
            }
            .sheet(isPresented: $showReply) {
                ReplyRiskGate(threadID: threadID, postID: Int64(bitPattern: replyToFloor?.id ?? 0)) {
                    ReplySheet(threadId: threadID, forumId: resolvedForumId,
                               forumName: forumName.isEmpty ? "" : forumName,
                               postId: Int64(bitPattern: replyToFloor?.id ?? 0),
                               quoteHint: replyToFloor.map { "回复 @\($0.displayAuthorName)" } ?? "",
                               onReplied: { replyPosted = true })
                }
            }
            .onChange(of: showReply) { _, showing in
                // 仅回复成功后刷新并滚到自己楼层；直接关闭 sheet 不动列表（用户反馈：关闭即回滚底部）
                if !showing {
                    defer { replyToFloor = nil }
                    guard replyPosted else { return }
                    replyPosted = false
                    Task {
                        await reload()
                        scrollTarget = "threadBottom"
                    }
                }
            }
            .onDisappear { temporaryFontScale = nil }
            .toast($toast)
            .background(Color(.systemBackground).ignoresSafeArea())
            .task {
                if resolvedForumId == 0, forumId != 0 { resolvedForumId = forumId }
                if posts.isEmpty {
                    // 收藏页「自动只看楼主/倒序」设置（对齐 Android HabitSettings）
                    filter = ThreadReplyFilter(onlyAuthor: initialOnlyLz,
                                               order: initialSortDesc ? .descending : .ascending)
                    await reload()
                }
            }
    }

    private var showsReplyControls: Bool {
        !immersive && !prefs.safeMode
    }

    private var canDeleteTopic: Bool {
        ThreadDeletePermission.canDeleteTopic(currentUser: responseUser,
                                              isAuthor: isMyPost(posts.first(where: { $0.floor == 1 }) ?? posts.first ?? Tieba_Post()))
    }

    private var activeFontScale: CGFloat { CGFloat(temporaryFontScale ?? prefs.fontScale) }

    private var authorFilterBinding: Binding<Bool> {
        Binding(get: { filter.onlyAuthor }, set: { value in
            setFilter(ThreadReplyFilter(onlyAuthor: value, order: filter.order))
        })
    }

    private var replyOrderBinding: Binding<ThreadReplyOrder> {
        Binding(get: { filter.order }, set: { value in
            setFilter(ThreadReplyFilter(onlyAuthor: filter.onlyAuthor, order: value))
        })
    }

    private func setFilter(_ value: ThreadReplyFilter) {
        guard value != filter else { return }
        filter = value
        Task { await reload() }
    }

    @ViewBuilder
    private var replyFilterMenu: some View {
        Picker("回复范围", selection: authorFilterBinding) {
            Label("全部回复", systemImage: "person.3").tag(false)
            Label("只看楼主", systemImage: "person.crop.circle").tag(true)
        }
        Picker("回复排序", selection: replyOrderBinding) {
            ForEach(ThreadReplyOrder.allCases) { order in
                Label(order.title, systemImage: order.systemImage).tag(order)
            }
        }
    }

    private var replyFilters: some View {
        HStack(spacing: 16) {
            Picker("回复范围", selection: authorFilterBinding) {
                Text("全部回复").tag(false)
                Text("只看楼主").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 250)
            .accessibilityIdentifier("thread.replyFilter")
            Spacer(minLength: 0)
            Menu {
                Picker("回复排序", selection: replyOrderBinding) {
                    ForEach(ThreadReplyOrder.allCases) { order in
                        Label(order.title, systemImage: order.systemImage).tag(order)
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(filter.order.title)
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                }
                .font(.subheadline.weight(.medium))
                .frame(minWidth: 54, minHeight: 36)
                .contentShape(Rectangle())
            }
            .foregroundStyle(.primary)
            .accessibilityLabel("回复排序：\(filter.order.title)")
            .accessibilityIdentifier("thread.replyOrder")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(.systemBackground))
    }

    private var regularForumAction: (() -> Void)? {
        guard let route = ThreadNavigationContext(
            forumName: displayForumName,
            forumAvatar: forumAvatar.isEmpty ? (preview?.forumAvatar ?? "") : forumAvatar).forumRoute else { return nil }
        return { openRoute(route) }
    }

    private var forumToolbarAvatar: some View {
        Group {
            if let url = tiebaImageURL(forumAvatar) ?? tiebaImageURL(preview?.forumAvatar ?? "")
                ?? ForumAvatarCache.shared.url(for: displayForumName) {
                RemoteImage(url: url)
            } else {
                Image(systemName: "text.bubble.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(CommunityDesign.subtleFill)
            }
        }
        .frame(width: 22, height: 22)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
    }

    private var replyBar: some View {
        Group {
            if #available(iOS 26, *) {
                GlassEffectContainer(spacing: 12) { replyBarControls }
            } else {
                replyBarControls
            }
        }
        .font(.subheadline)
        .foregroundStyle(.primary)
        .buttonStyle(.plain)
        .frame(maxWidth: 500)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var replyBarControls: some View {
        HStack(spacing: 12) {
            Button { showReply = true } label: {
                Label("回复", systemImage: "arrowshape.turn.up.left")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, 16)
                    .contentShape(Capsule())
            }
            .modifier(ThreadReplySurface())
            .accessibilityIdentifier("dock.reply")
            LikeButton(threadId: threadID,
                       postId: Int64(bitPattern: posts.first(where: { $0.floor == 1 })?.id ?? 0),
                       isLiked: threadAgree.map { $0.hasAgree_p == 1 } ?? preview?.hasAgreed ?? false,
                       count: threadAgree?.agreeNum ?? preview?.agreeNum ?? 0, floating: true, toolbar: true)
                .padding(.horizontal, 8)
                .modifier(ThreadReplySurface())
                .accessibilityIdentifier("dock.agree")
        }
    }

    private func toggleStore() async {
        guard appState.isLoggedIn else { toast = "请先登录"; return }
        let postID = TiebaStoreTarget.postID(
            loadedPostIDs: posts.map(\.id),
            lastVisiblePostID: lastVisiblePostID)
        guard postID != 0 else { toast = "正文尚未加载，请稍后重试"; return }
        do {
            if isStored {
                try await TiebaWriteEndpoints.removeStore(threadId: threadID)
                isStored = false
                toast = "已取消收藏"
            } else {
                try await TiebaWriteEndpoints.addStore(threadId: threadID, postId: postID)
                isStored = true
                toast = "收藏成功"
            }
            HistoryStore.record(type: 2, id: "\(threadID)", title: title,
                                subtitle: forumName, avatar: "")
        } catch {
            toast = error.localizedDescription
        }
    }

    /// 是否自己的楼层（对应 Android isSelfPost：author_id == user.id）
    private func isMyPost(_ post: Tieba_Post) -> Bool {
        guard let uidStr = appState.account?.uid, let uid = Int64(uidStr) else { return false }
        return post.author.id == uid
    }

    /// 举报楼层（对应 Android reportPost：checkjubao 拿 URL → 内置 WebView）
    private func report(_ post: Tieba_Post) async {
        guard appState.isLoggedIn else { toast = "请先登录"; return }
        do {
            let url = try await TiebaWriteEndpoints.checkReport(postId: "\(post.id)")
            if !url.isEmpty, let u = URL(string: url) {
                reportURL = u
                showReport = true
            } else {
                toast = "举报页地址获取失败"
            }
        } catch {
            toast = error.localizedDescription
        }
    }

    /// 删除回复（对应 Android DeletePost）
    private func deletePost(_ post: Tieba_Post) async {
        guard appState.isLoggedIn, let account = appState.account else { return }
        if AppPreferences.shared.safeMode { toast = "安全模式已开启，写操作被拦截"; return }
        do {
            try await TiebaWriteEndpoints.delPost(
                forumId: resolvedForumId, forumName: forumName,
                threadId: threadID, postId: Int64(bitPattern: post.id),
                tbs: account.tbs, delMyPost: isMyPost(post))
            posts.removeAll { $0.id == post.id }
            toast = "已删除"
        } catch {
            toast = error.localizedDescription
        }
    }

    private func openPhoto(_ items: [PicViewItem], _ index: Int) {
        photoPresentation = PhotoPresentation(items: items, index: index,
                                             context: PicPageContext(forumId: resolvedForumId,
                                                                     forumName: forumName,
                                                                     threadId: threadID,
                                                                     seeLz: filter.onlyAuthor, objType: "pb"))
    }

    private var displayForumName: String { forumName.isEmpty ? (preview?.forumName ?? "") : forumName }

    private func floorRoute(_ post: Tieba_Post, floor: Int) -> AppRoute {
        .floor(threadId: threadID, postId: Int64(bitPattern: post.id), forumId: resolvedForumId,
               forumName: displayForumName, floor: floor)
    }

    /// 举报主题贴（用首楼 pid）
    private func reportThread() async {
        guard let first = posts.first else { return }
        await report(first)
    }

    /// 删除主题贴（对应 Android delThreadFlow；delete_my_thread 由是否楼主决定）
    private func deleteThread() async {
        guard appState.isLoggedIn, let account = appState.account else { return }
        if AppPreferences.shared.safeMode { toast = "安全模式已开启，写操作被拦截"; return }
        let isMine = isMyPost(posts.first ?? Tieba_Post())
        do {
            try await TiebaWriteEndpoints.delThread(
                forumId: resolvedForumId, forumName: forumName, threadId: threadID,
                tbs: account.tbs, delMyThread: isMine)
            toast = "已删除主题贴"
        } catch {
            toast = error.localizedDescription
        }
    }

    private var loadingPreview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !displayTitle.isEmpty {
                    EmoticonText(text: displayTitle, font: .title2.weight(.bold),
                                 pointSize: 22, parseHTML: false)
                        .accessibilityAddTraits(.isHeader)
                }
                HStack(spacing: 10) {
                    AvatarView(url: tiebaImageURL(preview?.authorAvatar ?? ""), size: 38, allowsRetry: false)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(preview.flatMap { $0.authorName.isEmpty ? nil : $0.authorName } ?? "正在加载作者")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(preview?.authorName.isEmpty == false ? .primary : .secondary)
                        if !displayForumName.isEmpty {
                            Text(forumDisplayName(displayForumName)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                ProgressView("正在加载正文…")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .adaptiveReadingWidth()
        }
        .floatingScrollEdge(.vertical)
    }

    @ViewBuilder
    private var content: some View {
        if loadedFilter == nil && errorText == nil {
            loadingPreview
        } else if let err = errorText, loadedFilter == nil {
            UnavailableView(title: "加载失败", systemImage: "wifi.exclamationmark",
                                description: err, retry: { Task { await reload() } })
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if !displayTitle.isEmpty {
                            EmoticonText(text: displayTitle,
                                         font: .system(size: 22 * activeFontScale, weight: .bold),
                                         pointSize: 22 * activeFontScale, parseHTML: false)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.top, 20)
                                .padding(.bottom, 16)
                                .accessibilityAddTraits(.isHeader)
                        }
                        if let errorText, !isRefreshingReplies {
                            Button(errorText) { Task { await reload() } }
                                .font(.footnote).padding(12)
                        }
                        // 投票组件（对应 Android PollWidget，置于楼层列表顶部）
                        if let poll = pollInfo {
                            pollSection(poll)
                            Divider()
                        }
                        // 正序时支持向上补齐更早页（Android「加载上一页」）
                        if !isRefreshingReplies, filter.order == .ascending, lowestPage > 0 {
                            Button {
                                Task { await loadPrev() }
                            } label: {
                                HStack {
                                    Spacer()
                                    if isLoadingMore { ProgressView() }
                                    Text("加载上一页（第 \(lowestPage) 页）")
                                        .font(.footnote).foregroundStyle(.primary)
                                    Spacer()
                                }
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                        }
                        if !displayedPosts.contains(where: { $0.floor == 1 }) {
                            replyFilters
                            Divider()
                        }
                        ForEach(displayedPosts, id: \.id) { post in
                            let floor = Int(post.floor)
                            let visibility = blocker.visibility(
                                authorID: post.authorID != 0 ? post.authorID : post.author.id,
                                authorName: post.author.name.isEmpty ? post.author.nameShow : post.author.name,
                                comment: floor != 1 ? post.content.map(\.text).joined() : nil,
                                hideBlocked: prefs.hideBlockedContent || immersive)
                            Group {
                                switch visibility {
                                case .visible:
                                    postCard(post, floor: floor)
                                    Divider()
                                case .blocked:
                                    BlockedContentRow()
                                    Divider()
                                case .hidden: EmptyView()
                                }
                            }
                            .onAppear { lastVisiblePostID = post.id }
                            if post.floor == 1 {
                                replyFilters
                                Divider()
                            }
                        }
                        if isRefreshingReplies {
                            VStack(spacing: 12) {
                                if let errorText {
                                    Text(errorText).font(.footnote).foregroundStyle(.secondary)
                                    Button("重新加载回复") { Task { await reload() } }
                                } else {
                                    ProgressView("正在加载回复…")
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(24)
                            .accessibilityIdentifier("thread.replyRefresh")
                        }
                        if !isRefreshingReplies, !isLoading, pageCursor.hasMore {
                            if paginationFailed {
                                Button("加载下一页失败，重试") { Task { await loadMore() } }
                                    .font(.footnote).padding(16).disabled(isLoadingMore)
                            } else {
                                ProgressView().frame(maxWidth: .infinity).padding(16)
                                    .task(id: pageCursor.currentPage) { await loadMore() }
                            }
                        }
                        Color.clear.frame(height: 1).id("threadBottom")
                    }
                    .adaptiveReadingWidth()
                }
                .background(Color(.systemBackground))
                .scrollBounceBehavior(.always, axes: .vertical)
                .floatingScrollEdge([.top, .bottom])
                .refreshable { await reload() }
                .onChange(of: scrollTarget) { _, target in
                    guard let target else { return }
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                        proxy.scrollTo(target, anchor: .bottom)
                    }
                    self.scrollTarget = nil
                }
            }
        }
    }

    private var displayTitle: String {
        resolvedTitle.isEmpty ? TiebaTextParser.normalized(title) : resolvedTitle
    }

    private var isRefreshingReplies: Bool {
        loadedFilter != nil && loadedFilter != filter
    }

    private var displayedPosts: [Tieba_Post] {
        isRefreshingReplies ? posts.filter { $0.floor == 1 } : posts
    }

    // MARK: 投票（对应 Android PollWidget + ThreadUiIntent.PollThread）

    @ViewBuilder
    private func pollSection(_ poll: Tieba_PollInfo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !poll.title.isEmpty {
                Text(poll.title).font(.subheadline.weight(.semibold))
            }
            let total = poll.options.reduce(0) { $0 + $1.num }
            ForEach(Array(poll.options.enumerated()), id: \.element.id) { _, opt in
                Button {
                    guard appState.isLoggedIn, !pollVoted, !pollVoting, !prefs.safeMode else { return }
                    selectedPollOptions = PollSelection.toggling(UInt64(opt.id), in: selectedPollOptions,
                                                                allowsMultiple: poll.isMulti == 1)
                } label: {
                    HStack {
                        Image(systemName: selectedPollOptions.contains(UInt64(opt.id))
                              ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selectedPollOptions.contains(UInt64(opt.id)) ? .blue : .secondary)
                        Text(opt.text).font(.footnote)
                        Spacer()
                        if pollVoted {
                            Text("\(shortNum(opt.num))票")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .padding(10)
                    .background(Color(.secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(pollVoted || pollVoting || prefs.safeMode || !appState.isLoggedIn)
            }
            Button {
                Task { await vote() }
            } label: {
                Text(pollVoted ? "已投票" : "投票")
                    .frame(maxWidth: .infinity)
                    .font(.footnote.bold())
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectedPollOptions.isEmpty || pollVoted || pollVoting || prefs.safeMode || !appState.isLoggedIn)
            if prefs.safeMode {
                Text("安全模式已开启，投票已禁用。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if total > 0 {
                Text("共 \(shortNum(total)) 人投票")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(16)
    }

    private func vote() async {
        guard pollInfo != nil, !pollVoting, !pollVoted, !selectedPollOptions.isEmpty else { return }
        guard appState.isLoggedIn, let uid = appState.account?.uid else { return }
        if AppPreferences.shared.safeMode { toast = "安全模式已开启，写操作被拦截"; return }
        let options = selectedPollOptions.map(String.init).joined(separator: ",")
        pollVoting = true
        defer { pollVoting = false }
        do {
            try await TiebaExtraEndpoints.addPollPost(client: .shared, forumId: resolvedForumId,
                                                      threadId: threadID, options: options)
            guard appState.account?.uid == uid else { return }
            pollVoted = true
            toast = "投票成功"
            await reload()
        } catch {
            guard appState.account?.uid == uid else { return }
            toast = error.localizedDescription
        }
    }

    private func reload(page: Int = 0) async {
        guard !Task.isCancelled else { return }
        let requestedFilter = filter
        let generation = requestGeneration.begin()
        isLoading = true
        isLoadingMore = false
        paginationFailed = false
        errorText = nil
        defer { if requestGeneration.isCurrent(generation) { isLoading = false } }
        do {
            let data = try await fetchPosts(page: page, filter: requestedFilter)
            guard canCommit(generation, filter: requestedFilter) else { return }
            let isFilterChange = loadedFilter != nil && loadedFilter != requestedFilter
            let retainedFirstFloor = isFilterChange ? posts.first(where: { $0.floor == 1 }) : nil
            posts = ThreadReplyFilter.posts(from: data, pinFirstFloor: page <= 1,
                                             knownFloors: knownFloors,
                                             retainingFirstFloor: retainedFirstFloor)
            posts.resolveAuthors(AuthorResolver.map(data.userList + [data.thread.author]))
            responseUser = data.user
            rememberFloors(in: posts)
            loadedFilter = requestedFilter
            if !isFilterChange {
                if !data.forum.name.isEmpty { forumName = data.forum.name }
                if !data.forum.avatar.isEmpty { forumAvatar = data.forum.avatar }
                ForumAvatarCache.shared.remember(name: displayForumName, avatar: forumAvatar)
                threadAgree = data.thread.agree
                topicVideo = TiebaVideoDescriptor.thread(data.thread)
                resolvedTitle = data.thread.title
                threadAuthorID = data.thread.author.id != 0 ? data.thread.author.id : data.thread.authorID
                if resolvedForumId == 0 {
                    resolvedForumId = forumId != 0 ? forumId : data.forum.id
                }
                // 投票信息属于首楼，切换回复筛选不重置已加载的主题内容。
                let poll = data.thread.pollInfo
                pollInfo = (!poll.options.isEmpty || !poll.title.isEmpty) ? poll : nil
                pollVoted = poll.isPolled == 1
                selectedPollOptions = Set(poll.polledValue.split(separator: ",").compactMap { UInt64($0) })
            }
            lowestPage = page
            pageCursor = ThreadPageCursor()
            pageCursor.commit(requestedPage: page, responseCurrentPage: Int(data.page.currentPage),
                              hasMore: data.page.hasMore_p != 0)
            errorText = nil
            // 记录浏览历史（对齐 Android HistoryUtil.recordThread）
            HistoryStore.record(type: 2, id: "\(threadID)", title: displayTitle,
                                subtitle: forumName, avatar: "")
        } catch {
            guard canCommit(generation, filter: requestedFilter) else { return }
            errorText = error.localizedDescription
        }
    }

    private func loadMore() async {
        let requestedFilter = filter
        guard !Task.isCancelled, !isLoading, !isLoadingMore,
              loadedFilter == requestedFilter, pageCursor.hasMore else { return }
        let generation = requestGeneration.begin()
        isLoadingMore = true
        defer { if requestGeneration.isCurrent(generation) { isLoadingMore = false } }
        do {
            let requestedPage = pageCursor.requestedPage(forNextPage: true)
            let data = try await fetchPosts(page: requestedPage, filter: requestedFilter)
            guard canCommit(generation, filter: requestedFilter) else { return }
            var more = ThreadReplyFilter.posts(from: data, pinFirstFloor: false, knownFloors: knownFloors)
            more.resolveAuthors(AuthorResolver.map(data.userList + [data.thread.author]))
            rememberFloors(in: more)
            posts += uniqueItems(more, existingIDs: Set(posts.map(\.id)), id: \.id)
            pageCursor.commit(requestedPage: requestedPage, responseCurrentPage: Int(data.page.currentPage),
                              hasMore: data.page.hasMore_p != 0)
            paginationFailed = false
        } catch {
            guard canCommit(generation, filter: requestedFilter) else { return }
            paginationFailed = true
        }
    }

    /// 加载上一页（Android「加载上一页」：正序时向上补齐更早的楼层页）
    private func loadPrev() async {
        let requestedFilter = filter
        guard !Task.isCancelled, !isLoading, !isLoadingMore, requestedFilter.order == .ascending,
              loadedFilter == requestedFilter,
              let previousPage = ThreadPageCursor.previousPage(before: lowestPage) else { return }
        let generation = requestGeneration.begin()
        isLoadingMore = true
        defer { if requestGeneration.isCurrent(generation) { isLoadingMore = false } }
        do {
            let data = try await fetchPosts(page: previousPage, filter: requestedFilter)
            guard canCommit(generation, filter: requestedFilter) else { return }
            var earlier = data.postList
            earlier.resolveAuthors(AuthorResolver.map(data.userList + [data.thread.author]))
            rememberFloors(in: earlier)
            posts = uniqueItems(earlier, existingIDs: Set(posts.map(\.id)), id: \.id) + posts
            lowestPage = previousPage
        } catch {
            guard canCommit(generation, filter: requestedFilter) else { return }
            toast = error.localizedDescription
        }
    }

    private func fetchPosts(page: Int, filter: ThreadReplyFilter) async throws -> Tieba_PbPage_PbPageResponseData {
        try await TiebaEndpoints.pbPage(client: .shared, threadId: threadID, page: page,
                                        forumId: resolvedForumId, seeLz: filter.onlyAuthor,
                                        sortType: filter.order.rawValue)
    }

    private func canCommit(_ generation: UInt64, filter: ThreadReplyFilter) -> Bool {
        !Task.isCancelled && requestGeneration.isCurrent(generation) && self.filter == filter
    }

    private func rememberFloors(in posts: [Tieba_Post]) {
        for post in posts where post.floor > 0 {
            knownFloors[post.id] = post.floor
        }
    }

    @ViewBuilder
    private func postCard(_ post: Tieba_Post, floor: Int) -> some View {
        let aligned = ThreadReplyBodyLayout.usesUsernameColumn(
            floor: floor, alignWithUsername: prefs.alignReplyBodyWithUsername)
        Group {
            if aligned {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: ThreadReplyBodyLayout.avatarSpacing) {
                        postAvatar(post)
                        postAuthorRow(post, floor: floor)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        postBody(post, floor: floor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, ThreadReplyBodyLayout.authorToBodySpacing)
                        postSubPostPreview(post, floor: floor)
                            .padding(.top, ThreadReplyBodyLayout.sectionSpacing)
                        postMetadata(post, floor: floor)
                            .padding(.top, ThreadReplyBodyLayout.sectionSpacing)
                    }
                    .padding(.leading, ThreadReplyBodyLayout.authorColumnInset)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        postAvatar(post)
                        postAuthorRow(post, floor: floor)
                    }
                    if floor == 1, !immersive, let topicVideo,
                       !TiebaVideoDescriptor.hasInlineVideo(in: post.content, fallback: topicVideo) {
                        NativeVideoCard(video: topicVideo)
                    }
                    postBody(post, floor: floor)
                    postSubPostPreview(post, floor: floor)
                    postMetadata(post, floor: floor)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, ThreadReplyBodyLayout.cardVerticalPadding)
        .contentShape(Rectangle())
        .onTapGesture {
            if floor > 1 { openRoute(floorRoute(post, floor: floor)) }
        }
        // 楼层长按菜单（对齐 Android LongClickMenu：复制/回复/收藏到此楼/举报/删除）
        .contextMenu { floorMenuItems(post, floor: floor) }
    }

    private func postAvatar(_ post: Tieba_Post) -> some View {
        TiebaRouteLink(value: AppRoute.user(uid: post.authorID != 0 ? post.authorID : post.author.id)) {
            AvatarView(url: post.authorAvatarURL, size: 36)
        }
        .buttonStyle(.plain)
    }

    private func postAuthorRow(_ post: Tieba_Post, floor: Int) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Text(post.displayAuthorName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
                ForEach(authorBadges(for: post, floor: floor), id: \.self) { badge in
                    ThreadAuthorBadgeView(badge: badge)
                }
                if post.author.levelID > 0 {
                    let levelName = post.author.levelName.trimmingCharacters(in: .whitespacesAndNewlines)
                    Text(levelName.isEmpty ? "Lv.\(post.author.levelID)" : "Lv.\(post.author.levelID) \(levelName)")
                        .font(.caption2.weight(.medium))
                        .lineLimit(1).truncationMode(.tail)
                        .foregroundStyle(ThreadLevelBadgeStyle.foreground(for: Int(post.author.levelID)))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(ThreadLevelBadgeStyle.background(for: Int(post.author.levelID)), in: Capsule())
                        .accessibilityLabel(post.author.levelName.isEmpty ? "贴吧等级 \(post.author.levelID)级" : post.author.levelName)
                        .layoutPriority(-1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if floor > 1 {
                LikeButton(threadId: threadID, postId: Int64(bitPattern: post.id),
                           isLiked: post.agree.hasAgree_p == 1, count: post.agree.agreeNum,
                           floating: true)
                    .font(.subheadline)
            }
        }
    }

    /// 首楼作者恒为楼主（服务端偶尔只给 `author_id`），其余楼层按用户 ID 与吧务字段判断。
    private func authorBadges(for post: Tieba_Post, floor: Int) -> [ThreadAuthorBadge] {
        if floor == 1 {
            var badges: [ThreadAuthorBadge] = [.threadAuthor]
            if let role = ThreadAuthorBadge.forumRole(of: post.author) { badges.append(role) }
            return badges
        }
        return ThreadAuthorBadge.resolve(author: post.author, threadAuthorID: threadAuthorID,
                                        authorID: post.authorID)
    }

    private func postBody(_ post: Tieba_Post, floor: Int) -> some View {
        // 图片点击进查看器：手势挂在每张图片自身，避免整层 overlay 拦截文字点击。
        PbContentView(contents: post.content, hideImages: immersive,
                      onImageTap: { urls, index in
                          guard !immersive else { return }
                          photoTransition.begin(at: PhotoSourceID(postID: post.id, index: index))
                          openPhoto(urls, index)
                      }, photoPostID: post.id, photoTransition: photoTransition,
                      videoFallback: floor == 1 ? topicVideo : nil)
    }

    @ViewBuilder
    private func postSubPostPreview(_ post: Tieba_Post, floor: Int) -> some View {
        if !immersive {
            let subs = post.subPostList.subPostList.map { sub in
                (sub, blocker.visibility(for: sub, hideBlocked: prefs.hideBlockedContent))
            }.filter { $0.1 != .hidden }.prefix(3)
            if !subs.isEmpty {
                VStack(alignment: .leading,
                       spacing: ThreadReplyBodyLayout.subReplySpacing) {
                    ForEach(Array(subs.enumerated()), id: \.offset) { _, entry in
                        let (sub, visibility) = entry
                        if visibility == .blocked {
                            BlockedContentRow()
                        } else {
                            TiebaRouteLink(value: floorRoute(post, floor: floor)) {
                                EmoticonText(text: sub.content.previewText,
                                             font: .system(size: 13 * activeFontScale),
                                             pointSize: 13 * activeFontScale,
                                             color: .primary, lineLimit: 2,
                                             prefix: sub.displayAuthorName,
                                             prefixBadges: ThreadAuthorBadge.resolve(
                                                 author: sub.author, threadAuthorID: threadAuthorID,
                                                 authorID: sub.authorID),
                                             prefixSeparator: "：",
                                             parseHTML: false)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if post.subPostNumber > 3 {
                        TiebaRouteLink(value: floorRoute(post, floor: floor)) {
                            Label("查看全部 \(post.subPostNumber) 条回复", systemImage: "chevron.right")
                                .font(.footnote.weight(.medium)).foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(ThreadReplyBodyLayout.subReplyPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func postMetadata(_ post: Tieba_Post, floor: Int) -> some View {
        HStack(spacing: 8) {
            Text(floor > 0 ? "\(floor)楼" : "回复")
            if post.time > 0 { Text(formattedTime(fromUnixSeconds: Int64(post.time))) }
            if !post.author.ipAddress.isEmpty { Text("IP \(post.author.ipAddress)") }
            Spacer(minLength: 8)
            Menu {
                floorMenuItems(post, floor: floor)
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 40, height: 32)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(floor > 0 ? "\(floor)楼更多操作" : "回复更多操作")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    /// 楼层菜单项（Menu 与 contextMenu 共用）
    @ViewBuilder
    private func floorMenuItems(_ post: Tieba_Post, floor: Int) -> some View {
        Button {
            UIPasteboard.general.string = post.content.map(\.text).joined()
            toast = "已复制楼层内容"
        } label: {
            Label("复制内容", systemImage: "doc.on.doc")
        }
        Button {
            replyToFloor = post
            showReply = true
        } label: {
            Label("回复", systemImage: "arrowshape.turn.up.left")
        }
        Button {
            Task { await storeFloor(post) }
        } label: {
            Label("收藏到此楼", systemImage: "star")
        }
        Button {
            Task { await report(post) }
        } label: {
            Label("举报", systemImage: "exclamationmark.bubble")
        }
        if isMyPost(post) {
            Button(role: .destructive) {
                Task { await deletePost(post) }
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    /// 收藏到此楼（Android addStore with pid）
    private func storeFloor(_ post: Tieba_Post) async {
        guard appState.isLoggedIn else { toast = "请先登录"; return }
        if AppPreferences.shared.safeMode { toast = "安全模式已开启，写操作被拦截"; return }
        do {
            try await TiebaWriteEndpoints.addStore(threadId: threadID,
                                                   postId: Int64(bitPattern: post.id))
            toast = post.floor > 0 ? "已收藏到 \(Int(post.floor))楼" : "已收藏到此楼"
        } catch {
            toast = error.localizedDescription
        }
    }
}

// MARK: - 楼中楼详情页

struct FloorDetailReplyTarget: Identifiable, Hashable {
    var id: String { "\(postId)-\(subPostId)-\(hint)" }
    let postId: Int64
    let subPostId: Int64
    let hint: String

    static func host(postId: Int64, authorName: String) -> Self {
        Self(postId: postId, subPostId: 0, hint: "回复 @\(authorName)")
    }

    static func subPost(postId: Int64, subPostId: Int64, authorName: String) -> Self {
        Self(postId: postId, subPostId: subPostId, hint: "回复 @\(authorName)")
    }
}

/// 楼中楼（对应 Android `SubPostsPage`）：V22 通道 `/c/f/pb/floor`
@MainActor
struct FloorDetailPage: View {
    let threadId: Int64
    let postId: Int64
    var forumId: Int64 = 0
    var forumName: String = ""
    let title: String

    @State private var subPosts: [Tieba_SubPostList] = []
    @State private var hostPost: Tieba_Post?
    /// 楼主 ID（来自楼中楼响应的 thread），用于楼主徽章判定
    @State private var threadAuthorID: Int64 = 0
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var page = 1
    @State private var hasMore = false
    @State private var isLoadingMore = false
    @State private var requestGeneration = RequestGeneration()
    @State private var paginationFailed = false
    @State private var replyTarget: FloorDetailReplyTarget?
    @State private var showSubReport = false
    @State private var subReportURL: URL?
    /// 楼中楼图片查看器（对齐 Android 楼中楼看图）
    @State private var photoPresentation: PhotoPresentation?
    @State private var photoTransition = PhotoTransitionState()
    @Environment(AppState.self) private var appState
    @ObservedObject private var blocker = BlockManager.shared
    @Bindable private var prefs = AppPreferences.shared

    var body: some View {
        ZStack {
            if isLoading && subPosts.isEmpty {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = errorText, subPosts.isEmpty {
                UnavailableView(title: "加载失败", systemImage: "wifi.exclamationmark", description: err,
                                retry: { Task { await reload() } })
            } else {
                List {
                    if errorText != nil {
                        Button("刷新失败，重试") { Task { await reload() } }
                    }
                    if let hostPost {
                        Section("原帖") {
                            switch blocker.visibility(
                                authorID: hostPost.authorID != 0 ? hostPost.authorID : hostPost.author.id,
                                authorName: hostPost.author.name.isEmpty ? hostPost.author.nameShow : hostPost.author.name,
                                comment: hostPost.floor > 1 ? hostPost.content.map(\.text).joined() : nil,
                                hideBlocked: prefs.hideBlockedContent) {
                            case .blocked: BlockedContentRow()
                            case .hidden: EmptyView()
                            case .visible:
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    TiebaRouteLink(value: AppRoute.user(uid: hostPost.authorID != 0
                                                                       ? hostPost.authorID : hostPost.author.id)) {
                                        AvatarView(url: hostPost.authorAvatarURL, size: 28)
                                    }
                                    .buttonStyle(.plain)
                                    Text(hostPost.displayAuthorName)
                                        .font(.body.weight(.medium))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    ForEach(ThreadAuthorBadge.resolve(author: hostPost.author,
                                                                     threadAuthorID: threadAuthorID,
                                                                     authorID: hostPost.authorID),
                                            id: \.self) { badge in
                                        ThreadAuthorBadgeView(badge: badge)
                                    }
                                    Spacer()
                                    Text("\(hostPost.floor)楼").font(.caption2).foregroundStyle(.secondary)
                                    Menu {
                                        hostPostMenuItems(hostPost)
                                    } label: {
                                        Image(systemName: "ellipsis")
                                            .font(.caption)
                                            .frame(width: 44, height: 36)
                                            .contentShape(Rectangle())
                                    }
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel("原帖更多操作")
                                }
                                PbContentView(contents: hostPost.content, fontSize: .body,
                                              onImageTap: { items, index in
                                                  photoTransition.begin(at: PhotoSourceID(postID: hostPost.id, index: index))
                                                  openPhoto(items, index)
                                              }, photoPostID: hostPost.id,
                                              photoTransition: photoTransition)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 4)
                            .adaptiveReadingWidth()
                            .background {
                                Button {
                                    replyTarget = .host(postId: postId,
                                                        authorName: hostPost.displayAuthorName)
                                } label: {
                                    Color.clear.contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityHidden(true)
                            }
                            }
                        }
                    }
                    Section("评论 \(subPosts.count)") {
                        ForEach(subPosts, id: \.id) { sub in
                            switch blocker.visibility(for: sub, hideBlocked: prefs.hideBlockedContent) {
                            case .visible:
                            subPostRow(sub)
                            case .blocked: BlockedContentRow()
                            case .hidden: EmptyView()
                            }
                        }
                        if !isLoading, hasMore {
                            if paginationFailed {
                                Button("加载下一页失败，重试") { Task { await loadMore() } }
                                    .disabled(isLoadingMore)
                            } else {
                                ProgressView().frame(maxWidth: .infinity).padding(8)
                                    .task(id: page) { await loadMore() }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .floatingScrollEdge([.top, .bottom])
                .refreshable { await reload() }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            guard appState.isLoggedIn else { return }
                            replyTarget = .host(postId: postId,
                                                authorName: hostPost?.displayAuthorName ?? "")
                        } label: {
                            Image(systemName: "square.and.pencil")
                                .foregroundStyle(.primary)
                        }
                        .tint(.primary)
                        .accessibilityLabel("回复本楼")
                    }
                }
                .sheet(item: $replyTarget) { target in
                    ReplyRiskGate(threadID: threadId, postID: target.postId) {
                        ReplySheet(threadId: threadId, forumId: forumId,
                                   forumName: forumNameOfHost,
                                   postId: target.postId,
                                   subPostId: target.subPostId,
                                   quoteHint: target.hint)
                    }
                }
            }
        }
        .navigationTitle(title)
        .photoViewer(presentation: $photoPresentation, transition: photoTransition)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSubReport) {
            if let subReportURL {
                NavigationStack { WebViewPage(url: subReportURL).tiebaNavigationDestinations() }
            }
        }
        .task { if subPosts.isEmpty { await reload() } }
    }

    /// 楼中楼回复走 addPost 时 kw 需要：用原帖所属吧名（hostPost 无吧名时留空由服务端补）
    private var forumNameOfHost: String { forumName }

    private func openPhoto(_ items: [PicViewItem], _ index: Int) {
        photoPresentation = PhotoPresentation(items: items, index: index,
                                             context: PicPageContext(forumId: forumId, forumName: forumName,
                                                                     threadId: threadId, seeLz: false, objType: "pb"))
    }

    private func subPostRow(_ sub: Tieba_SubPostList) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TiebaRouteLink(value: AppRoute.user(uid: sub.authorID != 0 ? sub.authorID : sub.author.id)) {
                    AvatarView(url: sub.authorAvatarURL, size: 34)
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text(sub.displayAuthorName).font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        ForEach(ThreadAuthorBadge.resolve(author: sub.author,
                                                         threadAuthorID: threadAuthorID,
                                                         authorID: sub.authorID),
                                id: \.self) { badge in
                            ThreadAuthorBadgeView(badge: badge)
                        }
                    }
                    Text(relativeTime(fromUnixSeconds: Int64(sub.time)))
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    subPostMenuItems(sub)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption)
                        .frame(width: 44, height: 36)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(.secondary)
                .accessibilityLabel("评论更多操作")
            }
            PbContentView(contents: sub.content, fontSize: .body,
                          onImageTap: { items, index in
                              photoTransition.begin(at: PhotoSourceID(postID: sub.id, index: index))
                              openPhoto(items, index)
                          }, photoPostID: sub.id, photoTransition: photoTransition)
            .padding(.leading, prefs.alignReplyBodyWithUsername ? 42 : 0)
            HStack(spacing: 12) {
                // 楼中楼点赞（对齐 Android SubPostItem 点赞可点）
                LikeButton(threadId: threadId, postId: Int64(bitPattern: sub.id),
                           isLiked: sub.agree.hasAgree_p == 1,
                           count: sub.agree.agreeNum)
            }
            .padding(.leading, prefs.alignReplyBodyWithUsername ? 42 : 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .adaptiveReadingWidth()
        .background {
            Button {
                replyTarget = .subPost(postId: postId,
                                       subPostId: Int64(bitPattern: sub.id),
                                       authorName: sub.displayAuthorName)
            } label: {
                Color.clear.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        // 楼中楼长按菜单（对齐 Android SubPostItem LongClickMenu：复制/回复/举报/删除）
        .contextMenu { subPostMenuItems(sub) }
    }

    @ViewBuilder
    private func hostPostMenuItems(_ post: Tieba_Post) -> some View {
        Button {
            UIPasteboard.general.string = post.content.map(\.text).joined()
        } label: {
            Label("复制内容", systemImage: "doc.on.doc")
        }
        Button {
            replyTarget = .host(postId: postId, authorName: post.displayAuthorName)
        } label: {
            Label("回复", systemImage: "arrowshape.turn.up.left")
        }
        Button {
            Task { await reportPost(Int64(bitPattern: post.id)) }
        } label: {
            Label("举报", systemImage: "exclamationmark.bubble")
        }
    }

    @ViewBuilder
    private func subPostMenuItems(_ sub: Tieba_SubPostList) -> some View {
        Button {
            UIPasteboard.general.string = sub.content.map(\.text).joined()
        } label: {
            Label("复制内容", systemImage: "doc.on.doc")
        }
        Button {
            replyTarget = .subPost(postId: postId,
                                   subPostId: Int64(bitPattern: sub.id),
                                   authorName: sub.displayAuthorName)
        } label: {
            Label("回复", systemImage: "arrowshape.turn.up.left")
        }
        Button {
            Task { await reportPost(Int64(bitPattern: sub.id)) }
        } label: {
            Label("举报", systemImage: "exclamationmark.bubble")
        }
        Button(role: .destructive) {
            Task { await deleteSub(sub) }
        } label: {
            Label("删除", systemImage: "trash")
        }
    }

    /// 原帖和楼中楼共用 checkjubao。
    private func reportPost(_ id: Int64) async {
        guard appState.isLoggedIn else { return }
        do {
            let url = try await TiebaWriteEndpoints.checkReport(postId: "\(id)")
            if !url.isEmpty, let u = URL(string: url) {
                subReportURL = u
                showSubReport = true
            }
        } catch { }
    }

    /// 删除楼中楼（层主或楼主）
    private func deleteSub(_ sub: Tieba_SubPostList) async {
        guard appState.isLoggedIn, let account = appState.account else { return }
        if AppPreferences.shared.safeMode { return }
        do {
            try await TiebaWriteEndpoints.delPost(
                forumId: forumId, forumName: forumName,
                threadId: threadId, postId: bitPatternCompat(sub.id),
                tbs: account.tbs, delMyPost: isMySub(sub))
            subPosts.removeAll { $0.id == sub.id }
        } catch { }
    }

    private func isMySub(_ sub: Tieba_SubPostList) -> Bool {
        guard let uidStr = appState.account?.uid, let uid = Int64(uidStr) else { return false }
        return (sub.authorID != 0 ? sub.authorID : sub.author.id) == uid
    }

    /// SubPostList.id 是 UInt64 → Int64（位模式保持）
    private func bitPatternCompat(_ v: UInt64) -> Int64 {
        Int64(bitPattern: v)
    }

    private func reload() async {
        guard !Task.isCancelled else { return }
        let generation = requestGeneration.begin()
        isLoading = true
        isLoadingMore = false
        paginationFailed = false
        errorText = nil
        defer { if requestGeneration.isCurrent(generation) { isLoading = false } }
        do {
            let data = try await TiebaEndpoints.pbFloor(
                client: .shared, threadId: threadId, postId: postId,
                page: 1, forumId: forumId)
            guard !Task.isCancelled, requestGeneration.isCurrent(generation) else { return }
            hostPost = data.hasPost ? data.post : nil
            if data.hasThread {
                threadAuthorID = data.thread.author.id != 0 ? data.thread.author.id : data.thread.authorID
            }
            subPosts = uniqueItems(data.subpostList, existingIDs: [], id: \.id)
            page = 1
            hasMore = data.hasPage && data.page.hasMore_p != 0
            errorText = nil
        } catch {
            guard !Task.isCancelled, requestGeneration.isCurrent(generation) else { return }
            errorText = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard !Task.isCancelled, !isLoading, !isLoadingMore, hasMore else { return }
        let generation = requestGeneration.begin()
        isLoadingMore = true
        defer { if requestGeneration.isCurrent(generation) { isLoadingMore = false } }
        do {
            let next = page + 1
            let data = try await TiebaEndpoints.pbFloor(
                client: .shared, threadId: threadId, postId: postId,
                page: next, forumId: forumId)
            guard !Task.isCancelled, requestGeneration.isCurrent(generation) else { return }
            subPosts += uniqueItems(data.subpostList, existingIDs: Set(subPosts.map(\.id)), id: \.id)
            page = next
            hasMore = data.hasPage && data.page.hasMore_p != 0
            paginationFailed = false
        } catch {
            guard !Task.isCancelled, requestGeneration.isCurrent(generation) else { return }
            paginationFailed = true
        }
    }
}

// MARK: - 回复面板

/// 回复/发帖面板（对应 Android `ReplyPage`）：
/// 走 proto `/c/c/post/add?cmd=309731`（V12_POST 通道）。
/// 含草稿自动保存（500ms 防抖对齐 Android）、表情面板（#(名字)）、小尾巴、安全模式拦截。
@MainActor
struct ReplySheet: View {
    let threadId: Int64
    let forumId: Int64
    let forumName: String
    /// 回复目标楼层（0=直接回复主题）
    var postId: Int64 = 0
    var subPostId: Int64 = 0
    var replyUserId: Int64 = 0
    var quoteHint: String = ""
    /// 发新主题贴的标题（threadId==0 时使用）
    var threadTitle: String = ""
    /// 发送成功回调（调用方据此刷新列表；取消关闭不触发）
    var onReplied: (() -> Void)? = nil

    @Environment(AppState.self) private var appState
    @Bindable private var prefs = AppPreferences.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var editorFocused: Bool
    @State private var text = ""
    @State private var title = ""
    @State private var showEmoticon = false
    @State private var busy = false
    @State private var errorText: String?
    @State private var draftSaveTask: Task<Void, Never>?
    @State private var pickedImages: [PhotosPickerItem] = []
    @State private var sendOriginal = false
    @State private var uploadLabel: String?

    private var draftKey: String {
        DraftStore.hashKey(threadId: threadId, postId: postId, subPostId: subPostId)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Form {
                    if threadId == 0 {
                        // Android 发主题帖：标题限 31 字（ReplyPage.kt 标题输入）
                        Section("标题") {
                            TextField("输入标题（最多 31 字）", text: $title)
                                .onChange(of: title) { _, newValue in
                                    if newValue.count > 31 {
                                        title = String(newValue.prefix(31))
                                    }
                                }
                        }
                    }
                    Section {
                        TextEditor(text: $text)
                            .font(.body)
                            .lineSpacing(5)
                            .frame(minHeight: 180)
                            .focused($editorFocused)
                            .disabled(busy)
                            .onChange(of: text) { _, newValue in
                                scheduleDraftSave(newValue)
                            }
                    } header: {
                        Text(quoteHint.isEmpty
                             ? (threadId == 0 ? "发新主题贴" : "回复")
                             : quoteHint)
                    } footer: {
                        if !prefs.littleTail.isEmpty {
                            Text("将附加小尾巴：\(prefs.littleTail)")
                        }
                    }
                    if !pickedImages.isEmpty {
                        Section("图片") {
                            ForEach(pickedImages.indices, id: \.self) { index in
                                HStack {
                                    Label("图片 \(index + 1)", systemImage: "photo")
                                    Spacer()
                                    Button(role: .destructive) {
                                        pickedImages.remove(at: index)
                                    } label: {
                                        Image(systemName: "xmark.circle")
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("移除图片 \(index + 1)")
                                }
                            }
                            Toggle("发送原图", isOn: $sendOriginal)
                        }
                        .disabled(busy)
                    }
                    Section {
                        Button {
                            Task { await submit() }
                        } label: {
                            if busy {
                                ProgressView(uploadLabel ?? "发送中…").frame(maxWidth: .infinity)
                            } else {
                                Text("发送").frame(maxWidth: .infinity).bold()
                            }
                        }
                        .disabled((text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pickedImages.isEmpty) || busy)
                    }
                    if let errorText {
                        Section {
                            Text(errorText).font(.footnote).foregroundStyle(.red)
                        }
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                if showEmoticon {
                    EmoticonPanel { code in
                        text += code
                    }
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .disabled(busy)
            .navigationTitle(threadId == 0 ? "发帖" : "回复")
            .tiebaNavigationDestinations()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消", systemImage: "xmark") {
                        draftSaveTask?.cancel()
                        DraftStore.save(draftKey, text)
                        dismiss()
                    }
                    .foregroundStyle(.primary)
                    .tint(.primary)
                    .disabled(busy)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    PhotosPicker(selection: $pickedImages, maxSelectionCount: 9,
                                 selectionBehavior: .ordered, matching: .images,
                                 preferredItemEncoding: .current) {
                        Image(systemName: "photo")
                            .foregroundStyle(.primary)
                    }
                    .tint(.primary)
                    .accessibilityLabel("选择图片")
                    .disabled(busy || prefs.safeMode || !appState.isLoggedIn)
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                            showEmoticon.toggle()
                            editorFocused = !showEmoticon
                        }
                    } label: {
                        Image(systemName: showEmoticon ? "keyboard" : "face.smiling")
                            .foregroundStyle(.primary)
                    }
                    .tint(.primary)
                    .disabled(busy)
                }
            }
            .interactiveDismissDisabled(busy || !pickedImages.isEmpty)
            .onAppear {
                // 恢复草稿（对应 Android LaunchedEffect getDraft）
                if let draft = DraftStore.get(draftKey), !draft.isEmpty {
                    text = draft
                }
                editorFocused = true
            }
            .onDisappear {
                draftSaveTask?.cancel()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    /// 草稿防抖保存（对齐 Android curTextFlow.sample(500)）
    private func scheduleDraftSave(_ content: String) {
        draftSaveTask?.cancel()
        draftSaveTask = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            DraftStore.save(draftKey, content)
        }
    }

    private func submit() async {
        guard !busy else { return }
        guard appState.isLoggedIn, let account = appState.account else {
            errorText = "请先登录后再回复"
            return
        }
        // 安全模式拦截（对应 Android SafeModeInterceptor：写操作全部阻止）
        if prefs.safeMode {
            errorText = "安全模式已开启：为保护账号，客户端处于只读状态。可在设置中关闭安全模式。"
            return
        }
        busy = true
        errorText = nil
        defer {
            uploadLabel = nil
            busy = false
        }
        do {
            var content = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let images = pickedImages
            let original = sendOriginal
            let watermark = prefs.watermarkType
            var codes: [String] = []
            for (index, item) in images.enumerated() {
                uploadLabel = "上传图片 \(index + 1)/\(images.count)"
                guard let bytes = try await item.loadTransferable(type: Data.self) else {
                    throw TiebaAPIError.apiError(code: -1, message: "图片 \(index + 1) 读取失败")
                }
                let picture = try await Task.detached(priority: .userInitiated) {
                    try Self.prepareImage(bytes, original: original)
                }.value
                guard appState.account?.uid == account.uid, !prefs.safeMode else { throw TiebaAPIError.notLoggedIn }
                let result = try await ImageUploader.upload(
                    imageData: picture.data, width: picture.width, height: picture.height,
                    original: original, forumName: forumName, watermark: watermark, account: account)
                codes.append(result.contentCode)
            }
            content = ([content] + codes).filter { !$0.isEmpty }.joined(separator: "\n")
            guard !content.isEmpty, appState.account?.uid == account.uid, !prefs.safeMode else { return }
            uploadLabel = nil
            // 小尾巴（Android little_tail：自由文本附加）
            if !prefs.littleTail.isEmpty, !content.contains(prefs.littleTail) {
                content += "\n\(prefs.littleTail)"
            }
            if threadId == 0 {
                // 发新主题贴（JSON `/c/c/thread/add`，MINI 通道）
                let finalTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                _ = try await TiebaWriteEndpoints.addThread(
                    content: content, forumId: "\(forumId)", forumName: forumName,
                    title: finalTitle, isHide: 1, isTitle: finalTitle.isEmpty ? 1 : 0)
            } else {
                _ = try await TiebaExtraEndpoints.addPost(
                    client: .shared,
                    content: content,
                    forumId: "\(forumId)",
                    forumName: forumName,
                    threadId: "\(threadId)",
                    tbs: account.tbs,
                    nameShow: account.name,
                    postId: postId != 0 ? "\(postId)" : nil,
                    subPostId: subPostId != 0 ? "\(subPostId)" : nil,
                    replyUserId: replyUserId != 0 ? "\(replyUserId)" : nil)
            }
            draftSaveTask?.cancel()
            DraftStore.delete(draftKey)
            onReplied?()
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }

    private nonisolated static func prepareImage(_ data: Data, original: Bool) throws -> (data: Data, width: Int, height: Int) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, height > 0 else {
            throw TiebaAPIError.apiError(code: -1, message: "无法识别图片尺寸")
        }
        let limit = ImageUploader.sizeLimit(original: original)
        if original, data.count <= limit { return (data, width, height) }
        let maximum = max(width, height)
        // 限制解码像素，逐张处理，避免多张超大照片挤占内存。
        for maxPixels in [min(maximum, 2560), min(maximum, 1080)] {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            ]
            if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
               let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.95), jpeg.count <= limit {
                return (jpeg, image.width, image.height)
            }
        }
        throw TiebaAPIError.apiError(code: -1, message: "图片压缩失败或超过上传限制")
    }
}

// MARK: - 点赞按钮

/// 点赞按钮：调用 MINI 通道 `/c/c/agree/opAgree`（需登录）
@MainActor
private struct ThreadReplySurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            if reduceTransparency {
                content
                    .background(Capsule().fill(Color(.systemBackground)))
                    .overlay {
                        Capsule().strokeBorder(.primary.opacity(0.22), lineWidth: 0.5)
                            .allowsHitTesting(false)
                    }
            } else {
                content.glassEffect(.regular.interactive(), in: .capsule)
            }
        } else {
            content
            .background {
                if reduceTransparency {
                    Capsule().fill(Color(.systemBackground))
                } else {
                    Capsule().fill(.ultraThinMaterial)
                }
            }
            .overlay {
                Capsule().strokeBorder(.primary.opacity(0.16), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
        }
    }
}

@MainActor
struct LikeButton: View {
    let threadId: Int64
    let postId: Int64
    var isLiked: Bool
    var count: Int64
    let floating: Bool
    let toolbar: Bool

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var liked: Bool
    @State private var num: Int64
    @State private var busy = false
    @State private var alertText: String?

    init(threadId: Int64, postId: Int64, isLiked: Bool, count: Int64, floating: Bool = false, toolbar: Bool = false) {
        self.threadId = threadId
        self.postId = postId
        self.isLiked = isLiked
        self.count = count
        self.floating = floating
        self.toolbar = toolbar
        _liked = State(initialValue: isLiked)
        _num = State(initialValue: count)
    }

    var body: some View {
        Button {
            Task { await toggle() }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                Text(shortNum(num)).monospacedDigit()
            }
                .font(toolbar || floating ? .subheadline : .caption)
                .foregroundStyle(liked ? Color.accentColor : (toolbar ? .primary : .secondary))
                .contentTransition(.numericText())
                .frame(minWidth: toolbar ? 60 : (floating ? 58 : nil),
                       minHeight: toolbar || floating ? 44 : nil)
                .contentShape(Rectangle())
        }
        .disabled(busy)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: liked)
        .onChange(of: isLiked) { _, value in if !busy { liked = value } }
        .onChange(of: count) { _, value in if !busy { num = value } }
        .alert("提示", isPresented: Binding(get: { alertText != nil },
                                          set: { if !$0 { alertText = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertText ?? "")
        }
    }

    private func toggle() async {
        guard !busy else { return }
        guard appState.isLoggedIn else {
            alertText = "请先登录后再点赞"
            return
        }
        guard threadId > 0, postId > 0 else { return }
        busy = true
        defer { busy = false }
        let target = !liked
        do {
            try await TiebaWriteEndpoints.agree(threadId: threadId, postId: postId,
                                                opType: target ? 0 : 1)
            liked = target
            num += target ? 1 : -1
            if num < 0 { num = 0 }
        } catch {
            alertText = error.localizedDescription
        }
    }
}
