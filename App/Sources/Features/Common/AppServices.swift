import Foundation
import Observation
import SwiftUI
import UserNotifications
import UIKit

// MARK: - 草稿（对应 Android Room `draft` 表 + ReplyPage 的 500ms 防抖保存）

enum DraftStore {
    static func hashKey(threadId: Int64, postId: Int64, subPostId: Int64) -> String {
        let raw = "\(threadId)_\(postId)_\(subPostId)"
        return Signer.md5Hex(raw)
    }

    static func get(_ hash: String) -> String? {
        UserDefaults.standard.string(forKey: "tieba.draft.\(hash)")
    }

    static func save(_ hash: String, _ content: String) {
        if content.isEmpty { UserDefaults.standard.removeObject(forKey: "tieba.draft.\(hash)") }
        else { UserDefaults.standard.set(content, forKey: "tieba.draft.\(hash)") }
    }

    static func delete(_ hash: String) {
        UserDefaults.standard.removeObject(forKey: "tieba.draft.\(hash)")
    }
}

// MARK: - 表情（对应 Android EmoticonManager + EmoticonUtil：#(名字) 插入/渲染 + 网络图缓存）

/// 表情数据持久化（对应 Android `EmoticonCache`：ids + name→id mapping）
private struct EmoticonDataCache: Codable {
    var ids: [String] = []
    var mapping: [String: String] = [:]
}

/// 表情管理（Android EmoticonManager.kt 1:1）：
/// - id 区间 1..50 / 61..101 / 125..137（默认，可被持久化缓存覆盖）
/// - DEFAULT_EMOTICON_MAPPING 名字映射（重复键取最后值，与 Kotlin mapOf 一致）
/// - registerEmoticon：pb 内容 type=2（text=id, c=名字）动态注册
/// - 图片：Caches/emoticon/{id}.png 文件缓存，缺失时从 static.tieba.baidu.com 下载
/// 线程模型：NSLock 保护（注册会从数据层任意线程触发）；变更通知切主线程
final class EmoticonManager: ObservableObject, @unchecked Sendable {
    static let shared = EmoticonManager()

