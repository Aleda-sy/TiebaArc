import SwiftUI
import Observation
import UIKit

struct ThreadShareSheet: UIViewControllerRepresentable {
    let text: String
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [text], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

enum TiebaShareText {
    static func thread(title: String, tid: Int64) -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = "https://tieba.baidu.com/p/\(tid)"
        return title.isEmpty ? url : title + "\n" + url
    }
}

enum FeedCardPresentation: Equatable {
    enum Destination: Equatable { case thread, photoViewer }
    case compact, waterfall

    var imageDestination: Destination { self == .compact ? .photoViewer : .thread }
    var textDestination: Destination { .thread }
}

enum FeedWaterfallMetrics {
    static let gap: CGFloat = 14
    static let horizontalMargin: CGFloat = 16

    struct Placement: Equatable {
        let column: Int
        let y: CGFloat
    }

    static func columnCount(for width: CGFloat) -> Int {
        guard width.isFinite else { return 4 }
        // Keep full-size iPad portrait readable; reserve four columns for ultra-wide windows.
        if width < 1_100 { return 2 }
        return width < 1_500 ? 3 : 4
    }

    static func imageRatio(width: CGFloat, height: CGFloat) -> CGFloat {
        guard width > 0, height > 0, width.isFinite, height.isFinite else { return 1 }
        return min(1.45, max(0.72, width / height))
    }

    static func placements(heights: [CGFloat], columns: Int) -> [Placement] {
        var offsets = Array(repeating: CGFloat.zero, count: max(1, columns))
        return heights.map { height in
            let column = offsets.indices.min { offsets[$0] < offsets[$1] } ?? 0
            let placement = Placement(column: column, y: offsets[column])
            offsets[column] += max(0, height) + gap
            return placement
        }
    }
}

/// Measures the real text/image height, then places each card in the shortest column.
/// The owner supplies scrolling and pagination; this layout never nests a ScrollView.
struct FeedWaterfallLayout: Layout {
    struct Cache {
        var width: CGFloat = -1
        var sizes: [CGSize] = []
        var placements: [FeedWaterfallMetrics.Placement] = []
        var columnWidth: CGFloat = 0
        var height: CGFloat = 0
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.width = -1
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        measure(width: proposal.width ?? 744, subviews: subviews, cache: &cache)
        return CGSize(width: cache.width, height: cache.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        measure(width: bounds.width, subviews: subviews, cache: &cache)
        for (index, subview) in subviews.enumerated() {
            let placement = cache.placements[index]
            subview.place(at: CGPoint(x: bounds.minX + CGFloat(placement.column) * (cache.columnWidth + FeedWaterfallMetrics.gap),
                                     y: bounds.minY + placement.y),
                          anchor: .topLeading,
                          proposal: ProposedViewSize(width: cache.columnWidth, height: cache.sizes[index].height))
        }
    }

    private func measure(width: CGFloat, subviews: Subviews, cache: inout Cache) {
        let width = width.isFinite ? max(1, width) : 744
        guard cache.width != width || cache.sizes.count != subviews.count else { return }
        let columns = FeedWaterfallMetrics.columnCount(for: width + FeedWaterfallMetrics.horizontalMargin * 2)
        let columnWidth = max(1, (width - CGFloat(columns - 1) * FeedWaterfallMetrics.gap) / CGFloat(columns))
        let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)) }
        let placements = FeedWaterfallMetrics.placements(heights: sizes.map(\.height), columns: columns)
        cache = Cache(width: width, sizes: sizes, placements: placements, columnWidth: columnWidth,
                      height: zip(sizes, placements).map { $0.0.height + $0.1.y }.max() ?? 0)
    }
}

struct FeedAgreementState: Equatable {
    var isLiked: Bool
    var count: Int64
    var isSubmitting = false

