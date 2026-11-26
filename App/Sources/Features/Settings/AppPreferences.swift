import SwiftUI
import Observation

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
        if P34ScenarioURLProtocol.enabled {
            // Offline UI acceptance must never change a real account's preferences.
            let name = "com.tieba.arc.offline-acceptance"
            let defaults = UserDefaults(suiteName: name)!
            defaults.removePersistentDomain(forName: name)
            defaults.register(defaults: ["safeMode": false])
            return defaults
        }
        #endif
        return .standard
    }

    // MARK: - 主题
    var theme: String { didSet { d.set(theme, forKey: "theme") } }
    var darkTheme: String { didSet { d.set(darkTheme, forKey: "dark_theme") } }
    var followSystemNight: Bool { didSet { d.set(followSystemNight, forKey: "follow_system_night") } }
    var customPrimaryColor: String { didSet { d.set(customPrimaryColor, forKey: "custom_primary_color") } }

    /// Content controls keep an accent independently of the navigation bar's neutral icons.
    func resolvedAccentColor(for colorScheme: ColorScheme) -> Color {
        Color(hexString: resolvedAccentHex(for: colorScheme))
    }

    func resolvedAccentHex(for colorScheme: ColorScheme) -> String {
        let selectedTheme = colorScheme == .dark ? darkTheme : theme
        let themeHex = (AppTheme(rawValue: selectedTheme) ?? .tieba).primaryHex
        let candidate = customPrimaryColor.isEmpty ? themeHex : customPrimaryColor
        let hex = candidate.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard hex.count == 7, hex.first == "#",
              hex.dropFirst().allSatisfy({ $0.isHexDigit }),
              let rgb = UInt32(hex.dropFirst(), radix: 16) else { return "#4477E0" }
        let red = Double((rgb >> 16) & 0xFF) / 255
        let green = Double((rgb >> 8) & 0xFF) / 255
        let blue = Double(rgb & 0xFF) / 255
        // Near-white tint makes white prominent labels and switch thumbs disappear.
        // Keep the stored preference intact; only its control presentation falls back.
        if min(red, green, blue) > 0.9 { return "#4477E0" }
        if colorScheme == .dark, max(red, green, blue) < 0.12 { return "#4477E0" }
        return hex
    }

    // MARK: - 外观/阅读
    var fontScale: Double { didSet { d.set(fontScale, forKey: "fontScale") } }
    var hideMedia: Bool { didSet { d.set(hideMedia, forKey: "hideMedia") } }
    var imageDarkenWhenNightMode: Bool { didSet { d.set(imageDarkenWhenNightMode, forKey: "imageDarkenWhenNightMode") } }
    var listSingle: Bool { didSet { d.set(listSingle, forKey: "listSingle") } }

    // MARK: - 行为
    var safeMode: Bool { didSet { d.set(safeMode, forKey: "safeMode") } }
    var incognitoMode: Bool { didSet { d.set(incognitoMode, forKey: "incognitoMode") } }
    var hideBlockedContent: Bool { didSet { d.set(hideBlockedContent, forKey: "hideBlockedContent") } }
    var blockVideo: Bool { didSet { d.set(blockVideo, forKey: "blockVideo") } }
    var hideExplore: Bool { didSet { d.set(hideExplore, forKey: "hideExplore") } }
    var hideForumIntroAndStat: Bool { didSet { d.set(hideForumIntroAndStat, forKey: "hideForumIntroAndStat") } }
    var forumFabFunction: ForumFabFunction { didSet { d.set(forumFabFunction.rawValue, forKey: "forumFabFunction") } }
    var showBothUsernameAndNickname: Bool {
        didSet {
            d.set(showBothUsernameAndNickname, forKey: "show_both_username_and_nickname")
            DisplayNamePolicy.shared.update(showBothUsernameAndNickname: showBothUsernameAndNickname)
        }
    }
    var showExperimentalFeatures: Bool { didSet { d.set(showExperimentalFeatures, forKey: "showExperimentalFeatures") } }
    var littleTail: String { didSet { d.set(littleTail, forKey: "little_tail") } }

    // MARK: - 一键签到
    var autoSign: Bool { didSet { d.set(autoSign, forKey: "auto_sign") } }
    var autoSignTime: String { didSet { d.set(autoSignTime, forKey: "auto_sign_time") } }
    var oksignSlowMode: Bool { didSet { d.set(oksignSlowMode, forKey: "oksign_slow_mode") } }
    var oksignUseOfficialOksign: Bool { didSet { d.set(oksignUseOfficialOksign, forKey: "oksign_use_official_oksign") } }
    var oksignFailAutoStop: Bool { didSet { d.set(oksignFailAutoStop, forKey: "oksign_fail_auto_stop") } }
    var signDay: Int { didSet { d.set(signDay, forKey: "sign_day") } }

    // MARK: - 使用习惯（对齐 Android HabitSettingsPage）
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
    /// 启动首选页：0 发现 / 1 进吧 / 2 通知
    var startPage: Int { didSet { d.set(startPage, forKey: "start_page") } }
    var storeAutoLz: Bool { didSet { d.set(storeAutoLz, forKey: "store_auto_lz") } }
    var storeAutoDesc: Bool { didSet { d.set(storeAutoDesc, forKey: "store_auto_desc") } }
    var showFollowedOnly: Bool { didSet { d.set(showFollowedOnly, forKey: "showFollowedOnly") } }

    private convenience init() { self.init(defaults: Self.defaultStore()) }

    init(defaults: UserDefaults) {
        d = defaults
        theme = d.string(forKey: "theme") ?? "tieba"
        darkTheme = d.string(forKey: "dark_theme") ?? "grey_dark"
        followSystemNight = d.object(forKey: "follow_system_night") as? Bool ?? true
        customPrimaryColor = d.string(forKey: "custom_primary_color") ?? ""
        fontScale = d.object(forKey: "fontScale") as? Double ?? 1.0
        hideMedia = d.object(forKey: "hideMedia") as? Bool ?? false
        imageDarkenWhenNightMode = d.object(forKey: "imageDarkenWhenNightMode") as? Bool ?? false
        listSingle = d.object(forKey: "listSingle") as? Bool ?? false
        safeMode = d.object(forKey: "safeMode") as? Bool ?? true
        incognitoMode = d.object(forKey: "incognitoMode") as? Bool ?? false
        hideBlockedContent = d.object(forKey: "hideBlockedContent") as? Bool ?? false
        blockVideo = d.object(forKey: "blockVideo") as? Bool ?? false
        hideExplore = d.bool(forKey: "hideExplore")
        hideForumIntroAndStat = d.bool(forKey: "hideForumIntroAndStat")
        forumFabFunction = ForumFabFunction(rawValue: d.string(forKey: "forumFabFunction") ?? "") ?? .post
        showBothUsernameAndNickname = d.bool(forKey: "show_both_username_and_nickname")
        showExperimentalFeatures = d.object(forKey: "showExperimentalFeatures") as? Bool ?? false
        littleTail = d.string(forKey: "little_tail") ?? ""
        autoSign = d.object(forKey: "auto_sign") as? Bool ?? false
        autoSignTime = d.string(forKey: "auto_sign_time") ?? "09:00"
        oksignSlowMode = d.object(forKey: "oksign_slow_mode") as? Bool ?? true
        oksignUseOfficialOksign = d.object(forKey: "oksign_use_official_oksign") as? Bool ?? true
        oksignFailAutoStop = d.object(forKey: "oksign_fail_auto_stop") as? Bool ?? true
        signDay = d.object(forKey: "sign_day") as? Int ?? -1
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

enum ForumFabFunction: String, CaseIterable {
    case post, refresh, hidden = "hide", top = "back_to_top"

    var label: String {
        switch self {
        case .post: return "发帖"
        case .refresh: return "刷新"
        case .hidden: return "隐藏"
        case .top: return "返回顶部"
        }
    }

    var icon: String {
        switch self {
        case .post: return "square.and.pencil"
        case .refresh: return "arrow.clockwise"
        case .hidden: return ""
        case .top: return "arrow.up.to.line"
        }
    }
}

func displayAccountName(username: String, nickname: String, showBoth: Bool) -> String {
    guard !nickname.isEmpty else { return username }
    guard showBoth, !username.isEmpty, username != nickname else { return nickname }
    return "\(nickname) (@\(username))"
}

/// 主题枚举（对应 Android `ThemeUtil` 的 theme 字符串集合 + arrays.xml）
enum AppTheme: String, CaseIterable, Identifiable {
    case tieba, blue, black, pink, red, purple
    case blueDark = "blue_dark"
    case greyDark = "grey_dark"
    case amoledDark = "amoled_dark"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .tieba: return "深海蓝"
        case .blue: return "清新蓝"
        case .black: return "高级黑"
        case .pink: return "少女粉"
        case .red: return "新年红"
        case .purple: return "星空紫"
        case .blueDark: return "静谧蓝"
        case .greyDark: return "深邃灰"
        case .amoledDark: return "纯黑"
        }
    }
    var isDark: Bool { rawValue.contains("dark") }
    var primaryHex: String {
        switch self {
        // 对齐 Android colors.xml：tieba=#4477E0；浅色主题 tieba/blue 同值；
        // 深色主题（blueDark/greyDark/amoledDark）primary 全部为贴吧蓝；
        // pink=#FF9A9E、red=#C51100、purple=#512DA8、black=#000000
        case .tieba, .blue, .blueDark, .greyDark, .amoledDark: return "#4477E0"
        case .black: return "#000000"
        case .pink: return "#FF9A9E"
        case .red: return "#C51100"
        case .purple: return "#512DA8"
        }
    }

    /// Theme swatches retain their original palette; content tint is resolved separately.
    var primary: Color { Color(hexString: primaryHex) }
}

/// 字体档位（对应 Android `AppFontSizeActivity` 的 6 档）
enum FontScaleOption {
    static let scales: [Double] = [0.80, 0.85, 0.90, 0.95, 1.00, 1.05, 1.10, 1.15, 1.20, 1.25, 1.30]
    static let labels = ["小", "较小", "标准", "较大", "大", "特大"]

    static func label(for scale: Double) -> String {
        if scale < 0.88 { return labels[0] }
        if scale < 0.98 { return labels[1] }
        if scale <= 1.02 { return labels[2] }
        if scale < 1.13 { return labels[3] }
        if scale < 1.23 { return labels[4] }
        return labels[5]
    }
}