    /// `#\(([\u4e00-\u9fa5\w~]+)\)`（EmoticonUtil.REGEX 1:1；\w 在 Java/ICU 均为 ASCII 词字符）
    static let emoticonRegex = try! NSRegularExpression(pattern: #"#\(([\u4e00-\u9fa5\w~]+)\)"#)

    /// Android DEFAULT_EMOTICON_MAPPING（EmoticonManager.kt:61-121 1:1）
    private static let defaultMapping: [(name: String, id: String)] = [
        ("呵呵", "image_emoticon1"), ("哈哈", "image_emoticon2"), ("吐舌", "image_emoticon3"),
        ("啊", "image_emoticon4"), ("酷", "image_emoticon5"), ("怒", "image_emoticon6"),
        ("开心", "image_emoticon7"), ("汗", "image_emoticon8"), ("泪", "image_emoticon9"),
        ("黑线", "image_emoticon10"), ("鄙视", "image_emoticon11"), ("不高兴", "image_emoticon12"),
        ("真棒", "image_emoticon13"), ("钱", "image_emoticon14"), ("疑问", "image_emoticon15"),
        ("阴险", "image_emoticon16"), ("吐", "image_emoticon17"), ("咦", "image_emoticon18"),
        ("委屈", "image_emoticon19"), ("花心", "image_emoticon20"), ("呼~", "image_emoticon21"),
        ("笑眼", "image_emoticon22"), ("冷", "image_emoticon23"), ("太开心", "image_emoticon24"),
        ("滑稽", "image_emoticon25"), ("勉强", "image_emoticon26"), ("狂汗", "image_emoticon27"),
        ("乖", "image_emoticon28"), ("睡觉", "image_emoticon29"), ("惊哭", "image_emoticon30"),
        ("生气", "image_emoticon31"), ("惊讶", "image_emoticon32"), ("喷", "image_emoticon33"),
        ("爱心", "image_emoticon34"), ("心碎", "image_emoticon35"), ("玫瑰", "image_emoticon36"),
        ("礼物", "image_emoticon37"), ("彩虹", "image_emoticon38"), ("星星月亮", "image_emoticon39"),
        ("太阳", "image_emoticon40"), ("钱币", "image_emoticon41"), ("灯泡", "image_emoticon42"),
        ("茶杯", "image_emoticon43"), ("蛋糕", "image_emoticon44"), ("音乐", "image_emoticon45"),
        ("haha", "image_emoticon46"), ("胜利", "image_emoticon47"), ("大拇指", "image_emoticon48"),
        ("弱", "image_emoticon49"), ("OK", "image_emoticon50"),
        ("生气", "image_emoticon61"),
        ("沙发", "image_emoticon77"), ("手纸", "image_emoticon78"), ("香蕉", "image_emoticon79"),
        ("便便", "image_emoticon80"), ("药丸", "image_emoticon81"), ("红领巾", "image_emoticon82"),
        ("蜡烛", "image_emoticon83"), ("三道杠", "image_emoticon84"),
    ]

    private let lock = NSLock()
    private var _ids: [String] = []
    private var _mapping: [String: String] = [:]
    private struct BundleLookup { let url: URL? }
    private let imageCache = BoundedRenderCache<String, UIImage>(maximumCount: 256, maximumCost: 12 * 1024 * 1024)
    private let bundleURLs = BoundedRenderCache<String, BundleLookup>(maximumCount: 512, maximumCost: 256 * 1024)
    private let displayURLs = BoundedRenderCache<String, URL>(maximumCount: 512, maximumCost: 256 * 1024)
    private let failedLoads = BoundedRenderCache<String, Date>(maximumCount: 256, maximumCost: 64 * 1024)
    private let imageQueue = DispatchQueue(label: "tieba.emoticon.render", qos: .userInitiated)
    private let persistenceQueue = DispatchQueue(label: "tieba.emoticon.metadata", qos: .utility)
    private let cacheDir: URL
    private var pendingImages: [String: UInt64] = [:]
    private var inFlight: [String: UInt64] = [:]
    private var cacheGeneration: UInt64 = 0
    private var changeScheduled = false
    private let defaults = UserDefaults.standard
    private static let cacheKey = "tieba.emoticonCache"

    var emoticonIds: [String] {
        lock.lock(); defer { lock.unlock() }
        return _ids
    }

    var mapping: [String: String] {
        lock.lock(); defer { lock.unlock() }
        return _mapping
    }

    init() {
        cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("emoticon", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        // Android init：有缓存用缓存，否则默认区间 + 默认映射
        if let data = defaults.data(forKey: Self.cacheKey),
           let cache = try? JSONDecoder().decode(EmoticonDataCache.self, from: data),
           !cache.ids.isEmpty {
            _ids = cache.ids
            _mapping = cache.mapping
        } else {
            var ids: [String] = []
            for i in 1...50 { ids.append("image_emoticon\(i)") }
            for i in 61...101 { ids.append("image_emoticon\(i)") }
            for i in 125...137 { ids.append("image_emoticon\(i)") }
            _ids = ids
            var m: [String: String] = [:]
            for (name, id) in Self.defaultMapping { m[name] = id } // 重复键后者覆盖（Kotlin mapOf 语义）
            _mapping = m
            persist()
        }
        prefetchMissing()
    }

    // MARK: - 查询

    /// 面板表情（Android getAllEmoticon().filter { name.isNotEmpty() }）
    var panelEmoticons: [(id: String, name: String)] {
        let ids = emoticonIds
        let m = mapping
        return ids.compactMap { id in
            guard let name = m.first(where: { $0.value == id })?.key, !name.isEmpty else { return nil }
            return (id, name)
        }
    }

    func idByName(_ name: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return _mapping[name]
    }

    // MARK: - 注册（pb type=2 内容动态注册）

    /// Android registerEmoticon(id, name) 1:1；"image_emoticon" 规范化为 image_emoticon1
    func register(id: String, name: String) {
        guard TiebaTextParser.isEmoticonID(id) else { return }
        let realId = id == "image_emoticon" ? "image_emoticon1" : id
        var changed = false
        lock.lock()
        if !_ids.contains(realId) {
            _ids.append(realId)
            changed = true
        }
        if !name.isEmpty, _mapping[name] == nil {
            _mapping[name] = realId
            changed = true
        }
        lock.unlock()
        if changed {
            persist()
            notifyChange()
        }
    }

    // MARK: - 图片

    private func fileURL(_ id: String) -> URL { cacheDir.appendingPathComponent("\(id).png") }

    private func bundledURL(_ id: String) -> URL? {
        if let cached = bundleURLs.value(for: id) { return cached.url }
        let url = Bundle.main.url(forResource: id, withExtension: "webp", subdirectory: "Emoticons.bundle")
        bundleURLs.insert(BundleLookup(url: url), for: id, cost: 128 + id.utf8.count * 2)
        return url
    }

    /// 展示 URL（面板用）：优先本地文件缓存，否则网络地址
    func displayURL(_ id: String) -> URL {
        if let cached = displayURLs.value(for: id) { return cached }
        let url: URL
        if let bundled = bundledURL(id) {
            url = bundled
        } else {
            let file = fileURL(id)
            url = FileManager.default.fileExists(atPath: file.path) ? file
                : URL(string: "http://static.tieba.baidu.com/tb/editor/images/client/\(id).png") ?? file
        }
        displayURLs.insert(url, for: id, cost: 128 + url.absoluteString.utf8.count * 2)
        return url
    }

    /// Explicit synchronous access for prewarming and existing callers; never used by a view body.
    func image(id: String, pointSize: CGFloat) -> UIImage? {
        let key = imageKey(id: id, pointSize: pointSize)
        if let image = imageCache.value(for: key) { return image }
        let generation = currentGeneration()
        let f = bundledURL(id) ?? fileURL(id)
        if let source = UIImage(contentsOfFile: f.path) {
            let image = resized(source, pointSize: pointSize)
            lock.lock()
            if cacheGeneration == generation {
                imageCache.insert(image, for: key, cost: imageCost(image))
            }
            lock.unlock()
            return image
        }
        downloadIfNeeded(id)
        return nil
    }

    /// The render path only reads memory and enqueues one local load per size.
    func renderImage(id: String, pointSize: CGFloat) -> UIImage? {
        let key = imageKey(id: id, pointSize: pointSize)
        if let image = imageCache.value(for: key) { return image }
        if let retryAfter = failedLoads.value(for: id), retryAfter > Date() { return nil }
        lock.lock()
        guard pendingImages[key] == nil, pendingImages.count < 64 else { lock.unlock(); return nil }
        let generation = cacheGeneration
        pendingImages[key] = generation
        lock.unlock()
        imageQueue.async { [weak self] in
            guard let self else { return }
            guard self.currentGeneration() == generation else { return }
            let image = self.image(id: id, pointSize: pointSize)
            self.lock.lock()
            if self.pendingImages[key] == generation { self.pendingImages[key] = nil }
            let current = self.cacheGeneration == generation
            if current, image == nil || self.imageCache.value(for: key) == nil {
                self.failedLoads.insert(Date().addingTimeInterval(30), for: id, cost: 128 + id.utf8.count * 2)
            }
            self.lock.unlock()
            if current, image != nil, self.imageCache.value(for: key) != nil {
                self.notifyChange()
            }
        }
        return nil
    }

    private func imageKey(id: String, pointSize: CGFloat) -> String { "\(id)#\(pointSize)" }

    private func imageCost(_ image: UIImage) -> Int {
        if let cgImage = image.cgImage { return cgImage.bytesPerRow * cgImage.height }
        return max(1, Int(image.size.width * image.size.height * image.scale * image.scale * 4))
    }

    private func currentGeneration() -> UInt64 {
        lock.lock(); defer { lock.unlock() }
        return cacheGeneration
    }

    private func resized(_ source: UIImage, pointSize: CGFloat) -> UIImage {
        let target = max(12, pointSize * 1.2)
        if abs(source.size.width - target) < 0.5 { return source }
        let scale = target / max(1, source.size.width)
        let size = CGSize(width: target, height: source.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            source.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private func downloadIfNeeded(_ id: String) {
        lock.lock()
        let generation = cacheGeneration
        let busy = inFlight[id] != nil
        if !busy { inFlight[id] = generation }
        lock.unlock()
        guard !busy else { return }
        let dest = fileURL(id)
        let remote = URL(string: "http://static.tieba.baidu.com/tb/editor/images/client/\(id).png")
        Task { [weak self] in
            defer { self?.finishDownload(id, generation: generation) }
            guard let remote,
                  let (data, resp) = try? await URLSession.shared.data(from: remote),
                  let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  !data.isEmpty else { return }
            self?.storeDownload(data, id: id, destination: dest, generation: generation)
        }
    }

    /// 同步加锁收尾（NSLock 不可在 async 上下文直接使用，故独立成同步方法）
    private func finishDownload(_ id: String, generation: UInt64) {
        lock.lock()
        if inFlight[id] == generation { inFlight[id] = nil }
        lock.unlock()
    }

    private func storeDownload(_ data: Data, id: String, destination: URL, generation: UInt64) {
        imageQueue.async { [weak self] in
            guard let self, self.currentGeneration() == generation else { return }
            try? FileManager.default.createDirectory(at: self.cacheDir, withIntermediateDirectories: true)
            do { try data.write(to: destination, options: .atomic) } catch { return }
            guard self.currentGeneration() == generation else { return }
            let awaitingImage = self.failedLoads.value(for: id) != nil
            self.failedLoads.removeValue(for: id)
            self.displayURLs.insert(destination, for: id, cost: 128 + destination.absoluteString.utf8.count * 2)
            if awaitingImage { self.notifyChange() }
        }
    }

    /// 预下载全部缺失表情（Android fetchEmoticons 1:1；串行避免瞬时 76 请求）
    private func prefetchMissing() {
        let generation = currentGeneration()
        let ids = emoticonIds
        Task { [weak self] in
            for id in ids {
                guard let self, self.currentGeneration() == generation else { return }
                let dest = self.fileURL(id)
                guard self.bundledURL(id) == nil,
                      !FileManager.default.fileExists(atPath: dest.path),
                      let remote = URL(string: "http://static.tieba.baidu.com/tb/editor/images/client/\(id).png"),
                      let (data, resp) = try? await URLSession.shared.data(from: remote),
                      let http = resp as? HTTPURLResponse, http.statusCode == 200,
                      !data.isEmpty else { continue }
                self.storeDownload(data, id: id, destination: dest, generation: generation)
            }
        }
    }

    private func persist() {
        persistenceQueue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let snapshot = EmoticonDataCache(ids: self._ids, mapping: self._mapping)
            self.lock.unlock()
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            self.defaults.set(data, forKey: Self.cacheKey)
        }
    }

    private func notifyChange() {
        lock.lock()
        guard !changeScheduled else { lock.unlock(); return }
        changeScheduled = true
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.changeScheduled = false
            self.lock.unlock()
            self.objectWillChange.send()
        }
    }

    /// 清空内存位图缓存 + 表情文件缓存（设置「清除图片缓存」调用；下次渲染自动重下）
    func clearImageCache() {
        lock.lock()
        cacheGeneration &+= 1
        let generation = cacheGeneration
        imageCache.removeAll()
        displayURLs.removeAll()
        failedLoads.removeAll()
        pendingImages.removeAll()
        inFlight.removeAll()
        lock.unlock()
        imageQueue.async { [weak self] in
            guard let self, self.currentGeneration() == generation else { return }
            try? FileManager.default.removeItem(at: self.cacheDir)
            self.notifyChange()
        }
    }
}

/// 内联表情文本渲染（对应 Android `String.emoticonString` + EmoticonText）：
/// HTML、protobuf 表情 ID 和命名表情共用管线；缓存未就绪时显示可读占位。
enum EmoticonInlineLayout {
    /// `Text(Image)` 默认把图片底边放在文字基线上，图片表情会比系统 Emoji 明显上浮。
    /// 只下移图片附件；普通文字和原生 Emoji 始终保持系统排版。
    static func imageBaselineOffset(pointSize: CGFloat) -> CGFloat {
        -max(0, pointSize) * 0.25
    }
}

struct EmoticonText: View {
    let text: String
    var font: Font = .body
    var pointSize: CGFloat = 17
    var color: Color = .primary
    var lineLimit: Int? = nil
    var prefix: String = ""
    /// 紧跟前缀用户名的身份标记（楼主 / 吧主 / 小吧主），行内纯文字，不占额外行高。
    var prefixBadges: [ThreadAuthorBadge] = []
    /// 身份标记之后、正文之前插入的分隔符（楼中楼预览用「：」）。
    var prefixSeparator: String = ""
    var parseHTML = true

    @ObservedObject private var mgr = EmoticonManager.shared

    var body: some View {
        let leading = Text(prefix).font(font.weight(.semibold)).foregroundColor(.accentColor)
        let tagged = prefixBadges.reduce(leading) { acc, badge in
            acc + Text(" \(badge.title)")
                .font(.system(size: max(9, pointSize * 0.82), weight: .medium))
                .foregroundColor(.accentColor)
        } + Text(prefixSeparator).font(font.weight(.semibold)).foregroundColor(.accentColor)
        let composed = TiebaTextParser.segments(text, parseHTML: parseHTML).reduce(tagged) { acc, seg in
            switch seg {
            case .text(let s):
                return acc + Text(s)
            case .emoticon(let name, let rawID):
                if let id = rawID ?? mgr.idByName(name), let img = mgr.renderImage(id: id, pointSize: pointSize) {
                    return acc + Text(Image(uiImage: img))
                        .baselineOffset(EmoticonInlineLayout.imageBaselineOffset(pointSize: pointSize))
                }
                return acc + Text("[\(name)]")
            }
        }
        composed
            .font(font)
            .foregroundStyle(color)
            .lineLimit(lineLimit)
            .multilineTextAlignment(.leading)
            .lineSpacing(4)
    }
}

/// 回复面板的表情网格（Android ReplyPage.EmoticonPanel 1:1：仅显示有名字的表情，
/// 自适应 48pt 网格，插入 "#(名字)"）
struct EmoticonPanel: View {
    let onPick: (String) -> Void
    @ObservedObject private var mgr = EmoticonManager.shared

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 48))], spacing: 0) {
                ForEach(mgr.panelEmoticons, id: \.id) { e in
                    Button {
                        onPick("#(\(e.name))")
                    } label: {
                        AsyncImage(url: mgr.displayURL(e.id)) { img in
                            img.resizable().aspectRatio(contentMode: .fit)
                        } placeholder: {
                            Color(.systemGray6)
                        }
                        .frame(width: 32, height: 32)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 16)
        }
        .frame(height: 220)
        .background(Color(.systemBackground))
    }
}