    init(thread: Tieba_ThreadInfo) {
        isLiked = thread.agree.hasAgree_p == 1
        // Android FeedCard reads the top-level count and the nested agreement flag.
        count = max(0, thread.agreeNum != 0 ? Int64(thread.agreeNum) : thread.agree.agreeNum)
    }

    mutating func beginToggle() {
        isLiked.toggle()
        count = isLiked ? (count == .max ? count : count + 1) : max(0, count - 1)
        isSubmitting = true
    }
}

/// Shared by both feed presentations. Account keys prevent one account's optimistic
/// state from appearing after switching accounts; stale row values cannot undo a tap.
@MainActor
@Observable
final class FeedAgreementStore {
    typealias Operation = @MainActor (Int64, Int64, Int) async throws -> Void
    static let shared = FeedAgreementStore()

    private struct Key: Hashable {
        let accountID: String?
        let threadID: Int64
    }

    private struct Entry {
        var server: FeedAgreementState
        var current: FeedAgreementState
    }

    private var entries: [Key: Entry] = [:]

    func state(for thread: Tieba_ThreadInfo, accountID: String?) -> FeedAgreementState {
        entries[Key(accountID: accountID, threadID: thread.tid)]?.current ?? FeedAgreementState(thread: thread)
    }

    func synchronize(thread: Tieba_ThreadInfo, accountID: String?) {
        let key = Key(accountID: accountID, threadID: thread.tid)
        let server = FeedAgreementState(thread: thread)
        if let entry = entries[key] {
            guard !entry.current.isSubmitting, entry.server != server else { return }
        }
        entries[key] = Entry(server: server, current: server)
    }

    func toggle(thread: Tieba_ThreadInfo, accountID: String?, safeMode: Bool,
                operation: Operation = { tid, pid, op in
                    try await TiebaWriteEndpoints.agree(threadId: tid, postId: pid, opType: op)
                }) async -> String? {
        guard let accountID, !accountID.isEmpty else { return "请先登录后再点赞" }
        guard !safeMode else { return "安全模式已开启，写操作被拦截" }
        guard thread.tid > 0, thread.firstPostID > 0 else { return "暂时无法点赞，请进入帖子后重试" }
        let key = Key(accountID: accountID, threadID: thread.tid)
        synchronize(thread: thread, accountID: accountID)
        guard var entry = entries[key], !entry.current.isSubmitting else { return nil }
        let previous = entry.current
        entry.current.beginToggle()
        entries[key] = entry
        do {
            try await operation(thread.tid, thread.firstPostID, entry.current.isLiked ? 0 : 1)
            entries[key]?.current.isSubmitting = false
            return nil
        } catch {
            entries[key]?.current = previous
            return error.localizedDescription
        }
    }
}

@MainActor
struct FeedLikeButton: View {
    let thread: Tieba_ThreadInfo
    var store = FeedAgreementStore.shared
    @Environment(AppState.self) private var appState
    @Bindable private var prefs = AppPreferences.shared
    @State private var errorText: String?

    private var accountID: String? { appState.isLoggedIn ? appState.account?.uid : nil }

    var body: some View {
        let state = store.state(for: thread, accountID: accountID)
        Button {
            Task {
                errorText = await store.toggle(thread: thread, accountID: accountID, safeMode: prefs.safeMode)
            }
        } label: {
            Label(shortNum(state.count), systemImage: state.isLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(state.isLiked ? Color.accentColor : .secondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state.isSubmitting)
        .accessibilityLabel(state.isLiked ? "取消点赞，\(state.count)赞" : "点赞，\(state.count)赞")
        .accessibilityIdentifier("feed.like.\(thread.tid)")
        .onChange(of: thread, initial: true) { _, value in store.synchronize(thread: value, accountID: accountID) }
        .onChange(of: accountID) { _, value in store.synchronize(thread: thread, accountID: value) }
        .alert("提示", isPresented: Binding(get: { errorText != nil },
                                           set: { if !$0 { errorText = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(errorText ?? "") }
        .dockModal(isPresented: errorText != nil)
    }
}
