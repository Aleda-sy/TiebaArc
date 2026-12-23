import SwiftUI
import Observation

struct ForumSortMemory: Codable, Equatable, Sendable {
    let enabled: Bool
    let sort: Int

    static let disabled = ForumSortMemory(enabled: false, sort: 0)
}

/// 应用设置（对应 Android `AppPreferencesUtils` 的 iOS 版）。
/// UserDefaults 持久化；键名尽量与 Android 对齐，便于对照。
@MainActor
@Observable
final class AppPreferences {
    static let shared = AppPreferences()

    // 持久化设施不是视图状态；不可变引用不参与 Observation。
    private let d: UserDefaults

    private static func defaultStore() -> UserDefaults {
        #if DEBUG
        if DebugOfflineURLProtocol.enabled {
            let name = "com.tieba.arc.p41-offline-preferences"
            let defaults = UserDefaults(suiteName: name)!
            defaults.removePersistentDomain(forName: name)
            var registered: [String: Any] = ["safeMode": false, "appearance_mode": "light",
                "post_image_style": "compactGrid",
                "onboarding.completed": !ProcessInfo.processInfo.arguments.contains("-p41Onboarding")]
            if ProcessInfo.processInfo.arguments.contains("-p67ForumNameHierarchy") {
                registered["show_feed_forum_name_hierarchy"] = true
            }
            defaults.register(defaults: registered)
            return defaults
        }
        #endif
        return .standard
    }

    // MARK: - 主题
    var appearanceMode: AppearanceMode { didSet { d.set(appearanceMode.rawValue, forKey: "appearance_mode") } }
    var theme: String { didSet { d.set(theme, forKey: "theme") } }
    var customPrimaryColor: String { didSet { d.set(customPrimaryColor, forKey: "custom_primary_color") } }

    var preferredColorScheme: ColorScheme? { appearanceMode.colorScheme }

    func selectAccentTheme(_ theme: AppTheme) {
        self.theme = theme.rawValue
        customPrimaryColor = ""
    }

    /// Content controls keep an accent independently of the navigation bar's neutral icons.
    func resolvedAccentColor(for colorScheme: ColorScheme) -> Color {
        Color(hexString: resolvedAccentHex(for: colorScheme))
    }

    func resolvedAccentHex(for colorScheme: ColorScheme) -> String {
        let selectedTheme = AppTheme(rawValue: theme) ?? .tieba
        let defaultHex = selectedTheme.resolvedPrimaryHex(for: colorScheme)
        let themeHex = selectedTheme.primaryHex
        let candidate = customPrimaryColor.isEmpty ? themeHex : customPrimaryColor
        let hex = candidate.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard hex.count == 7, hex.first == "#",
              hex.dropFirst().allSatisfy({ $0.isHexDigit }),
              let rgb = UInt32(hex.dropFirst(), radix: 16) else { return defaultHex }
        let red = Double((rgb >> 16) & 0xFF) / 255
        let green = Double((rgb >> 8) & 0xFF) / 255
        let blue = Double(rgb & 0xFF) / 255
        // Near-white tint makes white prominent labels and switch thumbs disappear.
        // Keep the stored preference intact; only its control presentation falls back.
        if min(red, green, blue) > 0.9 { return defaultHex }
        if colorScheme == .dark, max(red, green, blue) < 0.12 { return defaultHex }
        return customPrimaryColor.isEmpty ? defaultHex : hex
    }