// MARK: - 本地通知调度（对应 Android NotifyJobService 的 iOS 等价实现）

/// 通知未读数状态（Android MainPage 底栏 badge=messageCount 对齐）
@MainActor
@Observable
final class NotifyBadge {
    static let shared = NotifyBadge()
    var count: Int = 0
}

enum SignInNotificationPolicy {
    enum Decision: Equatable {
        case request
        case authorized
        case unavailable
    }

    static func decision(for status: UNAuthorizationStatus) -> Decision {
        switch status {
        case .notDetermined: return .request
        case .authorized, .provisional, .ephemeral: return .authorized
        case .denied: return .unavailable
        @unknown default: return .unavailable
        }
    }
}

enum SignInCompletionNotice {
    static let title = "TiebaArc 一键签到完成"

    static func body(success: Int, skipped: Int, failed: Int, errorText: String?) -> String {
        let summary = "签到结束：成功 \(success) / 跳过 \(skipped) / 失败 \(failed)"
        guard let detail = errorText?
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            return summary
        }
        return "\(summary)\n\(String(detail.prefix(120)))"
    }
}

/// iOS 无常驻 JobService；用 BGTask 不可靠，改为「前台/切后台时拉一次未读数，
/// 有新消息就发本地通知」+ 设置里的开关。对应 Android 30 分钟轮询的轻量替代。
@MainActor
enum NotifyScheduler {
    private static var pollingUID: String?
    private static var lastNotified: [String: (reply: Int64, at: Int64)] = [:]
    private static let presenter = NotificationPresentationDelegate()

