import SwiftUI

/// 设置中心及子页面的 push 目标，统一注册到所属 NavigationStack。
enum SettingsRoute: Hashable {
    case account
    case theme
    case font
    case blockedUsers
    case blockedKeywords
    case sign
    case about
    case changeUsername
}

extension View {
    func settingsNavigationDestinations() -> some View {
        navigationDestination(for: SettingsRoute.self) { route in
            Group {
            switch route {
            case .account:
                AccountManageView()
            case .theme:
                ThemeSettingsView()
            case .font:
                FontScaleView()
            case .blockedUsers:
                BlockListPage(kind: .users)
            case .blockedKeywords:
                BlockListPage(kind: .keywords)
            case .sign:
                OKSignSettingsView()
            case .about:
                AboutView()
            case .changeUsername:
                WebViewPage(url: URL(string:
                    "https://wappass.baidu.com/static/manage-chunk/change-username.html#/showUsername")!)
            }
            }
            .pushedNavigationChrome()
        }
    }
}
