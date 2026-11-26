import SwiftUI
import UIKit

/// 网络图片：Kingfisher（成熟库，ios/ThirdParty/Kingfisher 浅克隆编入主 target）。
/// 保留原 API（url/contentMode），全部调用点零改动；
/// 失败态可见且可点击重试；自动重试一次（DelayRetryStrategy）。
struct RemoteImage: View {
    let url: URL?
    // Kingfisher 同模块自带 ContentMode（none/aspectFit/aspectFill）会遮蔽 SwiftUI 的，
    // 显式限定 SwiftUI.ContentMode 保持调用点 .fill/.fit 语义不变
    var contentMode: SwiftUI.ContentMode = .fill
    var allowsRetry = true

    /// 手动重试计数（点按后强制重新发起）
    @State private var attempt = 0
    var body: some View {
        GeometryReader { geo in
            if let url,
               let source = url.isFileURL ? url : tiebaImageURL(url.absoluteString) {
                KFImage(source)
                    .placeholder {
                        CommunityDesign.subtleFill
                    }
                    .onFailure { _ in failed = true }
                    .retry(DelayRetryStrategy(maxRetryCount: 1, retryInterval: .seconds(1)))
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .id(attempt)
                    .onChange(of: source) { _, _ in failed = false }
                    .overlay {
                        if failed {
                            if allowsRetry {
                                Button {
                                    failed = false
                                    attempt += 1
                                } label: {
                                    failureIndicator
                                }
                                .buttonStyle(.plain)
                            } else {
                                failureIndicator
                            }
                        }
                    }
            } else {
                CommunityDesign.subtleFill
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }

    @State private var failed = false

    private var failureIndicator: some View {
        VStack(spacing: 4) {
            Image(systemName: allowsRetry ? "arrow.clockwise" : "photo")
                .font(.system(size: 18, weight: .medium))
            Text(allowsRetry ? "点击重试" : "加载失败").font(.caption2)
        }
        .foregroundStyle(.secondary)
        .contentShape(Rectangle())
    }

}

/// 圆形头像
struct AvatarView: View {
    let url: URL?
    var size: CGFloat = 36
    var allowsRetry = true

    var body: some View {
        RemoteImage(url: url, allowsRetry: allowsRetry)
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(CommunityDesign.separator.opacity(0.25), lineWidth: 0.5))
    }
}

struct FeedNavigationContext {
    var currentForumName: String? = nil

    func threadRoute(for thread: Tieba_ThreadInfo) -> AppRoute {
        .thread(id: thread.tid, title: thread.title, forumId: thread.forumID)
    }

    func forumRoute(for thread: Tieba_ThreadInfo) -> AppRoute? {
        guard currentForumName == nil, !thread.forumName.isEmpty else { return nil }
        return .forum(thread.forumName)
    }
}

/// 帖子卡片：三段式（header / content / action），对应 Android FeedCard
struct FeedCard: View {
    let thread: Tieba_ThreadInfo
    var currentForumName: String? = nil
    /// 推荐流提供的后端不感兴趣理由。
    var dislikeReasons: [Tieba_DislikeReason] = []
    var onDislike: (() -> Void)?
    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dislikeClickTime: Int64 = 0