    // MARK: - 外观/阅读
    var fontScale: Double { didSet { d.set(fontScale, forKey: "fontScale") } }
    var forceHighRefreshRate: Bool {
        didSet { d.set(forceHighRefreshRate, forKey: "force_high_refresh_rate") }
    }
    var hasCompletedOnboarding: Bool { didSet { d.set(hasCompletedOnboarding, forKey: "onboarding.completed") } }
    var hasObservedRegularLayout: Bool {
        didSet { d.set(hasObservedRegularLayout, forKey: "has_observed_regular_layout") }
    }
    var postImageStyle: PostImageStyle { didSet { d.set(postImageStyle.rawValue, forKey: "post_image_style") } }
    /// 首页帖子卡片是否把吧名提升到作者上方，形成独立层级。
    var showFeedForumNameHierarchy: Bool {
        didSet { d.set(showFeedForumNameHierarchy, forKey: "show_feed_forum_name_hierarchy") }
    }
    var regularLandscapeColumns: Int {
        didSet {
            let clamped = FeedGridMetrics.clampColumns(regularLandscapeColumns)
            if regularLandscapeColumns != clamped { regularLandscapeColumns = clamped; return }
            d.set(clamped, forKey: "regular_landscape_columns")
        }
    }
    var regularPortraitColumns: Int {
        didSet {
            let clamped = FeedGridMetrics.clampColumns(regularPortraitColumns)
            if regularPortraitColumns != clamped { regularPortraitColumns = clamped; return }
            d.set(clamped, forKey: "regular_portrait_columns")
        }
    }
    var clipboardLinkDetectionEnabled: Bool { didSet { d.set(clipboardLinkDetectionEnabled, forKey: "clipboard_link_detection_enabled") } }
    var hideMedia: Bool { didSet { d.set(hideMedia, forKey: "hideMedia") } }
    var imageDarkenWhenNightMode: Bool { didSet { d.set(imageDarkenWhenNightMode, forKey: "imageDarkenWhenNightMode") } }
    var alignReplyBodyWithUsername: Bool {
        didSet { d.set(alignReplyBodyWithUsername, forKey: "align_reply_body_with_username") }
    }

    func regularColumns(for orientation: WideLayoutOrientation) -> Int {
        orientation == .landscape ? regularLandscapeColumns : regularPortraitColumns
    }

    func setRegularColumns(_ count: Int, for orientation: WideLayoutOrientation) {
        let clamped = FeedGridMetrics.clampColumns(count)
        switch orientation {
        case .landscape: regularLandscapeColumns = clamped
        case .portrait: regularPortraitColumns = clamped
        }
    }

    // MARK: - 行为
    var safeMode: Bool { didSet { d.set(safeMode, forKey: "safeMode") } }
    var skipReplyRiskWarning: Bool { didSet { d.set(skipReplyRiskWarning, forKey: "skip_reply_risk_warning") } }
    var incognitoMode: Bool { didSet { d.set(incognitoMode, forKey: "incognitoMode") } }
    var hideBlockedContent: Bool { didSet { d.set(hideBlockedContent, forKey: "hideBlockedContent") } }
    var blockVideo: Bool { didSet { d.set(blockVideo, forKey: "blockVideo") } }
    var hideExplore: Bool { didSet { d.set(hideExplore, forKey: "hideExplore") } }
    var hideNotifications: Bool { didSet { d.set(hideNotifications, forKey: "hideNotifications") } }
    var hideForumIntroAndStat: Bool { didSet { d.set(hideForumIntroAndStat, forKey: "hideForumIntroAndStat") } }
    var showBothUsernameAndNickname: Bool {
        didSet {
            d.set(showBothUsernameAndNickname, forKey: "show_both_username_and_nickname")
            DisplayNamePolicy.shared.update(showBothUsernameAndNickname: showBothUsernameAndNickname)
        }
    }
    var littleTail: String { didSet { d.set(littleTail, forKey: "little_tail") } }

    // MARK: - 一键签到
    var autoSign: Bool { didSet { d.set(autoSign, forKey: "auto_sign") } }
    var autoSignTime: String { didSet { d.set(autoSignTime, forKey: "auto_sign_time") } }
    var oksignSlowMode: Bool { didSet { d.set(oksignSlowMode, forKey: "oksign_slow_mode") } }
    var oksignUseOfficialOksign: Bool { didSet { d.set(oksignUseOfficialOksign, forKey: "oksign_use_official_oksign") } }
    var oksignFailAutoStop: Bool { didSet { d.set(oksignFailAutoStop, forKey: "oksign_fail_auto_stop") } }
    var oksignBackgroundKeepAlive: Bool {
        didSet { d.set(oksignBackgroundKeepAlive, forKey: "oksign_background_keep_alive") }
    }
    var oksignCompletionNotification: Bool {
        didSet { d.set(oksignCompletionNotification, forKey: "oksign_completion_notification") }
    }

