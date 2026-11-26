import SwiftUI

/// Settings destinations use the current native navigation controller.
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

struct SettingsDestination: View {
    let route: SettingsRoute

    var body: some View {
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
    }
}
