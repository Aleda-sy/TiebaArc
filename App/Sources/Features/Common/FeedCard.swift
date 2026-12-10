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
    var onImageLoaded: ((UIImage) -> Void)? = nil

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
                    .onSuccess { onImageLoaded?($0.image) }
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
    }
}

struct FeedNavigationContext {
    var currentForumName: String? = nil

    func threadRoute(for thread: Tieba_ThreadInfo, forumAvatar: String = "") -> AppRoute {
        let agreement = FeedAgreementState(thread: thread)
        return .thread(id: thread.tid, title: thread.title, forumId: thread.forumID,
                preview: ThreadPreview(authorName: thread.displayAuthorName,
                                       authorAvatar: thread.authorAvatarURL?.absoluteString ?? "",
                                       forumName: thread.forumName.isEmpty ? (currentForumName ?? "") : thread.forumName,
                                       forumAvatar: forumAvatar,
                                       agreeNum: agreement.count, hasAgreed: agreement.isLiked))
    }

    func forumRoute(for thread: Tieba_ThreadInfo, cachedAvatar: String = "") -> AppRoute? {
        guard currentForumName == nil else { return nil }
        let preview = ForumPreview(thread: thread, cachedAvatar: cachedAvatar)
        guard !preview.name.isEmpty else { return nil }
        return .forum(preview.name, preview: preview.id == 0 && preview.avatar.isEmpty ? nil : preview)
    }

    func photoItems(for thread: Tieba_ThreadInfo, mode: Int = 0) -> [PicViewItem] {
        thread.media.compactMap { media -> PicViewItem? in
            let candidates = mode == 1 ? [media.originPic, media.bigPic, media.srcPic]
                                      : [media.bigPic, media.srcPic, media.originPic]
            guard let preview = candidates.lazy.compactMap(tiebaImageURL).first else { return nil }
            let original = tiebaImageURL(media.originPic) ?? preview
            return PicViewItem(id: tiebaPicId(from: original.absoluteString), url: preview.absoluteString,
                               originUrl: original.absoluteString)
        }
    }

    func photoPresentation(for thread: Tieba_ThreadInfo, index: Int) -> PhotoPresentation? {
        presentation(items: photoItems(for: thread), thread: thread, index: index)
    }

    func presentation(items: [PicViewItem], thread: Tieba_ThreadInfo, index: Int) -> PhotoPresentation? {
        PhotoPresentation(items: items, index: index,
                                 context: PicPageContext(forumId: thread.forumID,
                                                         forumName: currentForumName ?? thread.forumName,
                                                         threadId: thread.tid, seeLz: false, objType: "pb"))
    }
}

/// 帖子卡片：三段式（header / content / action），对应 Android FeedCard
@MainActor
struct FeedCard: View {
    let thread: Tieba_ThreadInfo
    var currentForumName: String? = nil
    /// 推荐流提供的后端不感兴趣理由。
    var dislikeReasons: [Tieba_DislikeReason] = []
    var onDislike: (() -> Void)?
    var presentation: FeedCardPresentation = .compact
    var displayTime: ThreadDisplayTime = .lastReply
    @Bindable private var prefs = AppPreferences.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dislikeClickTime: Int64 = 0
    @State private var photoPresentation: PhotoPresentation?
    @State private var photoTransition = PhotoTransitionState()
    @State private var showShare = false

    var body: some View {
        let photos = navigationContext.photoItems(for: thread, mode: prefs.imageLoadMode)
        let videoThumbnail = thread.videoThumbnailURL
        let showsCover = !prefs.hideMedia && prefs.imageLoadMode != 2 && (!photos.isEmpty || TiebaVideoDescriptor.thread(thread) != nil)
        let summary = TiebaTextParser.feedSummary(thread.richAbstract.previewText, showingMedia: showsCover)
        Group {
            if presentation.imageDestination == .thread {
                regularCard(photos: photos, videoThumbnail: videoThumbnail, summary: summary, showsCover: showsCover)
            } else {
                compactCard(photos: photos, videoThumbnail: videoThumbnail, summary: summary, showsCover: showsCover)
            }
        }
        .photoViewer(presentation: $photoPresentation, transition: photoTransition)
        .sheet(isPresented: $showShare) {
            ThreadShareSheet(text: TiebaShareText.thread(title: thread.title, tid: thread.tid))
        }
    }

