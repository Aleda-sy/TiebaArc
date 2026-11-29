import Foundation
import Observation

/// 全局登录/账号状态（对应 Android `AccountUtil`）。
/// 多账号：Keychain 保存账号数组 + UserDefaults 保存当前 uid。
@MainActor
@Observable
final class AppState {
    var isLoggedIn: Bool = false
    private(set) var account: Account? {
        didSet {
            ActiveAccount.update(account)
            signInManager.accountDidChange(to: account?.uid)
        }
    }
    var allAccounts: [Account] = []
    let signInManager = SignInManager(
        backgroundKeepAliveEnabled: { AppPreferences.shared.oksignBackgroundKeepAlive },
        completionNotificationsEnabled: { AppPreferences.shared.oksignCompletionNotification }
    )
    let aboutUpdater = AboutUpdateModel()

    // 持久化设施不是视图状态；不可变引用不参与 Observation。
    private let store = AccountStore()
    private let signHistory = SignInHistory()

    init() {
        #if DEBUG
        if DebugOfflineURLProtocol.enabled {
            let fixture = DebugOfflineScenario.account
            account = fixture
            allAccounts = [fixture]
            isLoggedIn = true
            ActiveAccount.update(fixture)
            return // Never read/write real account credentials in offline acceptance.
        }
        #endif
        account = store.load()
        allAccounts = store.all()
        isLoggedIn = account?.bduss.isEmpty == false
        ActiveAccount.update(account)
        Task { await TiebaWriteEndpoints.sync() }
        // 启动刷新账号（Android MainActivityV2.fetchAccount 1:1：已登录时刷新 tbs 等登录态，失败仅忽略）
        if account?.bduss.isEmpty == false {
            Task { [weak self] in
                guard let self, let acc = self.account else { return }
                if let refreshed = try? await TiebaLoginClient.refreshAccount(acc),
                   self.account == acc, refreshed.uid == acc.uid {
                    self.updateAccount(refreshed)
                }
            }
        }
    }

    func updateAccount(_ newAccount: Account) {
        store.save(newAccount)
        account = newAccount
        allAccounts = store.all()
        isLoggedIn = !newAccount.bduss.isEmpty
    }

    /// 切换当前账号（对应 Android switchAccount： GlobalEvent.AccountSwitched 的等价处理）
    func switchAccount(uid: String) {
        store.setCurrent(uid: uid)
        account = store.load()
        allAccounts = store.all()
        isLoggedIn = account?.bduss.isEmpty == false
        NotifyBadge.shared.count = 0
        Task { await TiebaWriteEndpoints.sync() }
    }

    /// 退出登录（移除该账号；多账号时自动切到剩余账号）
    func logout() {
        if let uid = account?.uid {
            store.remove(uid: uid)
        } else {
            store.clear()
        }
        account = store.load()
        allAccounts = store.all()
        isLoggedIn = account?.bduss.isEmpty == false
        NotifyBadge.shared.count = 0
    }

    /// tbs 为空时刷新账号（签到/点赞等写操作前置；走无参刷新路径）
    func refreshTbsIfNeeded() async {
        guard let account, account.tbs.isEmpty, !account.bduss.isEmpty else { return }
        if let refreshed = try? await TiebaLoginClient.refreshAccount(account),
           self.account == account, refreshed.uid == account.uid {
            updateAccount(refreshed)
        }
    }

    // 仅供任务读取；设置自身按被读取的属性独立观察，无需观察此引用。
    private let prefs = AppPreferences.shared

    /// Both manual and scheduled entry points use the same AppState-owned task.
    @discardableResult
    func startSignIn(isAutomatic: Bool = false) -> Bool {
        guard let account, !account.bduss.isEmpty else { return false }
        let options = SignInManager.Options(slowMode: prefs.oksignSlowMode,
                                            useMSign: prefs.oksignUseOfficialOksign,
                                            failAutoStop: isAutomatic ? false : prefs.oksignFailAutoStop)
        return signInManager.start(account: account, options: options, prepareAccount: { [weak self] in
            guard let self else { return nil }
            await self.refreshTbsIfNeeded()
            return self.account
        }, onSuccess: { [weak self] uid, date in
            guard let self, self.account?.uid == uid else { return }
            self.signHistory.recordSuccess(for: uid, at: date)
        })
    }

    /// Check on launch and foreground entry; execution does not belong to the caller.
    func runAutoSignIfDue() async {
        guard let account, !account.bduss.isEmpty else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-p49AutoSign") {
            startSignIn(isAutomatic: true)
            return
        }
        #endif
        guard
              SignInSchedule.isDue(enabled: prefs.autoSign, time: prefs.autoSignTime,
                                   lastSuccess: signHistory.lastSuccess(for: account.uid), now: Date()) else { return }
        startSignIn(isAutomatic: true)
    }
}