    static func install() {
        UNUserNotificationCenter.current().delegate = presenter
    }

    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        return (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    }

    static func requestPermissionIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch SignInNotificationPolicy.decision(for: settings.authorizationStatus) {
        case .authorized:
            return true
        case .unavailable:
            return false
        case .request:
            return await requestPermission()
        }
    }

    static func notifySignInCompletion(message: String, succeeded: Bool) async {
        let content = signInCompletionContent(message: message, succeeded: succeeded)
        let request = UNNotificationRequest(identifier: "signin-\(UUID().uuidString)",
                                            content: content, trigger: nil)
        // Await enqueue while the caller still owns its background execution lease.
        try? await UNUserNotificationCenter.current().add(request)
    }

    static func signInCompletionContent(message: String,
                                        succeeded: Bool) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = SignInCompletionNotice.title
        content.body = String(message.prefix(240))
        content.sound = nil
        content.userInfo = ["succeeded": succeeded]
        return content
    }

    /// 拉未读数：更新底栏角标（不依赖通知授权）+ 对 reply/at 发本地通知（需授权）
    static func pollOnce() async {
        guard let account = TiebaJSONClient.shared.accountProvider(), !account.bduss.isEmpty,
              !account.uid.isEmpty, pollingUID != account.uid else { return }
        let uid = account.uid
        pollingUID = uid
        defer { if pollingUID == uid { pollingUID = nil } }
        guard let resp = try? await TiebaWriteEndpoints.unreadCount() else { return }
        guard !Task.isCancelled, TiebaJSONClient.shared.accountProvider()?.uid == uid else { return }
        let reply = max(0, resp.msg?.replyme?.value ?? 0)
        let at = max(0, resp.msg?.atme?.value ?? 0)
        NotifyBadge.shared.count = Int(min(reply, 100) + min(at, 100))
        guard await currentlyAuthorized(), !Task.isCancelled,
              TiebaJSONClient.shared.accountProvider()?.uid == uid else { return }
        let previous = lastNotified[uid] ?? (reply: 0, at: 0)
        lastNotified[uid] = (reply, at)
        if reply > previous.reply {
            notify(id: "reply-\(uid)", title: "回复我的",
                   body: "你有 \(reply) 条新回复")
        }
        if at > previous.at {
            notify(id: "at-\(uid)", title: "提到我的",
                   body: "有 \(at) 人提到了你")
        }
    }

    private static func currentlyAuthorized() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    private static func notify(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}

