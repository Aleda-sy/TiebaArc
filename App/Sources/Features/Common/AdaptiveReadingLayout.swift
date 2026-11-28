import SwiftUI
import UIKit

private struct TiebaWindowSizeKey: EnvironmentKey {
    static let defaultValue: CGSize = .zero
}

extension EnvironmentValues {
    var tiebaWindowSize: CGSize {
        get { self[TiebaWindowSizeKey.self] }
        set { self[TiebaWindowSizeKey.self] = newValue }
    }
}

private struct WindowSizeProbe: UIViewRepresentable {
    var onChange: (CGSize) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isHidden = true
        view.isUserInteractionEnabled = false
        view.onChange = onChange
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.onChange = onChange
        uiView.reportWindowSize()
    }

    final class ProbeView: UIView {
        var onChange: ((CGSize) -> Void)?
        private var lastSize: CGSize = .zero

        override func didMoveToWindow() {
            super.didMoveToWindow()
            reportWindowSize()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            reportWindowSize()
        }

        func reportWindowSize() {
            guard let size = window?.bounds.size, size.width > 0, size.height > 0 else { return }
            guard abs(size.width - lastSize.width) > 0.5 || abs(size.height - lastSize.height) > 0.5 else { return }
            lastSize = size
            DispatchQueue.main.async { [weak self] in
                guard let self, let onChange = self.onChange else { return }
                onChange(size)
            }
        }
    }
}

private struct ObserveTiebaWindowSize: ViewModifier {
    @State private var windowSize: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .environment(\.tiebaWindowSize, windowSize)
            .background {
                WindowSizeProbe { size in
                    if abs(size.width - windowSize.width) > 0.5 || abs(size.height - windowSize.height) > 0.5 {
                        windowSize = size
                    }
                }
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
            }
    }
}

private struct AdaptiveReadingWidth: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: horizontalSizeClass == .regular ? 800 : .infinity)
            .frame(maxWidth: .infinity)
    }
}

extension View {
    func adaptiveReadingWidth() -> some View {
        modifier(AdaptiveReadingWidth())
    }

    func observeTiebaWindowSize() -> some View {
        modifier(ObserveTiebaWindowSize())
    }
}
