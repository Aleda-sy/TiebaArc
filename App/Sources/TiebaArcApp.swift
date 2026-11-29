import SwiftUI
import os

/// Immutable process-wide screen snapshot used by protocol request builders.
enum UIScreenCompat {
    private static let metrics = OSAllocatedUnfairLock(initialState: ScreenMetrics(pixelSize: .zero))

    @MainActor static func capture(_ pixelSize: CGSize) {
        metrics.withLock { $0 = ScreenMetrics(pixelSize: pixelSize) }
    }

    static var width: Int { metrics.withLock { $0.width } }
    static var height: Int { metrics.withLock { $0.height } }
    static var density: Double { 3.0 }
}

private struct WindowMetricsReader: UIViewRepresentable {
    func makeUIView(context: Context) -> MetricsView { MetricsView() }
    func updateUIView(_ view: MetricsView, context: Context) { view.capture() }

    final class MetricsView: UIView {
        override func didMoveToWindow() { super.didMoveToWindow(); capture() }
        override func layoutSubviews() { super.layoutSubviews(); capture() }
        func capture() {
            guard let window, window.bounds.width > 0, window.bounds.height > 0 else { return }
            let scale = window.screen.scale
            UIScreenCompat.capture(CGSize(width: window.bounds.width * scale,
                                          height: window.bounds.height * scale))
        }
    }
}

@main
struct TiebaArcApp: App {
    @State private var appState = AppState()

    init() {
        // 图片缓存扩容（默认 URLCache 太小导致列表图片反复重下；Android 用 Fresco/OkHttp 大缓存）
        URLCache.shared = URLCache(memoryCapacity: 64 * 1024 * 1024,
                                   diskCapacity: 256 * 1024 * 1024,
                                   diskPath: "com.tieba.arc.url-cache")
        KingfisherManager.shared.cache = ImageCache(name: "com.tieba.arc.images")
        #if DEBUG
        if DebugOfflineURLProtocol.enabled {
            DebugOfflineScenario.prepareImages()
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [DebugOfflineURLProtocol.self]
            KingfisherManager.shared.downloader.sessionConfiguration = configuration
            KingfisherManager.shared.cache = ImageCache(name: "com.tieba.arc.p53b-offline-images")
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
                .background(WindowMetricsReader().frame(width: 1, height: 1).allowsHitTesting(false))
        }
    }
}
