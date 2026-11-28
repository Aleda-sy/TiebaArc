import SwiftUI

/// Greedy column placement keeps each card directly below its predecessor.
struct FeedWaterfallPlan {
    let columnWidth: CGFloat
    let frames: [CGRect]
    let height: CGFloat

    init(width: CGFloat, columns: Int, spacing: CGFloat, heights: [CGFloat]) {
        let width = width.isFinite && width > 0 ? width : 744
        let columns = min(3, max(1, columns))
        let spacing = spacing.isFinite ? max(0, spacing) : 12
        columnWidth = max(1, (width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
        var bottoms = Array(repeating: CGFloat.zero, count: columns)
        var populated = Array(repeating: false, count: columns)
        var frames: [CGRect] = []
        frames.reserveCapacity(heights.count)
        for rawHeight in heights {
            let column = bottoms.indices.min { bottoms[$0] < bottoms[$1] } ?? 0
            let y = bottoms[column] + (populated[column] ? spacing : 0)
            let height = rawHeight.isFinite ? max(0, rawHeight) : 0
            frames.append(CGRect(x: CGFloat(column) * (columnWidth + spacing), y: y,
                                 width: columnWidth, height: height))
            bottoms[column] = y + height
            populated[column] = true
        }
        self.frames = frames
        height = bottoms.max() ?? 0
    }
}

/// Measures standard feed cards at their real column width without height-to-State feedback.
/// Cards keep one ForEach identity as their measured positions or window width change.
struct FeedWaterfallLayout: Layout {
    var columns: Int? = nil
    var spacing: CGFloat = FeedGridMetrics.gap

    struct Cache {
        var width: CGFloat = 0
        var columns: Int = 0
        var plan = FeedWaterfallPlan(width: 744, columns: 2, spacing: 12, heights: [])
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.width = 0
        cache.columns = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = resolvedWidth(proposal.width)
        measure(width: width, subviews: subviews, cache: &cache)
        return CGSize(width: width, height: cache.plan.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
                       cache: inout Cache) {
        let resolvedColumns = effectiveColumns(for: resolvedWidth(bounds.width))
        if cache.width != bounds.width || cache.columns != resolvedColumns || cache.plan.frames.count != subviews.count {
            measure(width: resolvedWidth(bounds.width), subviews: subviews, cache: &cache)
        }
        for (subview, frame) in zip(subviews, cache.plan.frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          anchor: .topLeading,
                          proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func resolvedWidth(_ proposed: CGFloat?) -> CGFloat {
        guard let proposed, proposed.isFinite, proposed > 0 else { return 744 }
        return proposed
    }

    private func effectiveColumns(for width: CGFloat) -> Int {
        if let columns { return FeedGridMetrics.clampColumns(columns) }
        return FeedGridMetrics.columnCount(for: width + 2 * FeedGridMetrics.horizontalMargin)
    }

    private func measure(width: CGFloat, subviews: Subviews, cache: inout Cache) {
        let resolvedColumns = effectiveColumns(for: width)
        let columnWidth = max(1, (width - CGFloat(resolvedColumns - 1) * spacing) / CGFloat(resolvedColumns))
        let proposal = ProposedViewSize(width: columnWidth, height: nil)
        let heights = subviews.map { $0.sizeThatFits(proposal).height }
        cache.width = width
        cache.columns = resolvedColumns
        cache.plan = FeedWaterfallPlan(width: width, columns: resolvedColumns, spacing: spacing, heights: heights)
    }
}
