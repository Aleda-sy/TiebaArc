import Foundation
import Observation
import SwiftUI
import UIKit
import UserNotifications

/// 设置中心（对应 Android `SettingsPage` 及其子页）。
/// iOS 版合并为分组列表 + 子页面；写操作受安全模式约束（对齐 Android SafeModeInterceptor）。
struct SettingsView: View {
    @Bindable private var prefs = AppPreferences.shared
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showOnboarding = false

    private var regularColumnPresentation: RegularColumnSettingsPresentation {
        .resolve(horizontalSizeClass: horizontalSizeClass,
                 hasObservedRegularLayout: prefs.hasObservedRegularLayout)
    }

    var body: some View {
        Form {
            Section {
                TiebaRouteLink(value: AppRoute.settingsPage(.account), showsDisclosure: true) {
                    SettingsLabel("账号管理", systemImage: "person.crop.rectangle", tint: .blue)
                }
            }

            Section("安全") {
                Toggle(isOn: $prefs.safeMode) {
                    SettingsLabel("安全模式", systemImage: "shield.lefthalf.filled", tint: .green,
                                  subtitle: "阻止发帖、回复、点赞、关注等互动操作；签到不受影响")
                }
                .accessibilityIdentifier("settings.safeMode")
                Toggle(isOn: $prefs.skipReplyRiskWarning) {
                    SettingsLabel("不再提示回复风险", systemImage: "exclamationmark.bubble", tint: .orange,
                                  subtitle: "开启后，回复发送前不再显示账号风险提醒")
                }
                .accessibilityIdentifier("settings.skipReplyRiskWarning")
                Toggle(isOn: $prefs.incognitoMode) {
                    SettingsLabel("无痕模式（不记录浏览历史）", systemImage: "eye.slash", tint: .indigo)
                }
            }

            Section("外观") {
                TiebaRouteLink(value: AppRoute.settingsPage(.theme), showsDisclosure: true) {
                    SettingsLabel("主题设置", systemImage: "paintpalette", tint: .purple)
                }
                TiebaRouteLink(value: AppRoute.settingsPage(.font), showsDisclosure: true) {
                    SettingsLabel("字体大小（\(FontScaleOption.label(for: prefs.fontScale))）",
                                  systemImage: "textformat.size", tint: .indigo)
                }
                if regularColumnPresentation.showsOptions {
                    Picker(selection: $prefs.regularLandscapeColumns) {
                        ForEach(1...3, id: \.self) { count in Text("\(count) 栏").tag(count) }
                    } label: {
                        SettingsLabel(regularColumnPresentation.title(for: .landscape),
                                      systemImage: "rectangle.split.3x1", tint: .blue)
                    }
                    .accessibilityIdentifier("settings.regularLandscapeColumns")
                    Picker(selection: $prefs.regularPortraitColumns) {
                        ForEach(1...3, id: \.self) { count in Text("\(count) 栏").tag(count) }
                    } label: {
                        SettingsLabel(regularColumnPresentation.title(for: .portrait),
                                      systemImage: "rectangle.split.2x1", tint: .teal)
                    }
                    .accessibilityIdentifier("settings.regularPortraitColumns")
                }
            }

            Section("屏蔽") {
                TiebaRouteLink(value: AppRoute.settingsPage(.blockedUsers), showsDisclosure: true) {
                    SettingsLabel("黑名单", systemImage: "person.crop.circle.badge.minus", tint: .red)
                }
                TiebaRouteLink(value: AppRoute.settingsPage(.blockedKeywords), showsDisclosure: true) {
                    SettingsLabel("屏蔽词管理", systemImage: "text.badge.minus", tint: .orange)
                }
                Toggle(isOn: $prefs.hideBlockedContent) {
                    SettingsLabel("隐藏屏蔽占位行", systemImage: "line.3.horizontal.decrease.circle", tint: .gray,
                                  subtitle: "关闭时保留“已屏蔽”占位；开启后从列表中移除")
                }
                Toggle(isOn: $prefs.blockVideo) {
                    SettingsLabel("屏蔽视频帖", systemImage: "video.slash", tint: .purple)
                }
            }

            Section("签到") {
                TiebaRouteLink(value: AppRoute.settingsPage(.sign), showsDisclosure: true) {
                    SettingsLabel("一键签到", systemImage: "checkmark.seal", tint: .green)
                }
            }

            // 使用习惯（对齐 Android HabitSettingsPage）
            Section("使用习惯") {
                Toggle(isOn: $prefs.clipboardLinkDetectionEnabled) {
                    SettingsLabel("剪贴板链接检测", systemImage: "link", tint: .blue,
                                  subtitle: "检测到贴吧链接时显示一次粘贴打开提示")
                }
                Picker("帖子图片样式", selection: $prefs.postImageStyle) {
                    ForEach(PostImageStyle.allCases) { style in Text(style.title).tag(style) }
                }
                Picker(selection: $prefs.imageLoadMode) {
                    Text("智能加载").tag(0)
                    Text("全部原图").tag(1)
                    Text("全部不加载").tag(2)
                } label: {
                    SettingsLabel("图片加载", systemImage: "photo", tint: .blue)
                }
                Picker(selection: $prefs.watermarkType) {
                    Text("无水印").tag(0)
                    Text("用户名水印").tag(1)
                    Text("吧名水印").tag(2)
                } label: {
                    SettingsLabel("图片水印", systemImage: "drop", tint: .teal)
                }
                Picker(selection: $prefs.startPage) {
                    Text("发现").tag(0)
                    Text("进吧").tag(1)
                    Text("通知").tag(2)
                } label: {
                    SettingsLabel("启动首选页", systemImage: "house", tint: .indigo)
                }
                Toggle(isOn: $prefs.hideExplore) {
                    SettingsLabel("隐藏发现页", systemImage: "safari", tint: .blue)
                }
                Toggle(isOn: $prefs.hideForumIntroAndStat) {
                    SettingsLabel("隐藏吧简介和统计", systemImage: "chart.bar", tint: .teal)
                }
                Toggle(isOn: $prefs.showBothUsernameAndNickname) {
                    SettingsLabel("同时显示用户名和昵称", systemImage: "person.text.rectangle", tint: .indigo)
                }
                Toggle(isOn: $prefs.storeAutoLz) {
                    SettingsLabel("收藏贴自动只看楼主", systemImage: "person.crop.rectangle", tint: .orange)
                }
                Toggle(isOn: $prefs.storeAutoDesc) {
                    SettingsLabel("收藏贴自动倒序", systemImage: "arrow.down", tint: .purple)
                }
                Toggle(isOn: $prefs.showFollowedOnly) {
                    SettingsLabel("只推荐已关注的吧", systemImage: "heart", tint: .pink)
                }
                Toggle(isOn: $prefs.imageDarkenWhenNightMode) {
                    SettingsLabel("夜间模式压暗缩略图", systemImage: "moon", tint: .indigo)
                }
                Toggle(isOn: $prefs.showRecentForums) {
                    SettingsLabel("显示最近访问吧", systemImage: "clock", tint: .purple)
                }
            }

            Section("其他") {
                Toggle(isOn: $prefs.hideMedia) {
                    SettingsLabel("隐藏媒体（图片/视频）", systemImage: "photo.on.rectangle", tint: .blue)
                }
                NotificationPermissionButton()
                ClearCacheButton()
                TiebaRouteLink(value: AppRoute.settingsPage(.about), showsDisclosure: true) {
                    SettingsLabel("关于", systemImage: "info.circle", tint: .gray)
                }
                Button("重新运行设置向导") { showOnboarding = true }
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView()
                .preferredColorScheme(prefs.preferredColorScheme)
        }
    }
}

@MainActor
private struct NotificationPermissionButton: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var status: UNAuthorizationStatus?
    @State private var requesting = false

