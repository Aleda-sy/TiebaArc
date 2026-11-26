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
struct EmoticonText: View {
    let text: String
    var font: Font = .body
    var pointSize: CGFloat = 17
    var color: Color = .primary
    var lineLimit: Int? = nil
    var prefix: String = ""
    var parseHTML = true

    @ObservedObject private var mgr = EmoticonManager.shared

    var body: some View {
        let leading = Text(prefix).font(font.weight(.semibold)).foregroundColor(.accentColor)
        let composed = TiebaTextParser.segments(text, parseHTML: parseHTML).reduce(leading) { acc, seg in
            switch seg {
            case .text(let s):
                return acc + Text(s)
            case .emoticon(let name, let rawID):
                if let id = rawID ?? mgr.idByName(name), let img = mgr.renderImage(id: id, pointSize: pointSize) {
                    return acc + Text(Image(uiImage: img))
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

/// iOS 无常驻 JobService；用 BGTask 不可靠，改为「前台/切后台时拉一次未读数，
/// 有新消息就发本地通知」+ 设置里的开关。对应 Android 30 分钟轮询的轻量替代。
@MainActor
enum NotifyScheduler {
    private static var pollingUID: String?
    private static var lastNotified: [String: (reply: Int64, at: Int64)] = [:]

    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        return (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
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

// MARK: - 剪贴板链接检测（对应 Android ClipBoardLinkDetector）
//
// iOS 不能像 Android 那样随便读剪贴板：直接读 `UIPasteboard.general.string`
// 会触发系统「允许粘贴」横幅，每次回前台都弹（用户反馈"反反复复提示"）。
// 改用 iOS 16+ `detectValues(.probableWebURL)`：系统侧识别 URL，不弹横幅、
// 不需要粘贴授权；拿到 URL 即可解析跳转，全程零读取。

enum ClipBoardLinkDetector {
    struct ParsedLink: Equatable {
        var url: String
        var threadId: Int64?
        var forumName: String?
    }

    /// 无横幅检测：仅当剪贴板里能识别出 Web URL 时返回
    /// （iOS 15+ 的 async 版 detectedValues；probableWebURL 在 SDK 中是 String，需转 URL）
    static func detectAsync() async -> ParsedLink? {
        guard UIPasteboard.general.hasStrings else { return nil }
        guard let values = try? await UIPasteboard.general.detectedValues(for: [\.probableWebURL]),
              let url = URL(string: values.probableWebURL) else { return nil }
        return parse(url: url)
    }

    /// 识别 tieba.baidu.com 的 /p/{tid}、/f?kw=、/mo/q/m?word= 链接
    /// （对齐 Android isTiebaDomain + parseLink）
    static func parse(url: URL) -> ParsedLink? {
        guard let host = url.host?.lowercased() else { return nil }
        let ok = host == "wapp.baidu.com" || host == "tieba.baidu.com" || host == "tiebac.baidu.com"
        guard ok else { return nil }

        let path = url.path
        var query: [String: String] = [:]
        if let q = url.query {
            for pair in q.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                let key = String(kv[0]).removingPercentEncoding ?? String(kv[0])
                let value = kv.count > 1
                    ? (String(kv[1]).removingPercentEncoding ?? String(kv[1])) : ""
                query[key] = value
            }
        }

        var result = ParsedLink(url: url.absoluteString, threadId: nil, forumName: nil)
        if path.hasPrefix("/p/") {
            result.threadId = Int64(path.dropFirst(3))
        } else if path == "/f" || path == "/mo/q/m" {
            if let kw = query["kw"] { result.forumName = kw }
            else if let word = query["word"] { result.forumName = word }
            else if let kz = query["kz"] { result.threadId = Int64(kz) }
        }
        if result.threadId == nil && result.forumName == nil { return nil }
        return result
    }
}

/// 剪贴板链接弹窗（RootView 挂载；对应 MainActivity ClipBoardDetectDialog）
/// 同一链接只提示一次（防反复打扰）；检测全程不触发系统粘贴横幅
@MainActor
struct ClipBoardLinkDialog: ViewModifier {
    let onOpenThread: (Int64) -> Void
    let onOpenForum: (String) -> Void
    @State private var link: ClipBoardLinkDetector.ParsedLink?
    @State private var lastOffered = ""

    func body(content: Content) -> some View {
        content.onReceive(NotificationCenter.default.publisher(
            for: UIApplication.didBecomeActiveNotification)) { _ in
            Task {
                guard let l = await ClipBoardLinkDetector.detectAsync() else { return }
                guard l.url != lastOffered else { return }
                lastOffered = l.url
                link = l
            }
        }
        .alert("发现贴吧链接", isPresented: Binding(
            get: { link != nil }, set: { if !$0 { link = nil } })) {
            Button("打开") {
                if let l = link {
                    if let tid = l.threadId {
                        onOpenThread(tid)
                    } else if let kw = l.forumName {
                        onOpenForum(kw)
                    }
                }
                link = nil
            }
            Button("关闭", role: .cancel) { link = nil }
        } message: {
            Text(link?.url ?? "")
        }
    }
}