    // MARK: - 使用习惯（对齐 Android HabitSettingsPage）
    private var forumSortMemories: [String: ForumSortMemory] {
        didSet {
            guard let data = try? JSONEncoder().encode(forumSortMemories) else { return }
            d.set(data, forKey: "forum_sort_memories")
        }
    }
    /// 图片加载：0 智能加载 / 1 全部原图 / 2 全部不加载
    var imageLoadMode: Int { didSet { d.set(imageLoadMode, forKey: "image_load_mode") } }
    /// 图片水印：0 无 / 1 用户名 / 2 吧名
    var watermarkType: Int { didSet { d.set(watermarkType, forKey: "watermark_type") } }
    /// 进吧页吧列表排序：0 热度 / 1 发帖时间 / 2 等级 / 3 名称
    var homeForumSort: Int { didSet { d.set(homeForumSort, forKey: "home_forum_sort") } }
    var showRecentForums: Bool { didSet { d.set(showRecentForums, forKey: "show_recent_forums") } }
    /// 进吧页吧列表两列显示（用户要求：给个开关做成两列）
    var forumTwoColumn: Bool { didSet { d.set(forumTwoColumn, forKey: "forum_two_column") } }
    /// 进吧页自定义置顶吧（有序：最新置顶在最前；Observation 保证置顶后列表即时重排）
    var pinnedForums: [String] { didSet { d.set(pinnedForums, forKey: "tieba.pinnedForums") } }

    func isPinnedForum(_ name: String) -> Bool { pinnedForums.contains(name) }
    func togglePinnedForum(_ name: String) {
        var list = pinnedForums
        if let idx = list.firstIndex(of: name) {
            list.remove(at: idx)
        } else {
            list.insert(name, at: 0)
        }
        pinnedForums = list
    }

    func forumSortMemory(accountUID: String, forumName: String) -> ForumSortMemory {
        let stored = forumSortMemories[Self.forumSortScopeKey(accountUID: accountUID, forumName: forumName)]
        guard let stored, stored.enabled else { return .disabled }
        return ForumSortMemory(enabled: true, sort: Self.normalizedForumSort(stored.sort))
    }

    func setForumSortMemory(enabled: Bool, currentSort: Int,
                            accountUID: String, forumName: String) {
        let key = Self.forumSortScopeKey(accountUID: accountUID, forumName: forumName)
        guard !key.isEmpty else { return }
        if enabled {
            forumSortMemories[key] = ForumSortMemory(
                enabled: true,
                sort: Self.normalizedForumSort(currentSort)
            )
        } else {
            forumSortMemories.removeValue(forKey: key)
        }
    }

    func rememberForumSort(_ sort: Int, accountUID: String, forumName: String) {
        let key = Self.forumSortScopeKey(accountUID: accountUID, forumName: forumName)
        guard !key.isEmpty, forumSortMemories[key]?.enabled == true else { return }
        forumSortMemories[key] = ForumSortMemory(
            enabled: true,
            sort: Self.normalizedForumSort(sort)
        )
    }

    private static func normalizedForumSort(_ sort: Int) -> Int {
        sort == 1 ? 1 : 0
    }