    var body: some View {
        Button {
            switch status {
            case .notDetermined:
                requesting = true
                Task {
                    _ = await NotifyScheduler.requestPermission()
                    await refresh()
                    requesting = false
                }
            default:
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }
        } label: {
            HStack {
                SettingsLabel("系统通知", systemImage: "bell.badge", tint: .red)
                Spacer()
                Text(statusLabel).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .disabled(status == nil || requesting)
        .task(id: scenePhase) { if scenePhase == .active { await refresh() } }
    }

    private var statusLabel: String {
        switch status {
        case .notDetermined: return "开启"
        case .denied: return "已关闭"
        case .authorized, .provisional, .ephemeral: return "已允许"
        default: return "读取中…"
        }
    }

    private func refresh() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard !Task.isCancelled else { return }
        status = settings.authorizationStatus
    }
}

// MARK: - 清除图片缓存（对应 Android MoreSettingsPage 清除图片缓存）

@MainActor
struct ClearCacheButton: View {
    @State private var cacheSize: String = ""
    @State private var clearing = false
    @State private var cleared = false

    private static func calculateSize() async -> String {
        let imageBytes = (try? await KingfisherManager.shared.cache.diskStorageSize) ?? 0
        let originalBytes = (try? await PhotoImageCache.original.diskStorageSize) ?? 0
        var bytes = Int64(clamping: imageBytes) + Int64(clamping: originalBytes) + Int64(URLCache.shared.currentDiskUsage)
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("emoticon", isDirectory: true)
        if let dir, let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) {
            for f in files {
                bytes += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.1f KB", Double(bytes) / 1024) }
        return String(format: "%.1f MB", Double(bytes) / (1024 * 1024))
    }

    var body: some View {
        Button {
            clearing = true
            Task {
                URLCache.shared.removeAllCachedResponses()
                EmoticonManager.shared.clearImageCache()
                await KingfisherManager.shared.cache.clearCache()
                await PhotoImageCache.original.clearCache()
                cacheSize = await Self.calculateSize()
                cleared = true
                clearing = false
            }
        } label: {
            HStack {
                SettingsLabel("清除图片缓存", systemImage: "trash", tint: .orange)
                Spacer()
                if clearing {
                    ProgressView()
                } else if cleared {
                    Text("清除成功").font(.footnote).foregroundStyle(.green)
                } else {
                    Text(cacheSize.isEmpty ? "计算中…" : "当前共有缓存 \(cacheSize)")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .disabled(clearing)
        .task {
            let size = await Self.calculateSize()
            if !Task.isCancelled, !clearing, !cleared { cacheSize = size }
        }
    }
}

// MARK: - 主题设置（对应 Android AppThemePage 的 iOS 精简版）

struct ThemeSettingsView: View {
    @Bindable private var prefs = AppPreferences.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Form {
            Section("外观模式") {
                Picker(selection: $prefs.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                } label: {
                    SettingsLabel("外观", systemImage: "circle.lefthalf.filled", tint: .indigo)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("settings.appearanceMode")
            }

            Section("主色") {
                HStack(spacing: 0) {
                    ForEach(AppTheme.presets) { theme in
                        Button {
                            prefs.selectAccentTheme(theme)
                        } label: {
                            Image(systemName: "circle.fill")
                                .font(.system(size: 30))
                                .foregroundStyle(theme.primary)
                                .overlay {
                                    Circle().stroke(.secondary.opacity(0.5), lineWidth: 1)
                                        .frame(width: 30, height: 30)
                                    if prefs.customPrimaryColor.isEmpty && prefs.theme == theme.rawValue {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(theme.displayName)
                        .accessibilityAddTraits(prefs.customPrimaryColor.isEmpty && prefs.theme == theme.rawValue
                                                ? .isSelected : [])
                    }
                }
                .accessibilityIdentifier("settings.accentPresets")
                ColorPicker(selection: Binding(
                    get: { Color(hexString: prefs.customPrimaryColor.isEmpty
                        ? (AppTheme(rawValue: prefs.theme) ?? .tieba).primaryHex : prefs.customPrimaryColor) },
                    set: { color in
                        if let hex = color.hexRGB { prefs.customPrimaryColor = hex }
                    }), supportsOpacity: false) {
                    SettingsLabel("自选颜色", systemImage: "paintpalette", tint: .purple)
                }
                .accessibilityIdentifier("settings.customAccent")
                LabeledContent("当前主色") {
                    Text(prefs.resolvedAccentHex(for: colorScheme))
                        .monospaced()
                        .foregroundStyle(prefs.resolvedAccentColor(for: colorScheme))
                }
                Button {
                    prefs.selectAccentTheme(.tieba)
                } label: {
                    SettingsLabel("恢复默认主色", systemImage: "arrow.counterclockwise", tint: .gray)
                }
            }
        }
        .navigationTitle("主题设置")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 字体大小（对应 Android AppFontSizeActivity 六档）

struct FontScaleView: View {
    @Bindable private var prefs = AppPreferences.shared

    var body: some View {
        Form {
            Section {
                ForEach(FontScaleOption.scales, id: \.self) { scale in
                    Button {
                        prefs.fontScale = scale
                    } label: {
                        HStack {
                            SettingsIconBadge(systemImage: "textformat.size", tint: .indigo)
                            Text(FontScaleOption.label(for: scale))
                                .font(.system(size: 16 * scale))
                            Spacer()
                            if abs(prefs.fontScale - scale) < 0.001 {
                                Image(systemName: "checkmark").foregroundStyle(.blue)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                }
            } footer: {
                Text("预览：贴吧是一个基于兴趣的社区。当前缩放 \(Int(prefs.fontScale * 100))%")
                    .font(.system(size: 15 * prefs.fontScale))
            }
        }
        .navigationTitle("字体大小")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 一键签到设置（对应 Android OKSignSettingsPage）

struct OKSignSettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Bindable private var prefs = AppPreferences.shared
    @State private var notificationRequestInFlight = false
    @State private var showNotificationPermissionAlert = false
    @State private var awaitingNotificationSettings = false
    private var manager: SignInManager { appState.signInManager }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $prefs.autoSign) {
                    SettingsLabel("前台自动补签", systemImage: "calendar.badge.checkmark", tint: .green)
                }
                if prefs.autoSign {
                    DatePicker(selection: Binding(
                        get: { Self.time(from: prefs.autoSignTime) },
                        set: { prefs.autoSignTime = Self.string(from: $0) }),
                        displayedComponents: .hourAndMinute) {
                        SettingsLabel("每日补签时间", systemImage: "clock", tint: .blue)
                    }
                }
            } header: {
                Text("自动签到")
            } footer: {
                Text("打开或回到 App 前台时，若已过设定时间且当天未完成签到，将自动补签；不在系统后台定时启动。")
            }

            Section("签到行为") {
                Toggle(isOn: $prefs.oksignSlowMode) {
                    SettingsLabel("慢速模式（每吧随机 3.5-8s，更安全）", systemImage: "speedometer", tint: .teal)
                }
                Toggle(isOn: $prefs.oksignUseOfficialOksign) {
                    SettingsLabel("使用批量签到接口（msign）", systemImage: "square.stack.3d.up", tint: .blue)
                }
                Toggle(isOn: $prefs.oksignFailAutoStop) {
                    SettingsLabel("失败自动停止", systemImage: "stop.circle", tint: .red)
                }
            }

            Section {
                Toggle(isOn: $prefs.oksignBackgroundKeepAlive) {
                    SettingsLabel("后台保活", systemImage: "waveform",
                                  tint: .indigo,
                                  subtitle: "签到期间播放静音音频，不打断其他 App 的音乐或播客")
                }
                .disabled(manager.isRunning)
                .accessibilityIdentifier("sign.backgroundKeepAlive")

                Toggle(isOn: completionNotificationBinding) {
                    SettingsLabel("签到完成通知", systemImage: "bell.badge",
                                  tint: .orange,
                                  subtitle: "静音送达横幅，可前往系统设置管理权限")
                }
                .disabled(notificationRequestInFlight)
                .accessibilityIdentifier("sign.completionNotification")
            } header: {
                Text("后台与通知")
            } footer: {
                Text("默认仅使用系统允许的短暂后台时间。开启后台保活后，仅在签到执行期间以静音音频保活，不打断其他音频播放，签到结束立即释放。签到完成通知默认关闭；开启后仅在已获通知权限时静默送达。")
            }

            Section {
                Button {
                    appState.startSignIn()
                } label: {
                    HStack {
                        SettingsLabel("立即一键签到", systemImage: "checkmark.seal", tint: .green)
                        Spacer()
                        if manager.isRunning { ProgressView() }
                    }
                }
                .disabled(manager.isRunning || !appState.isLoggedIn)
                .accessibilityIdentifier("sign.start")
                if !appState.isLoggedIn {
                    Text("请先登录").font(.footnote).foregroundStyle(.secondary)
                }
                if let progress = manager.progress, !progress.finished {
                    Text(progress.stage).font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("sign.progress")
                }
                if let progress = manager.progress, progress.total > 0 {
                    if manager.isRunning {
                        ProgressView(value: Double(progress.signedCount), total: Double(progress.total))
                    }
                    Text("已处理 \(progress.signedCount)/\(progress.total) · 成功 \(progress.successCount) · 跳过 \(progress.skippedCount) · 失败 \(progress.failureCount)")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if manager.isRunning {
                    Button("停止签到", role: .destructive) { manager.stop() }
                        .accessibilityIdentifier("sign.cancel")
                }
                if let resultText = manager.resultText {
                    Text(resultText).font(.footnote)
                        .accessibilityIdentifier("sign.result")
                }
            } footer: {
                Text("关闭此页后签到会继续，再次进入可查看进度。安全模式不影响签到。")
            }
        }
        .navigationTitle("一键签到")
        .navigationBarTitleDisplayMode(.inline)
        .alert("无法开启签到完成通知", isPresented: $showNotificationPermissionAlert) {
            Button("打开系统设置") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    awaitingNotificationSettings = true
                    openURL(url)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("系统通知权限尚未开启，签到仍可正常使用。")
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await syncNotificationPermission()
        }
    }

    private var completionNotificationBinding: Binding<Bool> {
        Binding(get: { prefs.oksignCompletionNotification },
                set: { enabled in
                    guard enabled else {
                        prefs.oksignCompletionNotification = false
                        return
                    }
                    guard !notificationRequestInFlight else { return }
                    notificationRequestInFlight = true
                    Task {
                        let granted = await NotifyScheduler.requestPermissionIfNeeded()
                        prefs.oksignCompletionNotification = granted
                        notificationRequestInFlight = false
                        if !granted { showNotificationPermissionAlert = true }
                    }
                })
    }

    private func syncNotificationPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard !Task.isCancelled else { return }
        let authorized = SignInNotificationPolicy.decision(
            for: settings.authorizationStatus
        ) == .authorized
        if authorized {
            if awaitingNotificationSettings {
                prefs.oksignCompletionNotification = true
            }
            awaitingNotificationSettings = false
        } else if prefs.oksignCompletionNotification || awaitingNotificationSettings {
            prefs.oksignCompletionNotification = false
            awaitingNotificationSettings = false
        }
    }

    private static func time(from s: String) -> Date {
        let parts = s.split(separator: ":").compactMap { Int($0) }
        var c = DateComponents(); c.hour = parts.first ?? 9; c.minute = parts.count > 1 ? parts[1] : 0
        return Calendar.current.date(from: c) ?? Date()
    }

    private static func string(from d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 9, c.minute ?? 0)
    }
}

// MARK: - 屏蔽列表（对应 Android BlockListPage + BlockManager）

@MainActor
struct BlockListPage: View {
    enum Kind { case users, keywords }

    let kind: Kind
    @ObservedObject private var blockManager = BlockManager.shared
    @State private var newKeyword = ""
    @State private var isRegex = false
    @State private var invalidKeyword = false

    private var entries: [BlockManager.Block] {
        blockManager.blackList.filter { $0.type == (kind == .users ? BlockManager.typeUser : BlockManager.typeKeyword) }
    }

    var body: some View {
        Form {
            if kind == .keywords {
            Section("添加屏蔽词") {
                HStack(spacing: 12) {
                    SettingsIconBadge(systemImage: "text.badge.minus", tint: .orange)
                    TextField("关键词（多个用空格分隔）", text: $newKeyword)
                }
                Toggle(isOn: $isRegex) {
                    SettingsLabel("按正则匹配", systemImage: "curlybraces", tint: .purple)
                }
                Button {
                    let kws = isRegex ? [newKeyword] : newKeyword.split(whereSeparator: \.isWhitespace).map(String.init)
                    if blockManager.add(category: BlockManager.categoryBlackList, keywords: kws, isRegex: isRegex) {
                        newKeyword = ""
                    } else {
                        invalidKeyword = true
                    }
                } label: {
                    SettingsLabel("添加", systemImage: "plus", tint: .green)
                }
                .disabled(newKeyword.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            }

            Section(kind == .users ? "已拉黑用户" : "屏蔽词") {
                if entries.isEmpty {
                    Text("暂无").foregroundStyle(.secondary)
                }
                ForEach(entries) { b in
                    row(b)
                }
            }

            if kind == .users {
                Section("屏蔽的贴吧") {
                    let forums = blockManager.blackList.filter { $0.type == BlockManager.typeForum }
                    if forums.isEmpty { Text("暂无").foregroundStyle(.secondary) }
                    ForEach(forums) { row($0) }
                }
            }

            let legacy = blockManager.whiteList.filter { $0.type == (kind == .users ? BlockManager.typeUser : BlockManager.typeKeyword) }
            if !legacy.isEmpty {
                Section("旧版白名单（不再生效）") { ForEach(legacy) { row($0) } }
            }
        }
        .navigationTitle(kind == .users ? "黑名单" : "屏蔽词管理")
        .navigationBarTitleDisplayMode(.inline)
        .alert("屏蔽词或正则表达式无效", isPresented: $invalidKeyword) {
            Button("确定", role: .cancel) { }
        }
    }

    @ViewBuilder
    private func row(_ b: BlockManager.Block) -> some View {
        HStack {
            SettingsIconBadge(systemImage: b.type == BlockManager.typeForum ? "square.grid.2x2" :
                                (b.type == BlockManager.typeUser ? "person.crop.circle" : "text.badge.minus"),
                              tint: b.type == BlockManager.typeKeyword ? .orange : .red)
            VStack(alignment: .leading, spacing: 2) {
                let name = b.keywords?.joined(separator: " ") ?? b.username ?? ""
                Text(b.type == BlockManager.typeForum ? forumDisplayName(name) : name).font(.subheadline)
                Text(b.type == BlockManager.typeForum ? "贴吧" :
                        (b.type == BlockManager.typeUser ? (b.uid ?? "用户") : (b.isRegex ? "正则" : "关键词")))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Button(role: .destructive) {
                blockManager.remove(id: b.id)
            } label: {
                Image(systemName: "trash")
            }
        }
    }
}

// MARK: - 账号管理（对应 Android AccountManagePage：多账号切换/新增/退出/复制BDUSS/小尾巴）

struct AccountManageView: View {
    @Environment(AppState.self) private var appState
    @State private var showLogin = false
    @State private var showTailEditor = false
    @State private var tailDraft = ""
    @Bindable private var prefs = AppPreferences.shared

    var body: some View {
        Form {
            if !appState.allAccounts.isEmpty {
                Section("账号") {
                    ForEach(appState.allAccounts, id: \.uid) { acc in
                        Button {
                            appState.switchAccount(uid: acc.uid)
                        } label: {
                            HStack(spacing: 12) {
                                AvatarView(url: acc.avatarURL, size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(acc.name).foregroundStyle(.primary)
                                    Text("UID: \(acc.uid)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if acc.uid == appState.account?.uid {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.blue)
                                }
                            }
                        }
                    }
                }
            }

            if let account = appState.account {
                Section("当前账号") {
                    Button {
                        UIPasteboard.general.string = account.bduss
                    } label: {
                        SettingsLabel("复制 BDUSS", systemImage: "doc.on.doc", tint: .blue)
                    }
                    // 修改用户名（Android AccountManagePage：跳百度网页）
                    TiebaRouteLink(value: AppRoute.settingsPage(.changeUsername), showsDisclosure: true) {
                        SettingsLabel("修改用户名", systemImage: "person.text.rectangle", tint: .indigo)
                    }
                }
                Section("小尾巴") {
                    Button {
                        tailDraft = prefs.littleTail
                        showTailEditor = true
                    } label: {
                        HStack {
                            SettingsLabel("修改小尾巴", systemImage: "signature", tint: .teal)
                            Spacer()
                            Text(prefs.littleTail.isEmpty ? "未设置" : prefs.littleTail)
                                .font(.caption).foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                Section {
                    Button(role: .destructive) {
                        appState.logout()
                    } label: {
                        SettingsLabel("退出当前账号", systemImage: "rectangle.portrait.and.arrow.right", tint: .red)
                    }
                }
            }

            Section {
                Button {
                    showLogin = true
                } label: {
                    SettingsLabel("添加账号", systemImage: "person.crop.circle.badge.plus", tint: .green)
                }
            }
        }
        .navigationTitle("账号管理")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showLogin) { LoginView() }
        .alert("修改小尾巴", isPresented: $showTailEditor) {
            TextField("小尾巴内容", text: $tailDraft)
            Button("保存") { prefs.littleTail = tailDraft.trimmingCharacters(in: .whitespacesAndNewlines) }
            Button("取消", role: .cancel) { }
        } message: {
            Text("小尾巴会附加在回复内容末尾，留空可关闭。")
        }
    }
}

// MARK: - 关于

struct AboutView: View {
    @Environment(AppState.self) private var appState
    private var updater: AboutUpdateModel { appState.aboutUpdater }
    @State private var showShare = false

    var body: some View {
        Form {
            Section {
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        Image("TiebaArcAboutIcon")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Text("TiebaArc").font(.headline)
                        Text(versionText).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            } footer: {
                Text("基于 SwiftUI 与 UIKit 构建的 iOS / iPadOS 原生第三方百度贴吧客户端")
            }

            Section("版本与更新") {
                Button {
                    Task { await updater.check(currentVersion: AboutVersion.installed) }
                } label: {
                    if updater.isChecking {
                        Label("正在检查更新…", systemImage: "arrow.clockwise")
                    } else {
                        Label("检查更新", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(updater.isChecking)

                if let message = updater.statusMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if let release = updater.release, release.ipaURL != nil {
                    Button {
                        Task {
                            await updater.downloadIPA()
                            if updater.downloadedIPAURL != nil { showShare = true }
                        }
                    } label: {
                        if updater.isDownloading {
                            Label("正在下载 IPA…", systemImage: "arrow.down.circle")
                        } else {
                            Label("下载并分享最新 IPA", systemImage: "square.and.arrow.down")
                        }
                    }
                    .disabled(updater.isDownloading)
                }

                Link(destination: releasesURL) {
                    SettingsLabel("在 GitHub Releases 查看下载", systemImage: "arrow.up.right.square", tint: .blue)
                }
            }

            Section("开源项目信息") {
                Link(destination: projectURL) {
                    SettingsLabel("Tesget512/TiebaArc", systemImage: "chevron.left.forwardslash.chevron.right", tint: .blue)
                }
                Link(destination: developerURL) {
                    SettingsLabel("开发者 · Tesget512", systemImage: "person.crop.circle", tint: .indigo)
                }
                Link(destination: licenseURL) {
                    SettingsLabel("GNU GPL v3.0 开源协议", systemImage: "doc.text", tint: .green)
                }
            }

            Section("贡献者") {
                SettingsLabel("Codex · 开发协作", systemImage: "terminal", tint: .indigo)
            }

            Section("致谢") {
                Link(destination: URL(string: "https://github.com/Aur5411/TiebaApp")!) {
                    SettingsLabel("Aur5411/TiebaApp", systemImage: "heart", tint: .pink)
                }
                Link(destination: URL(string: "https://github.com/HuanCheng65/TiebaLite")!) {
                    SettingsLabel("HuanCheng65/TiebaLite", systemImage: "heart", tint: .pink)
                }
                Link(destination: URL(string: "https://github.com/makise2060/FluxTie")!) {
                    SettingsLabel("makise2060/FluxTie", systemImage: "heart", tint: .pink)
                }
                Link(destination: URL(string: "https://github.com/n0099/tbclient.protobuf")!) {
                    SettingsLabel("n0099/tbclient.protobuf", systemImage: "curlybraces", tint: .indigo)
                }
                Link(destination: URL(string: "https://github.com/infinityf4p/TiebaPure-iOS")!) {
                    SettingsLabel("infinityf4p/TiebaPure-iOS", systemImage: "iphone", tint: .blue)
                }
                Link(destination: URL(string: "https://github.com/affaan-m/ECC")!) {
                    SettingsLabel("ECC · Liquid Glass reference", systemImage: "square.stack.3d.up", tint: .cyan)
                }
                Link(destination: URL(string: "https://github.com/onevcat/Kingfisher")!) {
                    SettingsLabel("Kingfisher · MIT", systemImage: "photo", tint: .orange)
                }
                Link(destination: URL(string: "https://github.com/apple/swift-protobuf")!) {
                    SettingsLabel("SwiftProtobuf · Apache-2.0", systemImage: "shippingbox", tint: .green)
                }
            }
        }
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showShare) {
            if let fileURL = updater.downloadedIPAURL {
                IPAActivitySheet(fileURL: fileURL)
            }
        }
    }

    private var versionText: String {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "v\(AboutVersion.installed) (\(build))"
    }

    private var projectURL: URL { URL(string: "https://github.com/Tesget512/TiebaArc")! }
    private var developerURL: URL { URL(string: "https://github.com/Tesget512")! }
    private var licenseURL: URL { URL(string: "https://www.gnu.org/licenses/gpl-3.0.html")! }
    private var releasesURL: URL { URL(string: "https://github.com/Tesget512/TiebaArc/releases")! }
}

// MARK: - 颜色扩展（主题自定义主色用）

extension Color {
    fileprivate var hexRGB: String? {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        guard UIColor(self).getRed(&red, green: &green, blue: &blue, alpha: nil) else { return nil }
        func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    init(hexString: String) {
        var hex = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        var value: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

// MARK: - About page release updates

struct AboutVersion: Equatable {
    static var installed: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    let rawValue: String

    var isNumeric: Bool {
        let parts = rawValue.split(separator: ".", omittingEmptySubsequences: false)
        return !parts.isEmpty && parts.allSatisfy { part in
            !part.isEmpty && part.utf8.allSatisfy { (48...57).contains($0) } && Int(part) != nil
        }
    }

    private var components: [Int] {
        rawValue.split(separator: ".").compactMap { Int($0) }
    }

    init(_ value: String) {
        rawValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^v", with: "", options: .regularExpression)
    }

    func compare(to other: AboutVersion) -> ComparisonResult {
        let left = components
        let right = other.components
        for index in 0..<max(left.count, right.count) {
            let lhs = index < left.count ? left[index] : 0
            let rhs = index < right.count ? right[index] : 0
            if lhs != rhs { return lhs < rhs ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }
}

struct AboutRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let downloadURL: URL

        enum CodingKeys: String, CodingKey {
            case name
            case downloadURL = "browser_download_url"
        }
    }

    let tagName: String
    let pageURL: URL
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case pageURL = "html_url"
        case assets
    }

    var version: AboutVersion { AboutVersion(tagName) }

    func shouldPrompt(currentVersion: String, ignoredVersion: String) -> Bool {
        let current = AboutVersion(currentVersion)
        guard version.isNumeric, current.isNumeric,
              version.compare(to: current) == .orderedDescending else { return false }
        let ignored = AboutVersion(ignoredVersion)
        return !ignored.isNumeric || version.compare(to: ignored) != .orderedSame
    }

    var ipaURL: URL? {
        assets.first(where: {
            $0.name.hasPrefix("TiebaArc-") && $0.name.hasSuffix("-adhoc.ipa")
        })?.downloadURL ?? assets.first(where: { $0.name.lowercased().hasSuffix(".ipa") })?.downloadURL
    }
}

@MainActor
@Observable
final class AboutUpdateModel {
    private(set) var release: AboutRelease?
    private(set) var isChecking = false
    private(set) var isDownloading = false
    private(set) var statusMessage: String?
    private(set) var downloadedIPAURL: URL?

    private let session: URLSession
    private let releaseEndpoint = URL(string: "https://api.github.com/repos/Tesget512/TiebaArc/releases/latest")!

    init(session: URLSession = .shared) {
        self.session = session
    }

    @discardableResult
    func check(currentVersion: String, reportsStatus: Bool = true) async -> AboutRelease? {
        guard !isChecking else { return nil }
        isChecking = true
        defer { isChecking = false }

        do {
            var request = URLRequest(url: releaseEndpoint, timeoutInterval: 15)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("TiebaArc iOS app", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await session.data(for: request)
            try Task.checkCancellation()
            guard let response = response as? HTTPURLResponse else {
                throw AboutUpdateError.invalidResponse
            }
            guard response.statusCode != 404 else {
                release = nil
                if reportsStatus { statusMessage = "暂无已发布版本" }
                return nil
            }
            guard (200..<300).contains(response.statusCode) else {
                throw AboutUpdateError.httpStatus(response.statusCode)
            }

            let result = try JSONDecoder().decode(AboutRelease.self, from: data)
            release = result
            if reportsStatus {
                let message: String
                switch AboutVersion(currentVersion).compare(to: result.version) {
                case .orderedAscending:
                    message = "发现新版本 v\(result.version.rawValue)"
                case .orderedDescending:
                    message = "当前版本高于最新公开版本 (v\(result.version.rawValue))"
                case .orderedSame:
                    message = "当前已是最新版本 (v\(currentVersion))"
                }
                statusMessage = result.ipaURL == nil ? message + "，该版本暂无 IPA 附件" : message
            }
            return result
        } catch {
            if reportsStatus, !Task.isCancelled {
                statusMessage = "检查更新失败：\(error.localizedDescription)"
            }
            return nil
        }
    }

    func downloadIPA() async {
        guard !isDownloading, let release, let ipaURL = release.ipaURL else { return }
        isDownloading = true
        downloadedIPAURL = nil
        defer { isDownloading = false }

        do {
            let (temporaryURL, response) = try await session.download(from: ipaURL)
            guard let response = response as? HTTPURLResponse,
                  (200..<300).contains(response.statusCode) else {
                throw AboutUpdateError.downloadFailed
            }

            let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("TiebaArc/Downloads", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let destination = directory.appendingPathComponent("TiebaArc-v\(release.version.rawValue).ipa")
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporaryURL, to: destination)
            downloadedIPAURL = destination
            statusMessage = "IPA 已下载，可通过分享面板交给侧载工具"
        } catch {
            statusMessage = "下载失败：\(error.localizedDescription)"
        }
    }
}

private enum AboutUpdateError: LocalizedError {
    case invalidResponse
    case httpStatus(Int)
    case downloadFailed

    var errorDescription: String? {
        switch self {
        case .invalidResponse: "GitHub 返回了无效响应"
        case .httpStatus(let status): "GitHub 请求失败 (HTTP \(status))"
        case .downloadFailed: "下载服务器返回了无效响应"
        }
    }
}

struct IPAActivitySheet: UIViewControllerRepresentable {
    let fileURL: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.sourceView = controller.view
            popover.sourceRect = CGRect(x: controller.view.bounds.midX, y: controller.view.bounds.midY,
                                        width: 1, height: 1)
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