private final class NotificationPresentationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler:
                                @escaping (UNNotificationPresentationOptions) -> Void) {
        var options: UNNotificationPresentationOptions = [.banner, .badge]
        if notification.request.content.sound != nil {
            options.insert(.sound)
        }
        completionHandler(options)
    }
}

// MARK: - 剪贴板链接检测（对应 Android ClipBoardLinkDetector）
//
// iOS 不能像 Android 那样随便读剪贴板：直接读 `UIPasteboard.general.string`
// 会触发系统「允许粘贴」横幅，每次回前台都弹（用户反馈"反反复复提示"）。
// 只检测 pattern；只有用户按 PasteButton 时才交付剪贴板内容。

enum ClipBoardLinkDetector {
    struct ParsedLink: Equatable {
        var url: String
        var threadId: Int64?
        var forumName: String?
    }

    @MainActor static func hasProbableLink() async -> Bool {
        let patterns = try? await UIPasteboard.general.detectedPatterns(for: [\.probableWebURL])
        return patterns?.contains(\.probableWebURL) == true
    }

    /// 识别 tieba.baidu.com 的 /p/{tid}、/f?kw=、/mo/q/m?word= 链接
    /// （对齐 Android isTiebaDomain + parseLink）
    static func parse(url: URL) -> ParsedLink? {
        switch TiebaLinkParser.parse(url: url) {
        case .thread(let id):
            return ParsedLink(url: url.absoluteString, threadId: id, forumName: nil)
        case .forum(let name):
            return ParsedLink(url: url.absoluteString, threadId: nil, forumName: name)
        case nil: return nil
        }
    }
}

