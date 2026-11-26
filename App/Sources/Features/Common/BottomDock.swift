import SwiftUI
import Observation
import UIKit

enum BottomDockMode: Equatable {
    case tabs
    case thread(Int64)
    case hidden
}

struct BottomDockThread {
    let threadID: Int64
    let postID: Int64
    let isLiked: Bool
    let count: Int64
    let reply: () -> Void
}

/// Each stack publishes only its visible destination. Modal suppression never changes its inset.
@MainActor
@Observable
final class BottomDockState {
    private struct Destination {
        let owner: UUID
        let routeThreadID: Int64?
        let thread: BottomDockThread?
        let presented: Bool
    }
    private var destinations: [Int: Destination] = [:]
    private var modalOwners: Set<UUID> = []
    var keyboardVisible = false

    func showThread(tab: Int, owner: UUID, controls: BottomDockThread?, presented: Bool, threadID: Int64? = nil) {
        destinations[tab] = Destination(owner: owner, routeThreadID: threadID ?? controls?.threadID,
                                        thread: controls, presented: presented)
    }

    func updateThread(tab: Int, owner: UUID, controls: BottomDockThread?, presented: Bool, threadID: Int64? = nil) {
        guard destinations[tab]?.owner == owner else { return }
        destinations[tab] = Destination(owner: owner, routeThreadID: threadID ?? controls?.threadID,
                                        thread: controls, presented: presented)
    }

    func hide(tab: Int, owner: UUID) {
        destinations[tab] = Destination(owner: owner, routeThreadID: nil, thread: nil, presented: false)
    }

    func clear(tab: Int, owner: UUID) {
        guard destinations[tab]?.owner == owner else { return }
        destinations[tab] = nil
    }

    func setModal(_ presented: Bool, owner: UUID) {
        if presented { modalOwners.insert(owner) }
        else { modalOwners.remove(owner) }
    }

    func mode(tab: Int, isRoot: Bool, safeMode: Bool) -> BottomDockMode {
        if isRoot { return .tabs }
        guard !safeMode, let thread = destinations[tab]?.thread else { return .hidden }
        return .thread(thread.threadID)
    }

    func controls(tab: Int) -> BottomDockThread? { destinations[tab]?.thread }

    /// The path is authoritative before a pushed view appears or its first request returns.
    func mode(tab: Int, route: AppRoute?, safeMode: Bool) -> BottomDockMode {
        guard let route else { return .tabs }
        guard !safeMode, case .thread(let id, _, _, _, _, _) = route else { return .hidden }
        if let destination = destinations[tab], destination.routeThreadID == id,
           destination.thread == nil { return .hidden }
        return .thread(id)
    }

    func controls(tab: Int, route: AppRoute?) -> BottomDockThread? {
        guard let route, case .thread(let id, _, _, _, _, _) = route else { return nil }
        if let thread = destinations[tab]?.thread, thread.threadID == id { return thread }
        return BottomDockThread(threadID: id, postID: 0, isLiked: false, count: 0, reply: {})
    }

    func isSuppressed(tab: Int) -> Bool {
        keyboardVisible || !modalOwners.isEmpty || destinations[tab]?.presented == true
    }

    func reset() {
        destinations = [:]
        modalOwners = []
        keyboardVisible = false
    }
}

private struct BottomDockKey: EnvironmentKey {
    static let defaultValue: BottomDockState? = nil
}
private struct BottomDockTabKey: EnvironmentKey {
    static let defaultValue = 0
}
extension EnvironmentValues {
    var bottomDock: BottomDockState? {
        get { self[BottomDockKey.self] }
        set { self[BottomDockKey.self] = newValue }
    }
    var bottomDockTab: Int {
        get { self[BottomDockTabKey.self] }
        set { self[BottomDockTabKey.self] = newValue }
    }
}

extension View {
    func threadBottomDock(threadID: Int64, postID: Int64, isLiked: Bool, count: Int64,
                          visible: Bool, presented: Bool = false, reply: @escaping () -> Void) -> some View {
        modifier(ThreadBottomDockRegistration(threadID: threadID, postID: postID, isLiked: isLiked,
                                              count: count, visible: visible, presented: presented, reply: reply))
    }

    func dockModal(isPresented: Bool) -> some View {
        modifier(DockModalRegistration(presented: isPresented))
    }

    func dockSecondaryDestination(enabled: Bool = true) -> some View {
        modifier(DockSecondaryRegistration(enabled: enabled))
    }
}

private struct ThreadBottomDockRegistration: ViewModifier {
    let threadID: Int64
    let postID: Int64
    let isLiked: Bool
    let count: Int64
    let visible: Bool
    let presented: Bool
    let reply: () -> Void
    @Environment(\.bottomDock) private var dock
    @Environment(\.bottomDockTab) private var tab
    @State private var owner = UUID()
    @State private var active = false

    private struct Inputs: Equatable {
        let threadID: Int64
        let postID: Int64
        let isLiked: Bool
        let count: Int64
        let visible: Bool
        let presented: Bool
    }

    func body(content: Content) -> some View {
        content
            .onAppear { active = true; publish(claim: true) }
            .onChange(of: Inputs(threadID: threadID, postID: postID, isLiked: isLiked,
                                 count: count, visible: visible, presented: presented)) { _, _ in publish() }
            .onDisappear { active = false; dock?.clear(tab: tab, owner: owner) }
    }

    private func publish(claim: Bool = false) {
        guard active else { return }
        let controls = visible ? BottomDockThread(threadID: threadID, postID: postID,
                                                  isLiked: isLiked, count: count, reply: reply) : nil
        if claim { dock?.showThread(tab: tab, owner: owner, controls: controls, presented: presented, threadID: threadID) }
        else { dock?.updateThread(tab: tab, owner: owner, controls: controls, presented: presented, threadID: threadID) }
    }
}

