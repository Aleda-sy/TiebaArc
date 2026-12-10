import SwiftUI
import UIKit

enum OnboardingFlowPolicy {
    static func shouldDismissPresentedDuringAccountReset(isOnboardingPresented: Bool) -> Bool {
        !isOnboardingPresented
    }

    static func stepAfterManualContinue(currentStep: Int) -> Int {
        min(currentStep + 1, 1)
    }
}

@MainActor
struct OnboardingView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.tiebaWindowSize) private var windowSize
    @Bindable private var prefs = AppPreferences.shared
    @State private var step = 0
    @State private var showLogin = false

    private let accent = Color(hexString: AppTheme.tieba.primaryHex)

    private var orientation: WideLayoutOrientation {
        WideLayoutOrientation.resolve(windowSize: windowSize)
    }

    private var currentRegularColumns: Int {
        prefs.regularColumns(for: orientation)
    }

    private var contentMaxWidth: CGFloat {
        (step == 1 && horizontalSizeClass == .regular && currentRegularColumns >= 2) ? 900 : 620
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                ScrollView(showsIndicators: false) {
                    Group {
                        if step == 0 { loginStep } else { preferencesStep }
                    }
                    .frame(maxWidth: contentMaxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.horizontal, 22)
                    .padding(.top, step == 0 ? 28 : 18)
                    .padding(.bottom, 20)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { footer }
            .background(Color(uiColor: .systemBackground))
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showLogin) {
                LoginView()
                    .preferredColorScheme(prefs.preferredColorScheme)
            }
        }
        .observeTiebaWindowSize()
        .preferredColorScheme(prefs.preferredColorScheme)
        .onAppear { AppAppearanceBridge.apply(prefs.appearanceMode) }
        .onChange(of: prefs.appearanceMode) { _, mode in
            AppAppearanceBridge.apply(mode)
        }
    }

    private var header: some View {
        VStack(spacing: 24) {
            ZStack {
                Text("开始使用 TiebaArc")
                    .font(.headline.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .allowsHitTesting(false)
                HStack {
                    Spacer()
                    Button { complete() } label: {
                        Text("跳过")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                    }
                    .foregroundStyle(.primary)
                    .floatingButtonStyle()
                    .accessibilityIdentifier("onboarding.skip")
                }
            }
            HStack(spacing: 8) {
                Capsule().fill(accent).frame(height: 3)
                Capsule().fill(accent.opacity(step == 1 ? 1 : 0.22)).frame(height: 3)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("第 \(step + 1) 步，共 2 步")
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    private var loginStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            onboardingMark

            VStack(alignment: .leading, spacing: 12) {
                Text("贴吧阅读，从这里开始")
                    .font(.system(size: 27, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                Text("登录后可查看关注的贴吧、同步收藏，并使用签到等账号功能。你也可以先浏览，之后再登录。")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if appState.isLoggedIn {
                Label("已登录：\(appState.account?.name ?? "贴吧账号")", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
            } else {
                Button { showLogin = true } label: {
                    Label("登录百度贴吧账号", systemImage: "person.crop.circle.fill")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .floatingButtonStyle(prominent: true)
                .tint(accent)
                .accessibilityIdentifier("onboarding.login")
            }
            Spacer(minLength: 24)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var preferencesStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 0) {
                Toggle("安全模式", isOn: $prefs.safeMode)
                    .font(.body.weight(.medium))
                    .padding(.vertical, 12)
                Text("开启后会拦截发帖、回帖、点赞等写操作；浏览和签到不受影响。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 1)
                    .padding(.bottom, 12)

                Divider()
                preferenceRow("外观") {
                    Picker("外观", selection: $prefs.appearanceMode) {
                        ForEach(AppearanceMode.allCases) { mode in Text(mode.label).tag(mode) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("onboarding.appearance")
                }
                Divider()
                preferenceRow("全局字号：\(FontScaleOption.label(for: prefs.fontScale))") {
                    Picker("全局字号", selection: $prefs.fontScale) {
                        ForEach(Array(zip(FontScaleOption.scales, FontScaleOption.labels)), id: \.0) { scale, label in
                            Text(label).tag(scale)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("onboarding.fontScale")
                }
                if PromotionCapability.showsSetting {
                    Divider()
                    Toggle("强制120Hz刷新率", isOn: $prefs.forceHighRefreshRate)
                        .font(.body.weight(.medium))
                        .padding(.vertical, 10)
                        .accessibilityIdentifier("onboarding.forceHighRefreshRate")
                    Text("在支持 ProMotion 的 iPhone 上持续请求最高刷新率；会增加耗电，系统仍可能因低电量或温度自动降帧。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 10)
                }
                Divider()
                preferenceRow("帖子图片") {
                    Picker("帖子图片", selection: $prefs.postImageStyle) {
                        Text("默认大图").tag(PostImageStyle.fullWidth)
                        Text("紧凑缩略图").tag(PostImageStyle.compactGrid)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("onboarding.imageStyle")
                }
                Divider()
                Toggle("吧名层级显示", isOn: $prefs.showFeedForumNameHierarchy)
                    .font(.body.weight(.medium))
                    .padding(.vertical, 10)
                    .accessibilityIdentifier("onboarding.feedForumNameHierarchy")
                Text("开启后首页帖子会以吧名和吧信息作为主视觉，不显示作者与时间。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 10)
                if horizontalSizeClass == .regular {
                    Divider()
                    preferenceRow("帖子列表栏数（\(orientation.title)）") {
                        Picker("帖子列表栏数", selection: Binding(
                            get: { prefs.regularColumns(for: orientation) },
                            set: { prefs.setRegularColumns($0, for: orientation) }
                        )) {
                            ForEach(1...3, id: \.self) { count in
                                Text("\(count) 栏").tag(count)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("onboarding.columns")
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 2)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))

            VStack(alignment: .leading, spacing: 10) {
                Text("预览")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                if horizontalSizeClass == .regular && currentRegularColumns >= 2 {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top),
                                       count: currentRegularColumns),
                        spacing: 12
                    ) {
                        ForEach(0..<currentRegularColumns, id: \.self) { index in
                            samplePost(variant: index)
                        }
                    }
                } else {
                    samplePost(variant: 0)
                }
            }
        }
    }

    private func preferenceRow<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.body.weight(.medium))
            content()
        }
        .padding(.vertical, 10)
    }

    private func samplePost(variant: Int) -> some View {
        let items: [(author: String, forum: String, time: String, title: String, body: String, replies: String, likes: String)] = [
            ("像素拾光", "摄影日常", "2小时前", "傍晚散步时遇见一片刚好的云", "没有刻意寻找风景，只是停下来等了一会儿。", "12", "8"),
            ("林间来信", "桌面改造", "3小时前", "把常用物品留在手边后清爽很多", "减少视觉干扰，阅读更专注。", "6", "19"),
            ("晨光笔记", "摄影日常", "5小时前", "周末带着定焦逛了一趟老街", "光线柔和的时候，随手一拍也很耐看。", "9", "24")
        ]
        let item = items[variant % items.count]
        return VStack(alignment: .leading, spacing: 8) {
            if prefs.showFeedForumNameHierarchy {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(accent.opacity(0.16))
                        .frame(width: 38, height: 38)
                        .overlay {
                            Image(systemName: "bubble.left.and.bubble.right.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(accent)
                        }
                    Text(item.forum)
                        .font(.headline.weight(.semibold))
                        .lineLimit(1)
                }
            }
            if !prefs.showFeedForumNameHierarchy {
                HStack(spacing: 8) {
                    Circle()
                        .fill(accent)
                        .frame(width: 26, height: 26)
                    (Text(item.author).fontWeight(.semibold)
                        + Text(" · \(item.forum)").foregroundColor(.secondary))
                        .font(.caption)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer()
                    Text(item.time).font(.caption2).foregroundStyle(.secondary)
                }
            }
            Text(item.title)
                .font(.system(size: 16 * CGFloat(prefs.fontScale), weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text(item.body)
                .font(.system(size: 14 * CGFloat(prefs.fontScale)))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            previewImages
            HStack(spacing: 18) {
                Label(item.replies, systemImage: "bubble.left")
                Label(item.likes, systemImage: "hand.thumbsup")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder
    private var previewImages: some View {
        if prefs.postImageStyle == .compactGrid {
            HStack(spacing: 7) {
                landscapeTile
                landscapeTile
            }
        } else {
            landscapeTile.frame(height: 148)
        }
    }

    private var landscapeTile: some View {
        RoundedRectangle(cornerRadius: 13, style: .continuous)
            .fill(LinearGradient(colors: [Color(red: 0.16, green: 0.58, blue: 0.67),
                                          Color(red: 0.37, green: 0.67, blue: 0.74),
                                          Color(red: 0.82, green: 0.53, blue: 0.34)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(alignment: .topTrailing) {
                Circle().fill(.white.opacity(0.48)).frame(width: 40, height: 40).padding(18)
            }
            .overlay(alignment: .bottom) {
                Capsule().fill(.white.opacity(0.18)).frame(height: 26).padding(.horizontal, 28).padding(.bottom, 14)
            }
            .frame(maxWidth: .infinity)
            .frame(height: prefs.postImageStyle == .compactGrid ? 92 : nil)
            .clipped()
            .accessibilityHidden(true)
    }

    private var footer: some View {
        HStack {
            FloatingControlGroup(spacing: 12) {
                HStack(spacing: 12) {
                    if step == 1 {
                        Button { step = 0 } label: {
                            Label("上一步", systemImage: "chevron.left")
                                .font(.body.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                        }
                        .foregroundStyle(.primary)
                        .floatingButtonStyle()
                        .accessibilityIdentifier("onboarding.previous")
                        Spacer()
                        Button { complete() } label: {
                            Label("完成设置", systemImage: "checkmark")
                                .font(.body.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                        }
                        .floatingButtonStyle(prominent: true)
                        .tint(accent)
                        .accessibilityIdentifier("onboarding.primaryAction")
                    } else {
                        Spacer()
                        Button { step = OnboardingFlowPolicy.stepAfterManualContinue(currentStep: step) } label: {
                            Text(appState.isLoggedIn ? "下一步" : "暂不登录，继续")
                                .font(.body.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                        }
                        .floatingButtonStyle(prominent: true)
                        .tint(accent)
                        .accessibilityIdentifier("onboarding.continue")
                    }
                }
            }
            .frame(maxWidth: contentMaxWidth)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(Color.clear)
    }

    private var onboardingMark: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(accent.opacity(0.10))
                .frame(width: 68, height: 68)
            Image(systemName: "bubble.left.fill")
                .font(.system(size: 35, weight: .medium))
                .foregroundStyle(accent)
                .offset(x: -6, y: -2)
            Image(systemName: "bubble.right.fill")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(accent.opacity(0.92))
                .overlay(Image(systemName: "ellipsis")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color(uiColor: .systemBackground)))
                .offset(x: 12, y: 9)
        }
        .accessibilityHidden(true)
    }

    private func complete() {
        prefs.hasCompletedOnboarding = true
        dismiss()
    }
}

@MainActor
enum AppAppearanceBridge {
    static func apply(_ mode: AppearanceMode) {
        let style: UIUserInterfaceStyle
        switch mode {
        case .system: style = .unspecified
        case .light: style = .light
        case .dark: style = .dark
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState != .unattached }
        for scene in scenes {
            for window in scene.windows where window.overrideUserInterfaceStyle != style {
                window.overrideUserInterfaceStyle = style
                window.rootViewController?.setNeedsStatusBarAppearanceUpdate()
            }
        }
    }
}