    private static func forumSortScopeKey(accountUID: String, forumName: String) -> String {
        let name = forumName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return "" }
        let account = accountUID.isEmpty ? "guest" : "account:\(accountUID)"
        return "\(account.utf8.count):\(account)|\(name)"
    }

    /// 启动首选页：0 发现 / 1 进吧 / 2 通知
    var startPage: Int { didSet { d.set(startPage, forKey: "start_page") } }
    var storeAutoLz: Bool { didSet { d.set(storeAutoLz, forKey: "store_auto_lz") } }
    var storeAutoDesc: Bool { didSet { d.set(storeAutoDesc, forKey: "store_auto_desc") } }
    var showFollowedOnly: Bool { didSet { d.set(showFollowedOnly, forKey: "showFollowedOnly") } }

    private convenience init() { self.init(defaults: Self.defaultStore()) }

    init(defaults: UserDefaults) {
        d = defaults
        forumSortMemories = defaults.data(forKey: "forum_sort_memories")
            .flatMap { try? JSONDecoder().decode([String: ForumSortMemory].self, from: $0) } ?? [:]
        if let stored = d.string(forKey: "appearance_mode"), let mode = AppearanceMode(rawValue: stored) {
            appearanceMode = mode
        } else {
            // The former manual switch always selected a dark style.
            let migratedMode: AppearanceMode = (d.object(forKey: "follow_system_night") as? Bool == false) ? .dark : .system
            appearanceMode = migratedMode
            d.set(migratedMode.rawValue, forKey: "appearance_mode")
        }
        theme = (AppTheme(rawValue: d.string(forKey: "theme") ?? "") ?? .tieba).rawValue
        customPrimaryColor = d.string(forKey: "custom_primary_color") ?? ""
        fontScale = d.object(forKey: "fontScale") as? Double ?? 1.0
        forceHighRefreshRate = d.object(forKey: "force_high_refresh_rate") as? Bool ?? false
        hasCompletedOnboarding = d.bool(forKey: "onboarding.completed")
        hasObservedRegularLayout = d.bool(forKey: "has_observed_regular_layout")
        postImageStyle = PostImageStyle(rawValue: d.string(forKey: "post_image_style") ?? "") ?? .fullWidth
        showFeedForumNameHierarchy = d.object(forKey: "show_feed_forum_name_hierarchy") as? Bool ?? false
        regularLandscapeColumns = FeedGridMetrics.clampColumns(d.object(forKey: "regular_landscape_columns") as? Int ?? 3)
        regularPortraitColumns = FeedGridMetrics.clampColumns(d.object(forKey: "regular_portrait_columns") as? Int ?? 1)
        clipboardLinkDetectionEnabled = d.object(forKey: "clipboard_link_detection_enabled") as? Bool ?? true
        hideMedia = d.object(forKey: "hideMedia") as? Bool ?? false
        imageDarkenWhenNightMode = d.object(forKey: "imageDarkenWhenNightMode") as? Bool ?? false
        alignReplyBodyWithUsername = d.object(forKey: "align_reply_body_with_username") as? Bool ?? true
        safeMode = d.object(forKey: "safeMode") as? Bool ?? false
        skipReplyRiskWarning = d.object(forKey: "skip_reply_risk_warning") as? Bool ?? false
        incognitoMode = d.object(forKey: "incognitoMode") as? Bool ?? false
        hideBlockedContent = d.object(forKey: "hideBlockedContent") as? Bool ?? false
        blockVideo = d.object(forKey: "blockVideo") as? Bool ?? false
        hideExplore = d.bool(forKey: "hideExplore")
        hideNotifications = d.bool(forKey: "hideNotifications")
        hideForumIntroAndStat = d.bool(forKey: "hideForumIntroAndStat")
        showBothUsernameAndNickname = d.bool(forKey: "show_both_username_and_nickname")
        littleTail = d.string(forKey: "little_tail") ?? ""
        autoSign = d.object(forKey: "auto_sign") as? Bool ?? false
        autoSignTime = d.string(forKey: "auto_sign_time") ?? "09:00"
        oksignSlowMode = d.object(forKey: "oksign_slow_mode") as? Bool ?? true
        oksignUseOfficialOksign = d.object(forKey: "oksign_use_official_oksign") as? Bool ?? true
        oksignFailAutoStop = d.object(forKey: "oksign_fail_auto_stop") as? Bool ?? true
        oksignBackgroundKeepAlive = d.object(forKey: "oksign_background_keep_alive") as? Bool ?? false
        oksignCompletionNotification = d.object(forKey: "oksign_completion_notification") as? Bool ?? false
        imageLoadMode = d.object(forKey: "image_load_mode") as? Int ?? 0
        watermarkType = d.object(forKey: "watermark_type") as? Int ?? 0
        homeForumSort = d.object(forKey: "home_forum_sort") as? Int ?? 0
        showRecentForums = d.object(forKey: "show_recent_forums") as? Bool ?? true
        forumTwoColumn = d.object(forKey: "forum_two_column") as? Bool ?? false
        pinnedForums = d.stringArray(forKey: "tieba.pinnedForums") ?? []
        startPage = d.object(forKey: "start_page") as? Int ?? 0
        storeAutoLz = d.object(forKey: "store_auto_lz") as? Bool ?? false
        storeAutoDesc = d.object(forKey: "store_auto_desc") as? Bool ?? false
        showFollowedOnly = d.object(forKey: "showFollowedOnly") as? Bool
            ?? d.bool(forKey: "only_recommend_followed")
        DisplayNamePolicy.shared.update(showBothUsernameAndNickname: showBothUsernameAndNickname)
    }
}

