import SwiftUI

/// 网络图片：Kingfisher（成熟库，ios/ThirdParty/Kingfisher 浅克隆编入主 target）。
/// 保留原 API（url/contentMode），全部调用点零改动；
/// 失败态可见且可点击重试；自动重试一次（DelayRetryStrategy）。
struct RemoteImage: View {
    let url: URL?
    // Kingfisher 同模块自带 ContentMode（none/aspectFit/aspectFill）会遮蔽 SwiftUI 的，
    // 显式限定 SwiftUI.ContentMode 保持调用点 .fill/.fit 语义不变
    var contentMode: SwiftUI.ContentMode = .fill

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
                            VStack(spacing: 4) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 18, weight: .medium))
                                Text("点击重试").font(.caption2)
                            }
                            .foregroundStyle(.secondary)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                failed = false
                                attempt += 1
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

}

/// 圆形头像
struct AvatarView: View {
    let url: URL?
    var size: CGFloat = 36

    var body: some View {
        RemoteImage(url: url)
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(CommunityDesign.separator.opacity(0.25), lineWidth: 0.5))
    }
}

/// 帖子卡片：三段式（header / content / action），对应 Android FeedCard
struct FeedCard: View {
    let thread: Tieba_ThreadInfo
    /// 不感兴趣理由（推荐流有值时显示 ↓ 按钮，Android DislikeBtn 1:1）
    var dislikeReasons: [Tieba_DislikeReason] = []
    var onDislike: (() -> Void)?
    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dislikeClickTime: Int64 = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            NavigationLink(value: AppRoute.thread(id: thread.tid, title: thread.title, forumId: thread.forumID)) {
                VStack(alignment: .leading, spacing: 12) {
                    content
                    coverView
                    actionBar
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded {
                HistoryStore.record(type: 2, id: "\(thread.tid)",
                                    title: thread.title.isEmpty ? thread.abstractText : thread.title,
                                    subtitle: thread.forumName, avatar: thread.author.portrait)
            })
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
                AvatarView(url: thread.authorAvatarURL, size: 36)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(thread.displayAuthorName)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    if !thread.forumName.isEmpty {
                        NavigationLink(value: AppRoute.forum(thread.forumName)) {
                            CommunityBadge(title: thread.forumName)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(thread.relativeTime)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !dislikeReasons.isEmpty {
                // 不感兴趣（Android DislikeBtn：↓ 图标 → 理由网格 → 提交）
                Menu {
                    ForEach(dislikeReasons, id: \.dislikeID) { reason in
                        Button {
                            Task { await submitDislike(reason) }
                        } label: {
                            Text(reason.dislikeReason.isEmpty ? "不感兴趣" : reason.dislikeReason)
                        }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("不感兴趣")
            }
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
    private var content: some View {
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
                                 pointSize: 15, color: .secondary, lineLimit: 3)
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

    private var summary: String {
        let showsCover = !prefs.hideMedia && prefs.imageLoadMode != 2 &&
            (!thread.mediaURLs.isEmpty || thread.videoThumbnailURL != nil)
        return TiebaTextParser.feedSummary(thread.abstractText, showingMedia: showsCover)
    }

    /// Media follows the summary so text always retains the full reading width.
    @ViewBuilder
    private var coverView: some View {
        if prefs.hideMedia || prefs.imageLoadMode == 2 {
            EmptyView()
        } else {
            coverImage
        }
    }

    @ViewBuilder
    private var coverImage: some View {
        let urls = thread.mediaURLs
        // 夜间模式压暗缩略图（Android 同款黑色叠加；此前误用 .brightness(0.72)
        // ——SwiftUI brightness 正值是加亮，导致缩略图发白）
        let dim = colorScheme == .dark && prefs.imageDarkenWhenNightMode
        if urls.count > 1 {
            HStack(spacing: 6) {
                ForEach(Array(urls.prefix(3).enumerated()), id: \.offset) { _, url in
                    RemoteImage(url: url)
                        .aspectRatio(1, contentMode: .fit)
                        .overlay(Color.black.opacity(dim ? 0.35 : 0))
                        .clipShape(RoundedRectangle(cornerRadius: CommunityDesign.imageRadius))
                }
            }
        } else if let first = urls.first {
            RemoteImage(url: first, contentMode: .fill)
                .aspectRatio(1.6, contentMode: .fit)
                .frame(maxHeight: 220)
                .overlay(Color.black.opacity(dim ? 0.35 : 0))
                .clipShape(RoundedRectangle(cornerRadius: CommunityDesign.imageRadius))
        } else if let vThumb = thread.videoThumbnailURL {
            RemoteImage(url: vThumb, contentMode: .fill)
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
    var isLoadingMore: Bool = false
    /// 是否在末尾展示"加载更多"（由外部 `onLoadMore` 驱动）
    var onLoadMore: (() async -> Void)?
    /// 不感兴趣：tid → 理由列表（推荐流传入，其他页缺省）
    var dislikeProvider: ((Int64) -> [Tieba_DislikeReason])?
    var onDislike: ((Tieba_ThreadInfo) -> Void)?
    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var blocker = BlockManager.shared

    private func isBlocked(_ thread: Tieba_ThreadInfo) -> Bool {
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
                             dislikeReasons: dislikeProvider?(t.tid) ?? [],
                             onDislike: onDislike != nil ? { onDislike?(t) } : nil)
                }
                CommunityDesign.separator.frame(height: 0.5)
            }
            if let onLoadMore {
                LoadMoreFooter(action: onLoadMore)
            }
        }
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