private struct DockSecondaryRegistration: ViewModifier {
    let enabled: Bool
    @Environment(\.bottomDock) private var dock
    @Environment(\.bottomDockTab) private var tab
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { if enabled { dock?.hide(tab: tab, owner: owner) } }
            .onDisappear { if enabled { dock?.clear(tab: tab, owner: owner) } }
    }
}

private struct DockModalRegistration: ViewModifier {
    let presented: Bool
    @Environment(\.bottomDock) private var dock
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        content
            .onChange(of: presented, initial: true) { _, value in dock?.setModal(value, owner: owner) }
            .onDisappear { dock?.setModal(false, owner: owner) }
    }
}

/// The namespace and GlassEffectContainer stay at the root across all four live stacks.
@MainActor
struct BottomDock: View {
    let mode: BottomDockMode
    let thread: BottomDockThread?
    @Binding var selection: Int
    let hideExplore: Bool
    let badge: Int
    let suppressed: Bool
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var animation: Animation {
        reduceMotion ? .easeInOut(duration: 0.16) : .spring(response: 0.36, dampingFraction: 0.84)
    }

    var body: some View {
        Group {
            if #available(iOS 26, *) {
                GlassEffectContainer(spacing: 10) { shapes }
            } else {
                shapes
            }
        }
        .frame(maxWidth: 460)
        .padding(.horizontal, 16)
        .padding(.bottom, mode == .hidden ? 0 : 6)
        .padding(.top, mode == .hidden ? 0 : 8)
        .frame(maxWidth: .infinity)
        .opacity(suppressed ? 0 : 1)
        .allowsHitTesting(!suppressed && mode != .hidden)
        .accessibilityHidden(suppressed || mode == .hidden)
        .animation(animation, value: mode)
        .animation(animation, value: suppressed)
    }

    @ViewBuilder private var shapes: some View {
        HStack(spacing: 10) {
            switch mode {
            case .tabs:
                tabButtons
                    .modifier(DockSurface(namespace: namespace, id: "tieba.dock.primary"))
                    .transition(entrance)
            case .thread:
                if let thread {
                    Button(action: thread.reply) {
                        Label("回复", systemImage: "arrowshape.turn.up.left")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .padding(.horizontal, 20)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(DockPressStyle())
                    .modifier(DockSurface(namespace: namespace, id: "tieba.dock.primary"))
                    .accessibilityIdentifier("dock.reply")
                    .transition(entrance)
                    LikeButton(threadId: thread.threadID, postId: thread.postID,
                               isLiked: thread.isLiked, count: thread.count, toolbar: true)
                        .buttonStyle(DockPressStyle())
                        .frame(minWidth: 82, minHeight: 52)
                        .modifier(DockSurface(namespace: namespace, id: "tieba.dock.agree"))
                        .id(thread.threadID)
                        .accessibilityIdentifier("dock.agree")
                        .transition(entrance)
                }
            case .hidden:
                EmptyView()
            }
        }
    }

    private var entrance: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.88, anchor: .bottom))
            .combined(with: .offset(y: 10))
    }

    private var tabButtons: some View {
        HStack(spacing: 0) {
            if !hideExplore { tab(0, title: "发现", icon: "safari", selectedIcon: "safari.fill") }
            tab(1, title: "进吧", icon: "square.grid.2x2", selectedIcon: "square.grid.2x2.fill")
            tab(2, title: "通知", icon: "bell", selectedIcon: "bell.fill")
            tab(3, title: "我的", icon: "person.crop.circle", selectedIcon: "person.crop.circle.fill")
        }
        .padding(5)
    }

    private func tab(_ index: Int, title: String, icon: String, selectedIcon: String) -> some View {
        Button {
            withAnimation(animation) { selection = index }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: selection == index ? selectedIcon : icon)
                    .font(.system(size: 19, weight: .medium))
                    .overlay(alignment: .topTrailing) {
                        if index == 2, badge > 0 {
                            Text(badge > 99 ? "99+" : String(badge))
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4).frame(minWidth: 15, minHeight: 15)
                                .background(.red, in: Capsule()).offset(x: 12, y: -6)
                        }
                    }
                Text(title).font(.system(size: 10, weight: selection == index ? .semibold : .medium))
            }
            .foregroundStyle(selection == index ? Color.accentColor : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background {
                if selection == index {
                    if reduceMotion {
                        Capsule().fill(.primary.opacity(reduceTransparency ? 0.16 : 0.09))
                    } else {
                        Capsule().fill(.primary.opacity(reduceTransparency ? 0.16 : 0.09))
                            .matchedGeometryEffect(id: "tieba.dock.selection", in: namespace)
                    }
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(DockPressStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selection == index ? [.isSelected] : [])
        .accessibilityIdentifier("dock.tab.\(index)")
    }
}

private struct DockSurface: ViewModifier {
    let namespace: Namespace.ID
    let id: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26, *), !reduceTransparency {
            if reduceMotion {
                content.glassEffect(.regular.interactive(), in: .capsule)
            } else {
                content
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .glassEffectID(id, in: namespace)
            }
        } else {
            let surface = content
                .background {
                    if reduceTransparency { Capsule().fill(Color(.secondarySystemBackground)) }
                    else { Capsule().fill(.ultraThinMaterial) }
                }
                .overlay { Capsule().strokeBorder(.primary.opacity(0.12), lineWidth: 0.5).allowsHitTesting(false) }
                .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            if reduceMotion { surface }
            else { surface.matchedGeometryEffect(id: id, in: namespace) }
        }
    }
}

private struct DockPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.8), value: configuration.isPressed)
    }
}