/// 剪贴板链接弹窗（RootView 挂载；对应 MainActivity ClipBoardDetectDialog）
/// 同一链接只提示一次（防反复打扰）；检测全程不触发系统粘贴横幅
@MainActor
struct ClipBoardLinkDialog: ViewModifier {
    let onOpenThread: (Int64) -> Void
    let onOpenForum: (String) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(AppState.self) private var appState
    @State private var offerPaste: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-p49Clipboard")
        #else
        return false
        #endif
    }()
    @State private var lastOfferedChange: Int?
    @State private var invalidLink = false
    @GestureState private var isDraggingOffer = false
    @Bindable private var prefs = AppPreferences.shared

    func body(content: Content) -> some View {
        content
        .onAppear {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-p49Clipboard") {
                offerPaste = true
            }
            #endif
        }
        .task(id: "\(String(describing: scenePhase))-\(prefs.clipboardLinkDetectionEnabled)") {
            guard scenePhase == .active, prefs.clipboardLinkDetectionEnabled else {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-p49Clipboard") { return }
                #endif
                offerPaste = false
                return
            }
            let change = UIPasteboard.general.changeCount
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-p49Clipboard") {
                lastOfferedChange = change
                offerPaste = true
                return
            }
            #endif
            guard change != lastOfferedChange else { return }
            let found = await ClipBoardLinkDetector.hasProbableLink()
            guard !Task.isCancelled, scenePhase == .active,
                  change == UIPasteboard.general.changeCount else { return }
            lastOfferedChange = change
            offerPaste = found
        }
        .overlay(alignment: .bottom) {
            if offerPaste {
                FloatingControlGroup(spacing: 8) {
                    HStack(spacing: 10) {
                        Image(systemName: "link")
                            .font(.subheadline.weight(.semibold))
                        Text("剪贴板中有链接").font(.subheadline)
                        Spacer(minLength: 0)
                        PasteButton(payloadType: String.self) { values in
                            offerPaste = false
                            guard let destination = values.lazy.compactMap(TiebaLinkParser.parse).first else {
                                invalidLink = true
                                return
                            }
                            switch destination {
                            case .thread(let id): onOpenThread(id)
                            case .forum(let name): onOpenForum(name)
                            }
                        }
                        .labelStyle(.titleAndIcon)
                        .buttonBorderShape(.capsule)
                        .floatingButtonStyle(prominent: true)
                        .tint(.accentColor)
                        .accessibilityLabel("粘贴打开")
                        Button { offerPaste = false } label: {
                            Image(systemName: "xmark")
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                        .tint(.primary)
                        .accessibilityLabel("忽略剪贴板链接")
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .glassSurface(in: Capsule(), interactive: true)
                }
                .frame(maxWidth: 480)
                .padding(.horizontal, 16)
                .padding(.bottom, horizontalSizeClass == .regular
                         ? (appState.signInManager.completionToast == nil ? 20 : 84)
                         : (appState.signInManager.completionToast == nil ? 72 : 136))
                .accessibilityIdentifier("clipboard.offer")
                .simultaneousGesture(
                    DragGesture(minimumDistance: 18)
                        .updating($isDraggingOffer) { _, state, _ in state = true }
                        .onEnded { value in
                            let dx = value.translation.width
                            let dy = value.translation.height
                            let horizontalDismiss = abs(dx) >= 48 && abs(dx) > abs(dy)
                            let downwardDismiss = dy >= 40 && dy > abs(dx)
                            if horizontalDismiss || downwardDismiss {
                                offerPaste = false
                            }
                        }
                )
            }
        }
        .task(id: "\(offerPaste)-\(isDraggingOffer)") {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-p49Clipboard") { return }
            #endif
            guard offerPaste, !isDraggingOffer else { return }
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            guard !Task.isCancelled else { return }
            offerPaste = false
        }
        .alert("未识别到贴吧链接或帖号", isPresented: $invalidLink) { Button("好", role: .cancel) {} }
    }
}