    var body: some View {
        let urls = mediaURLs(mode: prefs.imageLoadMode)
        let videoThumbnail = thread.videoThumbnailURL
        let showsCover = !prefs.hideMedia && prefs.imageLoadMode != 2 && (!urls.isEmpty || videoThumbnail != nil)
        let summary = TiebaTextParser.feedSummary(thread.richAbstract.previewText, showingMedia: showsCover)
        VStack(alignment: .leading, spacing: 12) {
            header
            NavigationLink(value: navigationContext.threadRoute(for: thread)) {
                VStack(alignment: .leading, spacing: 12) {
                    content(summary: summary)
                    if showsCover { coverImage(urls: urls, videoThumbnail: videoThumbnail) }
                    actionBar
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, CommunityDesign.horizontalInset)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CommunityDesign.readingBackground)
        .contentShape(Rectangle())
    }

    private var header: some View {
        HStack(spacing: 8) {
            NavigationLink(value: AppRoute.user(uid: thread.authorID != 0 ? thread.authorID : thread.author.id)) {
                AvatarView(url: thread.authorAvatarURL, size: 36, allowsRetry: false)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(displayAuthorName)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    if !thread.forumName.isEmpty {
                        if let route = navigationContext.forumRoute(for: thread) {
                            NavigationLink(value: route) {
                                CommunityBadge(title: thread.forumName)
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)
                        } else {
                            CommunityBadge(title: thread.forumName)
                                .lineLimit(1)
                        }
                    }
                    Text(thread.relativeTime)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Menu {
                Section("屏蔽") {
                    if !thread.forumName.isEmpty {
                        Button {
                            _ = BlockManager.shared.addForum(name: thread.forumName)
                        } label: {
                            Label("屏蔽「\(thread.forumName)吧」", systemImage: "eye.slash")
                        }
                    }
                    if authorID != 0 || !authorName.isEmpty {
                        Button {
                            _ = BlockManager.shared.addUser(category: BlockManager.categoryBlackList,
                                                            username: authorName, uid: String(authorID))
                        } label: {
                            Label("屏蔽作者「\(displayAuthorName)」", systemImage: "person.slash")
                        }
                    }
                }
                if !dislikeReasons.isEmpty {
                    Section("不感兴趣") {
                        ForEach(dislikeReasons, id: \.dislikeID) { reason in
                            Button {
                                Task { await submitDislike(reason) }
                            } label: {
                                Label(reason.dislikeReason.isEmpty ? "不感兴趣" : reason.dislikeReason,
                                      systemImage: "hand.thumbsdown")
                            }
                        }
                    }
                }
                Section {
                    Button {
                        UIPasteboard.general.string = threadURL.absoluteString
                    } label: {
                        Label("复制链接", systemImage: "link")
                    }
                    ShareLink(item: threadURL) {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
            }
            .tint(.secondary)
            .accessibilityLabel("帖子操作")
        }
    }

    private var navigationContext: FeedNavigationContext {
        FeedNavigationContext(currentForumName: currentForumName)
    }

    private var authorID: Int64 { thread.authorID != 0 ? thread.authorID : thread.author.id }
    private var authorName: String { thread.author.name.isEmpty ? thread.author.nameShow : thread.author.name }
    private var threadURL: URL { URL(string: "https://tieba.baidu.com/p/\(thread.tid)")! }

    private var displayAuthorName: String {
        let name = displayAccountName(username: thread.author.name.trimmingCharacters(in: .whitespacesAndNewlines),
                                      nickname: thread.author.nameShow.trimmingCharacters(in: .whitespacesAndNewlines),
                                      showBoth: prefs.showBothUsernameAndNickname)
        return name.isEmpty ? (authorID != 0 ? "用户 \(authorID)" : "贴吧用户") : name
    }

    private func mediaURLs(mode: Int) -> [URL] {
        guard mode != 2 else { return [] }
        return thread.media.prefix(3).compactMap { media in
            let candidates = mode == 1
                ? [media.originPic, media.bigPic, media.srcPic]
                : [media.bigPic, media.srcPic, media.originPic]
            return candidates.lazy.compactMap(tiebaImageURL).first
        }
    }

    /// 提交不感兴趣（/c/c/excellent/submitDislike）并由列表移除该卡
    private func submitDislike(_ reason: Tieba_DislikeReason) async {
        if dislikeClickTime == 0 { dislikeClickTime = Int64(Date().timeIntervalSince1970 * 1000) }
        do {
            try await TiebaWriteEndpoints.submitDislike(
                threadId: thread.tid, forumId: thread.forumID,
                reasons: [(id: reason.dislikeID, extra: reason.extra)],
                clickTime: dislikeClickTime)
            withAnimation(CommunityDesign.animation(reduceMotion: reduceMotion)) { onDislike?() }
        } catch {
            withAnimation(CommunityDesign.animation(reduceMotion: reduceMotion)) { onDislike?() }
        }
    }

    @ViewBuilder
    private func content(summary: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
                if thread.isTopThread || thread.isGood == 1 {
                    HStack(spacing: 6) {
                        if thread.isTopThread { CommunityBadge(title: "置顶", tint: .red) }
                        if thread.isGood == 1 { CommunityBadge(title: "精华", tint: .orange) }
                    }
                }
                if thread.isNoTitle != 1 && !thread.title.isEmpty {
                    EmoticonText(text: thread.title, font: .headline, pointSize: 17,
                                 lineLimit: 3, parseHTML: false)
                }
                if !summary.isEmpty {
                    // Android FeedCard：abstractText.emoticonString（内联表情）
                    EmoticonText(text: summary, font: .subheadline,
                                 pointSize: 15, color: .secondary, lineLimit: 3, parseHTML: false)
                }
                if thread.isPoll {
                    Label("投票", systemImage: "chart.bar")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if thread.videoInfo.thumbnailURL.isNotEmpty {
                    Label("视频", systemImage: "play.rectangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
        }
    }

    @ViewBuilder
    private func coverImage(urls: [URL], videoThumbnail: URL?) -> some View {
        // 夜间模式压暗缩略图（Android 同款黑色叠加；此前误用 .brightness(0.72)
        // ——SwiftUI brightness 正值是加亮，导致缩略图发白）
        let dim = colorScheme == .dark && prefs.imageDarkenWhenNightMode
        if urls.count > 1 {
            HStack(spacing: 6) {
                ForEach(Array(urls.prefix(3).enumerated()), id: \.offset) { _, url in
                    RemoteImage(url: url, allowsRetry: false)
                        .aspectRatio(1, contentMode: .fit)
                        .overlay(Color.black.opacity(dim ? 0.35 : 0))
                        .clipShape(RoundedRectangle(cornerRadius: CommunityDesign.imageRadius))
                }
            }
        } else if let first = urls.first {
            RemoteImage(url: first, contentMode: .fill, allowsRetry: false)
                .aspectRatio(1.6, contentMode: .fit)
                .frame(maxHeight: 220)
                .overlay(Color.black.opacity(dim ? 0.35 : 0))
                .clipShape(RoundedRectangle(cornerRadius: CommunityDesign.imageRadius))
        } else if let vThumb = videoThumbnail {
            RemoteImage(url: vThumb, contentMode: .fill, allowsRetry: false)
                .aspectRatio(16.0 / 9, contentMode: .fit)
                .frame(maxHeight: 220)
                .overlay(Color.black.opacity(dim ? 0.35 : 0))
                .clipShape(RoundedRectangle(cornerRadius: CommunityDesign.imageRadius))
                .overlay {
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                }
        }
    }

    private var actionBar: some View {
        HStack {
            Label(shortNum(thread.shareNum), systemImage: "arrowshape.turn.up.right")
                .frame(maxWidth: .infinity)
            Label(shortNum(Int64(thread.replyNum)), systemImage: "bubble.right")
                .frame(maxWidth: .infinity)
            Label(shortNum(Int64(thread.agreeNum)), systemImage: "hand.thumbsup")
                .frame(maxWidth: .infinity)
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .padding(.top, 4)
    }
}

/// 帖子列表（发现页/吧页/搜索结果共用）。
/// 行内跳转用 `NavigationLink(value:)`——必须依赖所在栈已注册的
/// `navigationDestination(for: AppRoute.self)`，**不要**在 push 页里自建
/// 未绑定的 NavigationPath（那会导致点击完全无效）。
struct ThreadListView: View {
    let threads: [Tieba_ThreadInfo]
    var currentForumName: String? = nil
    var isLoadingMore: Bool = false
    /// 是否在末尾展示"加载更多"（由外部 `onLoadMore` 驱动）
    var onLoadMore: (() async -> Void)?
    /// 不感兴趣：tid → 理由列表（推荐流传入，其他页缺省）
    var dislikeProvider: ((Int64) -> [Tieba_DislikeReason])?
    var onDislike: ((Tieba_ThreadInfo) -> Void)?
    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var blocker = BlockManager.shared

    private func isBlocked(_ thread: Tieba_ThreadInfo) -> Bool {
        blocker.shouldBlock(forumName: thread.forumName) ||
            blocker.shouldBlock(userId: thread.authorID != 0 ? thread.authorID : thread.author.id,
                                userName: thread.author.name.isEmpty ? thread.author.nameShow : thread.author.name)
    }

    private var visibleThreads: [Tieba_ThreadInfo] {
        threads.filter { thread in
            !(prefs.blockVideo && thread.isVideo) && !(prefs.hideBlockedContent && isBlocked(thread))
        }
    }

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(visibleThreads, id: \.tid) { t in
                if isBlocked(t) {
                    BlockedContentRow()
                } else {
                    FeedCard(thread: t,
                             currentForumName: currentForumName,
                             dislikeReasons: dislikeProvider?(t.tid) ?? [],
                             onDislike: onDislike != nil ? { onDislike?(t) } : nil)
                }
                CommunityDesign.separator.frame(height: 0.5)
            }
            if let onLoadMore {
                LoadMoreFooter(action: onLoadMore)
            }
        }
        .adaptiveReadingWidth()
    }
}

struct BlockedContentRow: View {
    var body: some View {
        Label("已屏蔽", systemImage: "nosign")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
    }
}

/// 底部"加载更多"：进入可视区域即触发一次加载
struct LoadMoreFooter: View {
    let action: () async -> Void

    var body: some View {
        HStack {
            Spacer()
            ProgressView()
            Text("加载中…").font(.footnote).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 16)
        .task {
            // A cancelled appearance can retry when the footer re-enters the hierarchy.
            // Request state in the owner prevents simultaneous pagination requests.
            await action()
        }
    }
}
