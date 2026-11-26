import SwiftUI
import UIKit

enum TabReselectionPolicy {
    static func shouldDispatch(isSelected: Bool, depth: Int, isTransitioning: Bool,
                               hasPresentedController: Bool) -> Bool {
        isSelected && depth == 1 && !isTransitioning && !hasPresentedController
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
        guard phase != .refreshing else { return .ignore }
        if offset > 8 {
            phase = .returningToTop
            return .scrollToTop
        }
        guard !isLoading else { return .ignore }
        phase = .refreshing
        return .refresh
    }

    mutating func finishRefresh() { phase = .idle }
}

@MainActor
final class TabReselectionCenter {
    static let shared = TabReselectionCenter()
    static let notification = Notification.Name("com.tieba.arc.rootTabReselected")

    func reselect(tab: Int) {
        NotificationCenter.default.post(name: Self.notification, object: nil, userInfo: ["tab": tab])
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
    @State private var isVisible = false
    @State private var coordinateSpace = UUID()
    @State private var topAnchor = UUID()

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
            }
            .coordinateSpace(name: coordinateSpace)
            .modifier(RootTabScrollObserver { reselection.observe(offset: $0) })
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
            .onReceive(NotificationCenter.default.publisher(for: TabReselectionCenter.notification)) { event in
                guard isVisible, event.userInfo?["tab"] as? Int == tab else { return }
                switch reselection.select(isLoading: isRefreshing) {
                case .ignore:
                    break
                case .scrollToTop:
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) {
                        proxy.scrollTo(topAnchor, anchor: .top)
                    }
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
            .overlay(alignment: .top) {
                if refreshingFromTab {
                    ProgressView("正在刷新")
                        .font(.caption)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.top, 8)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("rootTab.refresh.\(tab)")
                }
            }
        }
    }
}