    private func compactCard(photos: [PicViewItem], videoThumbnail: URL?, summary: String, showsCover: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            TiebaRouteLink(value: navigationContext.threadRoute(
                for: thread, forumAvatar: ForumAvatarCache.shared.url(for: thread.forumName)?.absoluteString ?? "")) {
                VStack(alignment: .leading, spacing: 12) {
                    content(summary: summary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("feed.thread.\(thread.tid)")
            // Media and thread controls own separate, explicitly bounded hit regions.
            if showsCover { coverImage(photos: photos, videoThumbnail: videoThumbnail) }
            actionBar
        }
        .padding(.horizontal, CommunityDesign.horizontalInset)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CommunityDesign.readingBackground)
        .contentShape(Rectangle())
    }

    private func regularCard(photos: [PicViewItem], videoThumbnail: URL?, summary: String, showsCover: Bool) -> some View {
        // 头部（标题 + 展开菜单）移出整卡跳转按钮：菜单与按钮嵌套会互相吞掉点击。
        VStack(alignment: .leading, spacing: 12) {
            regularHeader
            TiebaRouteLink(value: navigationContext.threadRoute(
                for: thread, forumAvatar: ForumAvatarCache.shared.url(for: thread.forumName)?.absoluteString ?? "")) {
                VStack(alignment: .leading, spacing: 12) {
                    content(summary: summary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if showsCover {
                        mediaFrame(ratio: 16.0 / 9, maxHeight: 180) { size in
                            RemoteImage(url: photos.first.flatMap { URL(string: $0.url) } ?? videoThumbnail,
                                        allowsRetry: false)
                                .frame(width: size.width, height: size.height)
                                .clipped()
                                .contentShape(Rectangle())
                                .overlay { mediaDecoration(isVideo: thread.isVideo,
                                                          photoCount: photos.count) }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: CommunityDesign.imageRadius))
                        .contentShape(RoundedRectangle(cornerRadius: CommunityDesign.imageRadius))
                    }
                    Color.clear.frame(height: 44)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("feed.thread.\(thread.tid)")
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .overlay(alignment: .bottom) {
            HStack(spacing: 4) {
                shareButton
                Label(shortNum(Int64(thread.replyNum)), systemImage: "bubble.right")
                    .font(.caption).foregroundStyle(.secondary)
                    .allowsHitTesting(false)
                Spacer(minLength: 0)
                FeedLikeButton(thread: thread)
            }
            .padding(.leading, 8)
            .padding(.trailing, 8)
            .padding(.bottom, 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// 标题 + 展开菜单：菜单紧贴标题右侧，不再贴卡片右缘（44pt 贴边按钮容易误触）。
    private func titledMenuRow<Content: View>(@ViewBuilder title: () -> Content) -> some View {
        HStack(spacing: 2) {
            title()
            actionMenu
            Spacer(minLength: 0)
        }
    }

    private var header: some View {
        Group {
            if usesForumNameHierarchy {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        forumAvatarForHeader(interactive: true, size: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            titledMenuRow {
                                forumNameHierarchyLabel
                                    .font(.title3.weight(.bold))
                            }
                            forumStatistics
                        }
                        Spacer(minLength: 0)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    authorAvatar
                    VStack(alignment: .leading, spacing: 2) {
                        titledMenuRow { threadAuthorLink }
                        HStack(spacing: 6) {
                            forumBadge
                            displayTimeText
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var regularHeader: some View {
        VStack(alignment: .leading, spacing: usesForumNameHierarchy ? 8 : 0) {
            if usesForumNameHierarchy {
                HStack(spacing: 10) {
                    forumAvatarForHeader(interactive: false, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        titledMenuRow {
                            Text(forumDisplayName(thread.forumName))
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        forumStatistics
                    }
                    Spacer(minLength: 0)
                }
            } else {
                HStack(spacing: 8) {
                    AvatarView(url: thread.authorAvatarURL, size: 30, allowsRetry: false)
                    VStack(alignment: .leading, spacing: 3) {
                        titledMenuRow {
                            Text(displayAuthorName)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        HStack(spacing: 6) {
                            if !thread.forumName.isEmpty {
                                Text(forumDisplayName(thread.forumName)).lineLimit(1)
                            }
                            displayTimeText.lineLimit(1)
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var usesForumNameHierarchy: Bool {
        prefs.showFeedForumNameHierarchy && currentForumName == nil
            && !thread.forumName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var displayTimeText: Text {
        Text(thread.relativeTime(for: displayTime))
    }

    private var authorAvatar: some View {
        TiebaRouteLink(value: AppRoute.user(uid: thread.authorID != 0 ? thread.authorID : thread.author.id)) {
            AvatarView(url: thread.authorAvatarURL, size: 36, allowsRetry: false)
        }
        .buttonStyle(.plain)
    }

    private var threadAuthorLink: some View {
        TiebaRouteLink(value: navigationContext.threadRoute(for: thread)) {
            Text(displayAuthorName)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var forumBadge: some View {
        if !thread.forumName.isEmpty {
            if let route = navigationContext.forumRoute(
                for: thread,
                cachedAvatar: ForumAvatarCache.shared.url(for: thread.forumName)?.absoluteString ?? "") {
                TiebaRouteLink(value: route) {
                    CommunityBadge(title: forumDisplayName(thread.forumName))
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            } else {
                CommunityBadge(title: forumDisplayName(thread.forumName))
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var forumNameHierarchyLabel: some View {
        if let route = navigationContext.forumRoute(
            for: thread,
            cachedAvatar: ForumAvatarCache.shared.url(for: thread.forumName)?.absoluteString ?? "") {
            TiebaRouteLink(value: route) {
                Text(forumDisplayName(thread.forumName))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            Text(forumDisplayName(thread.forumName))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
    }

    private var forumStatistics: some View {
        let members = max(0, Int64(thread.forumInfo.memberNum))
        let posts = max(0, Int64(thread.forumInfo.postNum))
        return Group {
            if members > 0 || posts > 0 {
                Text("关注 \(shortNum(members)) · 帖子 \(shortNum(posts))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func forumAvatarForHeader(interactive: Bool, size: CGFloat) -> some View {
        let avatar = forumHeaderAvatar(size: size)
        if interactive {
            if let route = navigationContext.forumRoute(
                for: thread,
                cachedAvatar: ForumAvatarCache.shared.url(for: thread.forumName)?.absoluteString ?? "") {
                TiebaRouteLink(value: route) { avatar }
                    .buttonStyle(.plain)
            } else {
                avatar
            }
        } else {
            avatar
        }
    }

    private func forumHeaderAvatar(size: CGFloat) -> some View {
        let raw = thread.forumInfo.avatar.isEmpty
            ? (ForumAvatarCache.shared.url(for: thread.forumName)?.absoluteString ?? "")
            : thread.forumInfo.avatar
        return ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(Color.accentColor.opacity(0.12))
            Text(String(forumDisplayName(thread.forumName).prefix(1)))
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(Color.accentColor)
            if let url = tiebaImageURL(raw) {
                RemoteImage(url: url, allowsRetry: false)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .accessibilityHidden(true)
    }

    private var actionMenu: some View {
        Menu {
                ControlGroup {
                    Button { showShare = true } label: {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        UIPasteboard.general.string = threadURL.absoluteString
                    } label: {
                        Label("复制链接", systemImage: "link")
                    }
                }
                let feedbackItems = FeedFeedbackMenu.recommendationItems(
                    from: dislikeReasons, id: \.dislikeID, title: \.dislikeReason,
                    forumName: thread.forumName, authorNames: [thread.author.name, thread.author.nameShow])
                if !feedbackItems.isEmpty {
                    Menu {
                        ForEach(feedbackItems) { item in
                            Button {
                                Task { await submitDislike(dislikeReasons[item.sourceIndex]) }
                            } label: {
                                Text(item.title)
                            }
                        }
                    } label: {
                        Label("减少推荐…", systemImage: "hand.thumbsdown")
                    }
                }
                Section {
                    if !thread.forumName.isEmpty {
                        Button(role: .destructive) {
                            _ = BlockManager.shared.addForum(name: thread.forumName)
                        } label: {
                            Label("屏蔽此吧", systemImage: "eye.slash")
                        }
                    }
                    if authorID != 0 || !authorName.isEmpty {
                        Button(role: .destructive) {
                            _ = BlockManager.shared.addUser(category: BlockManager.categoryBlackList,
                                                            username: authorName, uid: String(authorID))
                        } label: {
                            Label("屏蔽该作者", systemImage: "person.slash")
                        }
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .tint(.secondary)
            .accessibilityLabel("帖子操作")
            .accessibilityIdentifier("feed.menu.\(thread.tid)")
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
                                 lineLimit: presentation == .regularGrid ? 2 : 3, parseHTML: false)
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
                if thread.isVideo {
                    Label("视频", systemImage: "play.rectangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
        }
    }

    @ViewBuilder
    private func coverImage(photos: [PicViewItem], videoThumbnail: URL?) -> some View {
        if let video = TiebaVideoDescriptor.thread(thread) {
            NativeVideoCard(video: video)
        } else if photos.count > 1 {
            HStack(spacing: 6) {
                ForEach(Array(photos.prefix(3).enumerated()), id: \.offset) { index, item in
                    mediaFrame(ratio: 1) { size in
                        photoButton(item: item, items: photos, index: index, size: size)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: CommunityDesign.imageRadius))
                    .contentShape(RoundedRectangle(cornerRadius: CommunityDesign.imageRadius))
                }
            }
        } else if let first = photos.first {
            mediaFrame(ratio: 1.6, maxHeight: 220) { size in
                photoButton(item: first, items: photos, index: 0, size: size)
            }
            .clipShape(RoundedRectangle(cornerRadius: CommunityDesign.imageRadius))
            .contentShape(RoundedRectangle(cornerRadius: CommunityDesign.imageRadius))
        } else if let vThumb = videoThumbnail {
            mediaFrame(ratio: 16.0 / 9, maxHeight: 220) { size in
                TiebaRouteLink(value: navigationContext.threadRoute(for: thread)) {
                    RemoteImage(url: vThumb, contentMode: .fill, allowsRetry: false)
                        .frame(width: size.width, height: size.height)
                        .clipped()
                        .contentShape(Rectangle())
                        .overlay { mediaDecoration(isVideo: true, photoCount: 0) }
                }
                .buttonStyle(.plain)
                .frame(width: size.width, height: size.height)
                .clipped()
                .contentShape(Rectangle())
            }
            .clipShape(RoundedRectangle(cornerRadius: CommunityDesign.imageRadius))
            .contentShape(RoundedRectangle(cornerRadius: CommunityDesign.imageRadius))
        }
    }

    /// The clear sizing view establishes the visible frame before installing media.
    /// Clipping and hit shape are both explicit: clipping alone does not bound taps.
    private func mediaFrame<Content: View>(ratio: CGFloat, maxHeight: CGFloat? = nil,
                                           @ViewBuilder content: @escaping (CGSize) -> Content) -> some View {
        Color.clear
            .aspectRatio(ratio, contentMode: .fit)
            .frame(maxHeight: maxHeight)
            .overlay {
                GeometryReader { geometry in
                    content(geometry.size)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .contentShape(Rectangle())
                }
            }
            .clipped()
            .contentShape(Rectangle())
    }

    private func mediaDecoration(isVideo: Bool, photoCount: Int) -> some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(Double(thumbnailDarkeningOpacity))
            if isVideo {
                Image(systemName: "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if photoCount > 1 {
                Text("1/\(photoCount)")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(8)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if isVideo, let duration = TiebaVideoDescriptor.thread(thread)?.durationText {
                Text(duration)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 5))
                    .padding(8)
            }
        }
        .allowsHitTesting(false)
    }

    private var thumbnailDarkeningOpacity: CGFloat {
        PhotoHeroAppearance.thumbnailDarkeningOpacity(enabled: prefs.imageDarkenWhenNightMode,
                                                       isDark: colorScheme == .dark)
    }

    private func photoButton(item: PicViewItem, items: [PicViewItem], index: Int, size: CGSize) -> some View {
        Button {
            photoTransition.begin(at: PhotoSourceID(postID: UInt64(bitPattern: thread.tid), index: index))
            photoPresentation = navigationContext.presentation(items: items, thread: thread, index: index)
        } label: {
            RemoteImage(url: URL(string: item.url), allowsRetry: false, onImageLoaded: { image in
                photoTransition.rememberSourceImage(image, id: PhotoSourceID(postID: UInt64(bitPattern: thread.tid), index: index))
            })
                .frame(width: size.width, height: size.height)
                .clipped()
                .contentShape(Rectangle())
                .photoTransitionSource(PhotoSourceID(postID: UInt64(bitPattern: thread.tid), index: index),
                                       photoID: item.id,
                                       state: photoTransition, radius: CommunityDesign.imageRadius,
                                       darkeningOpacity: thumbnailDarkeningOpacity)
                .overlay { mediaDecoration(isVideo: false, photoCount: 0) }
        }
        .buttonStyle(.plain)
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
        .accessibilityLabel("查看第 \(index + 1) 张图片")
        .accessibilityIdentifier("feed.photo.\(thread.tid).\(index)")
    }

    private var shareButton: some View {
        Button { showShare = true } label: {
            Label(shortNum(thread.shareNum), systemImage: "arrowshape.turn.up.right")
                .font(.caption)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("转发帖子")
        .accessibilityIdentifier("feed.share.\(thread.tid)")
    }

    private var actionBar: some View {
        HStack {
            shareButton.frame(maxWidth: .infinity)
            TiebaRouteLink(value: navigationContext.threadRoute(for: thread)) {
                Label(shortNum(Int64(thread.replyNum)), systemImage: "bubble.right")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            FeedLikeButton(thread: thread)
                .frame(maxWidth: .infinity)
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .padding(.top, 4)
    }
}

/// 帖子列表（发现页/吧页/搜索结果共用）。
/// Route controls use the host-provided environment action in every presentation.
struct ThreadListView: View {
    let threads: [Tieba_ThreadInfo]
    var currentForumName: String? = nil
    var displayTime: ThreadDisplayTime = .lastReply
    var isLoadingMore: Bool = false
    /// 是否在末尾展示"加载更多"（由外部 `onLoadMore` 驱动）
    var onLoadMore: (() async -> Void)?
    /// 不感兴趣：tid → 理由列表（推荐流传入，其他页缺省）
    var dislikeProvider: ((Int64) -> [Tieba_DislikeReason])?
    var onDislike: ((Tieba_ThreadInfo) -> Void)?
    @Bindable private var prefs = AppPreferences.shared
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.tiebaWindowSize) private var windowSize
    @ObservedObject private var blocker = BlockManager.shared
    @State private var visibleRows: [BlockManager.ThreadProjection]?
    @State private var containerWidth: CGFloat = 0

    private struct ContainerWidthKey: PreferenceKey {
        static var defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
            value = max(value, nextValue())
        }
    }

    private struct ProjectionInputs: Equatable {
        let threads: [Tieba_ThreadInfo]
        let blocks: [BlockManager.Block]
        let blockVideo: Bool
        let hideBlockedContent: Bool
    }

    private var regularColumns: Int {
        let preferred = FeedGridMetrics.resolvedColumnCount(
            horizontalSizeClass: horizontalSizeClass,
            windowSize: windowSize,
            landscapeColumns: prefs.regularLandscapeColumns,
            portraitColumns: prefs.regularPortraitColumns)
        let available = containerWidth > 0
            ? containerWidth - 2 * FeedGridMetrics.horizontalMargin
            : containerWidth
        return FeedGridMetrics.fittedColumnCount(preferred: preferred, contentWidth: available)
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                if regularColumns <= 1 {
                    singleRegularRows
                } else {
                    regularRows(columns: regularColumns)
                }
            } else {
                compactRows
            }
        }
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: ContainerWidthKey.self, value: geometry.size.width)
            }
        }
        .onPreferenceChange(ContainerWidthKey.self) { width in
            if abs(containerWidth - width) > 1 { containerWidth = width }
        }
        .onChange(of: ProjectionInputs(threads: threads, blocks: blocker.blocks,
                                       blockVideo: prefs.blockVideo,
                                       hideBlockedContent: prefs.hideBlockedContent), initial: true) { _, input in
            visibleRows = blocker.projectThreads(input.threads, blockVideo: input.blockVideo,
                                                  hideBlockedContent: input.hideBlockedContent)
            ForumAvatarCache.shared.prewarm(threads: input.threads)
        }
    }

    private var compactRows: some View {
        LazyVStack(spacing: 0) {
            ForEach(visibleRows ?? []) { row in
                if row.blocked {
                    BlockedContentRow()
                } else {
                    card(for: row, presentation: .compact)
                }
                CommunityDesign.separator.frame(height: 0.5)
            }
            if visibleRows != nil, let onLoadMore {
                LoadMoreFooter(action: onLoadMore)
            }
        }
    }

    private var singleRegularRows: some View {
        LazyVStack(spacing: FeedGridMetrics.gap) {
            regularRowItems
            if visibleRows != nil, let onLoadMore {
                LoadMoreFooter(action: onLoadMore)
            }
        }
        .adaptiveReadingWidth()
        .padding(.horizontal, FeedGridMetrics.horizontalMargin)
        .padding(.vertical, FeedGridMetrics.gap)
    }

    private func regularRows(columns: Int) -> some View {
        LazyVStack(spacing: FeedGridMetrics.gap) {
            FeedWaterfallLayout(columns: columns) {
                regularRowItems
            }
            if visibleRows != nil, let onLoadMore {
                LoadMoreFooter(action: onLoadMore)
            }
        }
        .padding(.horizontal, FeedGridMetrics.horizontalMargin)
        .padding(.vertical, FeedGridMetrics.gap)
    }

    @ViewBuilder
    private var regularRowItems: some View {
        ForEach(visibleRows ?? []) { row in
            if row.blocked {
                BlockedContentRow()
                    .background(CommunityDesign.readingBackground,
                                in: RoundedRectangle(cornerRadius: CommunityDesign.cardRadius))
            } else {
                card(for: row, presentation: .regularGrid)
            }
        }
    }

    private func card(for row: BlockManager.ThreadProjection, presentation: FeedCardPresentation) -> some View {
        FeedCard(thread: row.thread,
                 currentForumName: currentForumName,
                 dislikeReasons: dislikeProvider?(row.id) ?? [],
                 onDislike: onDislike != nil ? { onDislike?(row.thread) } : nil,
                 presentation: presentation,
                 displayTime: displayTime)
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