enum RegularColumnSettingsPresentation: Equatable {
    case hidden
    case compactPreviouslyRegular
    case regular

    static func resolve(horizontalSizeClass: UserInterfaceSizeClass?,
                        hasObservedRegularLayout: Bool) -> Self {
        if horizontalSizeClass == .regular { return .regular }
        if horizontalSizeClass == .compact, hasObservedRegularLayout {
            return .compactPreviouslyRegular
        }
        return .hidden
    }

    var showsOptions: Bool {
        self != .hidden
    }

    func title(for orientation: WideLayoutOrientation) -> String {
        let base = orientation == .landscape ? "横屏列表栏数" : "竖屏列表栏数"
        return self == .compactPreviouslyRegular ? "\(base)（展开时）" : base
    }
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

func displayAccountName(username: String, nickname: String, showBoth: Bool) -> String {
    guard !nickname.isEmpty else { return username }
    guard showBoth, !username.isEmpty, username != nickname else { return nickname }
    return "\(nickname) (@\(username))"
}

/// 主色预设；外观明暗由 AppearanceMode 独立控制。
enum AppTheme: String, CaseIterable, Identifiable {
    case tieba, teal, green, red, purple

    static let presets: [AppTheme] = [.tieba, .teal, .green, .red, .purple]

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .tieba: return "蓝色"
        case .teal: return "青色"
        case .green: return "绿色"
        case .red: return "红色"
        case .purple: return "紫色"
        }
    }
    var primaryHex: String {
        switch self {
        case .tieba: return "#4477E0"
        case .teal: return "#087F8C"
        case .green: return "#247A48"
        case .red: return "#B23C43"
        case .purple: return "#7450A7"
        }
    }

    func resolvedPrimaryHex(for colorScheme: ColorScheme) -> String {
        self == .tieba && colorScheme == .dark ? "#64A1FF" : primaryHex
    }

    var primary: Color { Color(hexString: primaryHex) }
}

/// 字体档位（对应 Android `AppFontSizeActivity` 的 6 档）
enum FontScaleOption {
    static let scales: [Double] = [0.85, 1.0, 1.1, 1.2, 1.3]
    static let labels = ["小", "标准", "较大", "大", "特大"]

    static func label(for scale: Double) -> String {
        if scale < 0.92 { return labels[0] }
        if scale < 1.05 { return labels[1] }
        if scale < 1.15 { return labels[2] }
        if scale < 1.25 { return labels[3] }
        return labels[4]
    }
}

enum PostImageStyle: String, CaseIterable, Identifiable {
    case fullWidth
    case compactGrid
    var id: String { rawValue }
    var usesCompactPresentation: Bool { self == .compactGrid }
    var title: String { self == .fullWidth ? "默认大图" : "紧凑缩略图" }
}

enum WideLayoutOrientation: Equatable {
    case landscape
    case portrait

    static func resolve(windowSize: CGSize) -> WideLayoutOrientation {
        guard windowSize.width.isFinite, windowSize.height.isFinite,
              windowSize.width > 0, windowSize.height > 0 else {
            return .portrait
        }
        return windowSize.width > windowSize.height ? .landscape : .portrait
    }

    var title: String {
        switch self {
        case .landscape: return "横向"
        case .portrait: return "纵向"
        }
    }
}
