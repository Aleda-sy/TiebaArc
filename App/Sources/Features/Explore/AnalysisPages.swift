import SwiftUI
import UIKit
import Photos
import Charts
import NaturalLanguage

/// 发言分析（对应 Android `ui/page/analysis/*` 的 iOS 版）：
/// 拉取用户最近 N 页主题贴+回复，聚合月份/时段/吧/词频四个维度。
struct PostAnalysisPage: View {
    let uid: Int64
    let name: String

    @State private var result: AnalysisResult?
    @State private var isLoading = false
    @State private var progressText = ""
    @State private var errorText: String?
    @State private var reloadID = 0

    struct Record {
        var isThread: Bool
        var createTimeSec: Int64
        var forumName: String
        var title: String
        var content: String
    }

    struct Bucket: Identifiable {
        let key: String
        let count: Int
        var id: String { key }
    }

    struct AnalysisResult {
        var total = 0
        var threadCount = 0
        var replyCount = 0
        var forumCount = 0
        var monthBuckets: [Bucket] = []
        var hourBuckets: [Bucket] = []
        var forumBuckets: [Bucket] = []
        var wordBuckets: [Bucket] = []
    }

    var body: some View {
        Group {
            if isLoading && result == nil {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(progressText).font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = errorText, result == nil {
                UnavailableView(title: "加载失败", systemImage: "chart.bar", description: err,
                                retry: { reloadID += 1 })
            } else if let result {
                content(result)
            }
        }
        .navigationTitle("\(name)的发言分析")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: reloadID) { await analyze() }
    }

    @ViewBuilder
    private func content(_ r: AnalysisResult) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let errorText {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("部分发言未能加载：\(errorText)", systemImage: "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("重新分析") { reloadID += 1 }.font(.footnote)
                    }
                }
                // 概览
                HStack {
                    overview("总发言", r.total)
                    Divider()
                    overview("主题贴", r.threadCount)
                    Divider()
                    overview("回复", r.replyCount)
                    Divider()
                    overview("涉及吧", r.forumCount)
                }
                .padding(.vertical, 10)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

                // 按月（Swift Charts，Apple 官方图表框架替换手写柱状）
                section("按月统计") {
                    Chart(r.monthBuckets, id: \.key) { b in
                        BarMark(
                            x: .value("月份", b.key),
                            y: .value("条数", b.count)
                        )
                        .foregroundStyle(Color.accentColor)
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 5))
                    }
                    .frame(height: 140)
                }

                // 按时段（Swift Charts）
                section("按时段统计") {
                    Chart(r.hourBuckets, id: \.key) { b in
                        BarMark(
                            x: .value("时段", b.key),
                            y: .value("条数", b.count)
                        )
                        .foregroundStyle(.orange)
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 8))
                    }
                    .frame(height: 120)
                }

                // 吧排名
                section("常驻吧 TOP10") {
                    ForEach(Array(r.forumBuckets.enumerated()), id: \.offset) { idx, b in
                        HStack {
                            Text("\(idx + 1)").font(.caption.monospacedDigit())
                                .foregroundStyle(idx < 3 ? .red : .secondary).frame(width: 20)
                            Text(forumDisplayName(b.key)).font(.footnote).lineLimit(1)
                            Spacer()
                            Text("\(b.count)").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }

                // 高频词
                section("高频词") {
                    FlowLayoutView(items: r.wordBuckets.prefix(30).map { "\($0.key) \($0.count)" })
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func overview(_ title: String, _ value: Int) -> some View {
        VStack(spacing: 2) {
            Text(shortNum(Int64(value))).font(.headline)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 分析逻辑（对应 Android PostAnalysisViewModel/AnalysisRepository）

    private func analyze() async {
        guard !Task.isCancelled else { return }
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        let maxPages = 5
        var records: [Record] = []
        for isThread in [true, false] {
            for page in 1...maxPages {
                guard !Task.isCancelled else { return }
                progressText = "拉取\(isThread ? "主题贴" : "回复")第 \(page)/\(maxPages) 页…"
                do {
                    let data = try await TiebaExtraEndpoints.userPost(
                        client: .shared, uid: uid, page: page, isThread: isThread)
                    guard !Task.isCancelled else { return }
                    if data.postList.isEmpty { break }
                    for p in data.postList {
                        records.append(Record(
                            isThread: isThread,
                            createTimeSec: Int64(p.createTime),
                            forumName: p.forumName,
                            title: p.title,
                            content: p.contentThread))
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    errorText = error.localizedDescription
                    break
                }
            }
        }
        guard !records.isEmpty else {
            errorText = errorText ?? "没有可分析的公开发言，或对方已隐藏发言记录"
            return
        }
        result = Self.aggregate(records)
    }

    static func aggregate(_ records: [Record]) -> AnalysisResult {
        var r = AnalysisResult()
        r.total = records.count
        r.threadCount = records.filter(\.isThread).count
        r.replyCount = r.total - r.threadCount

        // 按月（对齐 Android monthKeyOf：yyyy-MM）
        var monthMap: [String: Int] = [:]
        var hourCounts = [Int](repeating: 0, count: 24)
        var forumMap: [String: Int] = [:]
        var allText: [String] = []
        let dfMonth = DateFormatter()
        dfMonth.locale = Locale(identifier: "zh_CN")
        dfMonth.dateFormat = "yyyy-MM"
        let cal = Calendar(identifier: .gregorian)
        for rec in records {
            let date = Date(timeIntervalSince1970: TimeInterval(rec.createTimeSec))
            monthMap[dfMonth.string(from: date), default: 0] += 1
            hourCounts[cal.component(.hour, from: date)] += 1
            if !rec.forumName.isEmpty { forumMap[rec.forumName, default: 0] += 1 }
            allText.append("\(rec.title)\n\(rec.content)")
        }
        r.forumCount = forumMap.count
        r.monthBuckets = monthMap.sorted { $0.key < $1.key }.map { Bucket(key: $0.key, count: $0.value) }
        r.hourBuckets = (0..<24).map { Bucket(key: String(format: "%02d时", $0), count: hourCounts[$0]) }
        r.forumBuckets = forumMap.sorted { $0.value > $1.value }.prefix(10)
            .map { Bucket(key: $0.key, count: $0.value) }
        r.wordBuckets = TextAnalyzer.keywords(allText, limit: 50)
            .map { Bucket(key: $0.key, count: $0.value) }
        return r
    }
}

/// 高频词提取：NLTokenizer（Apple 系统自然语言分词，真实中文词级切分，
/// 替换此前手写 2/3-gram + 停用字土法——切分质量与可读性均差）
enum TextAnalyzer {
    /// 多字停用词（整词匹配）
    static let stopWords: Set<String> = ["没有", "自己", "什么", "还是", "就是", "但是",
                                          "可以", "因为", "所以", "如果", "现在", "时候",
                                          "一个", "这个", "不是", "知道", "觉得", "感觉"]

    static func isStop(_ word: String) -> Bool {
        stopWords.contains(word)
    }

    /// 分词计数取 TOP-N（单字与停用词剔除）
    static func keywords(_ texts: [String], limit: Int = 50) -> [(key: String, value: Int)] {
        var counts: [String: Int] = [:]
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.setLanguage(.simplifiedChinese)
        for text in texts {
            guard !text.isEmpty else { continue }
            tokenizer.string = text
            tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
                let word = String(text[range])
                if word.count >= 2, !isStop(word) {
                    counts[word, default: 0] += 1
                }
                return true
            }
        }
        return counts.sorted { $0.value > $1.value }.prefix(limit).map { ($0.key, $0.value) }
    }
}

/// 换行流式布局（Apple SwiftUI Layout 协议标准实现，
/// 替换此前 alignmentGuide + 跨渲染可变状态的 hack——那版在重渲染时会残留错位）
struct FlowLayoutView: View {
    let items: [String]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                Text(item)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.blue.opacity(0.1), in: Capsule())
            }
        }
    }
}

