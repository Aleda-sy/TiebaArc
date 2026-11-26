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

@main
struct TiebaArcApp: App {
    @State private var appState = AppState()

    init() {
        #if DEBUG
        if P34ScenarioURLProtocol.enabled {
            P34Scenario.prepareImages()
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [P34ScenarioURLProtocol.self]
            KingfisherManager.shared.downloader.sessionConfiguration = configuration
        }
        #endif
        UIScreenCompat.capture(UIScreen.main.nativeBounds.size)
        // 图片缓存扩容（默认 URLCache 太小导致列表图片反复重下；Android 用 Fresco/OkHttp 大缓存）
        URLCache.shared = URLCache(memoryCapacity: 64 * 1024 * 1024,
                                   diskCapacity: 256 * 1024 * 1024,
                                   diskPath: "com.tieba.arc.url-cache")
        KingfisherManager.shared.cache = ImageCache(name: "com.tieba.arc.images")
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
        }
    }
}
