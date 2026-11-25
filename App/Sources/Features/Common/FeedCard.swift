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
                        Color(.systemGray5)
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
                Color(.systemGray5)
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
            .overlay(Circle().strokeBorder(Color(.systemGray5), lineWidth: 0.5))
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
    @State private var dislikeClickTime: Int64 = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            content
            actionBar
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var header: some View {
        HStack(spacing: 8) {
            AvatarView(url: thread.authorAvatarURL, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if thread.isTopThread {
                        Text("置顶")
                            .font(.caption2)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 3))
                            .foregroundStyle(.red)
                    }
                    Text(thread.displayAuthorName)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    if !thread.forumName.isEmpty {
                        NavigationLink(value: AppRoute.forum(thread.forumName)) {
                            Text(thread.forumName)
                                .font(.caption)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Color.blue.opacity(0.12), in: Capsule())
                                .foregroundStyle(.blue)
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
                        .padding(4)
                }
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
            onDislike?()
        } catch {
            onDislike?() // 提交失败也本地移除（对齐 Android Dislike.Success 语义）
        }
    }

    @ViewBuilder
    private var content: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                if thread.isNoTitle != 1 && !thread.title.isEmpty {
                    Text((thread.isGood == 1 ? "[精] " : "") + thread.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                if !thread.abstractText.isEmpty {
                    // Android FeedCard：abstractText.emoticonString（内联表情）
                    EmoticonText(text: thread.abstractText, font: .subheadline,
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
            // 封面固定在卡片右侧（Spacer 撑开，无论文字长短都贴右边缘）
            Spacer(minLength: 8)
            coverView
        }
    }

    /// 右侧封面：多图成排（≤3 张，84x56）；单图 108x72；视频用封面图
    /// 「隐藏媒体」开关开启时不渲染（Android 收起贴子列表的图片和视频）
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
        // 首图封面（用户验收：不要有多少张塞多少张）
        if let first = urls.first {
            RemoteImage(url: first, contentMode: .fill)
                .frame(maxWidth: .infinity)
                .frame(height: 176)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(Color.black.opacity(dim ? 0.35 : 0))
        } else if let vThumb = thread.videoThumbnailURL {
            RemoteImage(url: vThumb, contentMode: .fill)
                .frame(maxWidth: .infinity)
                .frame(height: 176)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(Color.black.opacity(dim ? 0.35 : 0))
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
        .foregroundStyle(.secondary)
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
                NavigationLink(value: AppRoute.thread(id: t.tid, title: t.title,
                                                      forumId: t.forumID)) {
                    FeedCard(thread: t,
                             dislikeReasons: dislikeProvider?(t.tid) ?? [],
                             onDislike: onDislike != nil ? { onDislike?(t) } : nil)
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded {
                    // 记录浏览历史（对齐 Android HistoryUtil.recordThread）
                    HistoryStore.record(type: 2, id: "\(t.tid)",
                                        title: t.title.isEmpty ? t.abstractText : t.title,
                                        subtitle: t.forumName, avatar: t.author.portrait)
                })
                }
                Divider().padding(.leading, 16)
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
    @State private var triggered = false

    var body: some View {
        HStack {
            Spacer()
            ProgressView()
            Text("加载中…").font(.footnote).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 16)
        .task {
            guard !triggered else { return }
            triggered = true
            await action()
        }
    }
}