/// 流式换行布局（Layout 协议：测量→逐行放置）
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width == .infinity ? x : width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: .unspecified)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - 图片查看器（对齐 Android PhotoViewActivity：picpage 协议流 + 沉浸式覆盖层）
//
// 与 Android 一致：点击图片只带 picId/初始 url 进来，真正的原图列表由
// `/c/f/pb/picpage` 拉取（img.original.original_src），失败时回退到传入的
// 本地列表（Android Init.Failure 同款降级）。
// 呈现：全屏纯黑覆盖层 + 自绘悬浮按钮（非导航栏"抽屉页"），点按切换控件显隐。

/// 查看器单图条目
struct PicViewItem: Identifiable, Hashable {
    /// picId（从 url 文件名提取，Android ImageUtil.getPicId 对齐）
    let id: String
    /// 展示用地址（优先 bigCdnSrc）
    let url: String
    /// 原图地址（保存/分享用）
    let originUrl: String
}

/// picpage 上下文（提供后进入页面时拉取全帖图集）
struct PicPageContext: Hashable {
    var forumId: Int64
    var forumName: String
    var threadId: Int64
    var seeLz: Bool
    var objType: String
}

/// 只升级实测支持 HTTPS 的图床，避免旧域名的证书错误破坏历史图片。
func tiebaImageURL(_ raw: String) -> URL? {
    var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { return nil }
    let schemeRelative = value.hasPrefix("//")
    if schemeRelative { value = "https:" + value }
    guard let url = URL(string: value), let scheme = url.scheme?.lowercased(),
          let host = url.host?.lowercased(), ["http", "https"].contains(scheme) else { return nil }
    guard url.port == nil else { return url }
    var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    switch host {
    case "imgsrc.baidu.com", "imgsa.baidu.com", "tiebapic.baidu.com", "imgsrc.bdimg.com", "gss0.bdstatic.com":
        guard scheme == "http" else { return url }
        components?.scheme = "https"
    case "tb.himg.baidu.com", "static.tieba.baidu.com", "imgsrc.hiphotos.baidu.com", "imgsa.hiphotos.baidu.com":
        guard schemeRelative else { return url }
        components?.scheme = "http"
    default:
        return url
    }
    return components?.url ?? url
}

/// Android ImageUtil.getPicId 对齐：取 url 文件名去扩展名
func tiebaPicId(from urlString: String) -> String {
    guard let url = URL(string: urlString), !url.lastPathComponent.isEmpty else {
        return urlString
    }
    return (url.lastPathComponent as NSString).deletingPathExtension.isEmpty
        ? url.lastPathComponent
        : (url.lastPathComponent as NSString).deletingPathExtension
}
