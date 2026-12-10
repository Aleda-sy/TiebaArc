import SwiftUI
import UIKit

enum TabReselectionPolicy {
    static func shouldDispatch(isSelected: Bool, depth: Int, isTransitioning: Bool,
                               hasPresentedController: Bool) -> Bool {
        isSelected && depth == 1 && !isTransitioning && !hasPresentedController
    }

    static func shouldPopToRoot(isSelected: Bool, depth: Int, isTransitioning: Bool,
                                hasPresentedController: Bool) -> Bool {
        isSelected && depth > 1 && !isTransitioning && !hasPresentedController
    }
}

struct TabReselectionState {
    enum Action: Equatable { case ignore, scrollToTop, refresh }
    private enum Phase: Equatable { case idle, returningToTop, refreshing }
    private var phase: Phase = .idle
    private var offset: CGFloat = 0

    mutating func observe(offset: CGFloat) {
        self.offset = max(0, offset)
        if phase == .returningToTop, self.offset <= 8 { phase = .idle }
    }

    mutating func select(isLoading: Bool) -> Action {
        // A finger can interrupt scrollToTop. A later tap must be able to resume it.
        if offset > 8 {
            if phase != .refreshing { phase = .returningToTop }
            return .scrollToTop
        }
        guard phase != .refreshing else { return .ignore }
        guard !isLoading else { return .ignore }
        phase = .refreshing
        return .refresh
    }

    mutating func finishRefresh() { phase = .idle }
}

@MainActor
final class TabReselectionCenter {
    static let shared = TabReselectionCenter()
    private var handlers: [Int: [UUID: () -> Void]] = [:]

    func register(tab: Int, id: UUID, handler: @escaping () -> Void) {
        handlers[tab, default: [:]][id] = handler
    }

    func unregister(tab: Int, id: UUID) {
        handlers[tab]?.removeValue(forKey: id)
        if handlers[tab]?.isEmpty == true { handlers[tab] = nil }
    }

    func reselect(tab: Int) {
        handlers[tab]?.values.first?()
    }
}

private struct RootTabOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct RootTabScrollObserver: ViewModifier {
    let onOffset: (CGFloat) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                onOffset(offset)
            }
        } else {
            content.onPreferenceChange(RootTabOffsetKey.self, perform: onOffset)
        }
    }
}

@MainActor
private final class RootTabScrollHandle {
    weak var scrollView: UIScrollView?
}

private struct RootTabScrollResolver: UIViewRepresentable {
    let handle: RootTabScrollHandle

    func makeUIView(context: Context) -> ResolverView {
        let view = ResolverView()
        view.handle = handle
        return view
    }

    func updateUIView(_ view: ResolverView, context: Context) {
        view.handle = handle
        view.resolveScrollView()
    }

    final class ResolverView: UIView {
        weak var handle: RootTabScrollHandle?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            resolveScrollView()
        }

        func resolveScrollView() {
            var candidate = superview
            while let view = candidate {
                if let scrollView = view as? UIScrollView {
                    handle?.scrollView = scrollView
                    return
                }
                candidate = view.superview
            }
        }
    }
}

/// Keeps the native scroll/refresh hierarchy; only the selected root receives UIKit reselects.
@MainActor
struct RootTabScrollView<Content: View>: View {
    let tab: Int
    let isRefreshing: Bool
    let onRefresh: () async -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reselection = TabReselectionState()
    @State private var refreshingFromTab = false
    @State private var coordinateSpace = UUID()
    @State private var topAnchor = UUID()
    @State private var scrollHandle = RootTabScrollHandle()
    @State private var registrationID = UUID()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                content()
                    .id(topAnchor)
                    .background {
                        GeometryReader { geometry in
                            Color.clear.preference(key: RootTabOffsetKey.self,
                                                   value: -geometry.frame(in: .named(coordinateSpace)).minY)
                        }
                    }
                    .background {
                        RootTabScrollResolver(handle: scrollHandle)
                            .frame(width: 0, height: 0)
                    }
            }
            .coordinateSpace(name: coordinateSpace)
            .modifier(RootTabScrollObserver { reselection.observe(offset: $0) })
            .onAppear {
                registrationID = UUID()
                TabReselectionCenter.shared.register(tab: tab, id: registrationID) {
                    handleReselection(proxy: proxy)
                }
            }
            .onDisappear {
                TabReselectionCenter.shared.unregister(tab: tab, id: registrationID)
            }
            .overlay(alignment: .top) {
                if refreshingFromTab {
                    ProgressView("正在刷新")
                        .font(.caption)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .glassSurface(in: Capsule())
                        .padding(.top, 8)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("rootTab.refresh.\(tab)")
                }
            }
        }
    }

    private func handleReselection(proxy: ScrollViewProxy) {
        switch reselection.select(isLoading: isRefreshing) {
        case .ignore:
            break
        case .scrollToTop:
            scrollToTop(proxy: proxy)
        case .refresh:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            refreshingFromTab = true
            Task { @MainActor in
                await onRefresh()
                refreshingFromTab = false
                reselection.finishRefresh()
            }
        }
    }

    private func scrollToTop(proxy: ScrollViewProxy) {
        guard let scrollView = scrollHandle.scrollView else {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) {
                proxy.scrollTo(topAnchor, anchor: .top)
            }
            return
        }
        let target = CGPoint(x: scrollView.contentOffset.x,
                             y: -scrollView.adjustedContentInset.top)
        scrollView.setContentOffset(target, animated: !reduceMotion)
    }
}
