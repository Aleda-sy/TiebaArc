import SwiftUI
import UIKit

enum ForumHeroLayout {
    static let blurStart: CGFloat = 0.55

    static func blurOpacity(at fraction: CGFloat) -> CGFloat {
        min(1, max(0, (fraction - blurStart) / (1 - blurStart)))
    }

    static func stretch(for offset: CGFloat) -> CGFloat { max(0, offset) }
}

/// Clear source pixels above; progressively stronger, masked copies only below 55%.
/// Uses public image blur APIs, with no private variable-blur filters or stacked glass.
struct ForumHeroArtwork: View {
    let url: URL?
    @State private var loadedImage: UIImage?

    var body: some View {
        GeometryReader { geometry in
            RemoteImage(url: url, allowsRetry: false, onImageLoaded: { loadedImage = $0 })
                .overlay {
                    if let image = loadedImage {
                        ForEach(0..<3) { index in
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .clipped()
                                .blur(radius: CGFloat(4 + index * 6), opaque: true)
                                .mask {
                                    LinearGradient(stops: [
                                        .init(color: .clear, location: 0),
                                        .init(color: .clear, location: ForumHeroLayout.blurStart + CGFloat(index) * 0.1),
                                        .init(color: .black, location: 0.78 + CGFloat(index) * 0.1),
                                        .init(color: .black, location: 1)
                                    ], startPoint: .top, endPoint: .bottom)
                                }
                        }
                    }
                }
                .overlay {
                    // A subtle top scrim protects the native white back/search controls.
                    LinearGradient(stops: [
                        .init(color: .black.opacity(0.32), location: 0),
                        .init(color: .clear, location: 0.30),
                        .init(color: .clear, location: ForumHeroLayout.blurStart),
                        .init(color: .black.opacity(0.68), location: 0.9),
                        .init(color: .black.opacity(0.72), location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.clear, Color(.systemBackground)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 24)
                }
                .clipped()
                .onChange(of: url) { _, _ in loadedImage = nil }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Per-host appearance avoids leaking the forum's white chrome into the next pushed page.
struct ForumNavigationChrome: UIViewControllerRepresentable {
    let progress: CGFloat

    func makeUIViewController(context: Context) -> Anchor { Anchor() }

    func updateUIViewController(_ controller: Anchor, context: Context) {
        controller.progress = progress
        controller.apply()
    }

    final class Anchor: UIViewController {
        var progress: CGFloat = 0
        override func loadView() { view = UIView(); view.isUserInteractionEnabled = false }
        override func didMove(toParent parent: UIViewController?) { super.didMove(toParent: parent); apply() }
        override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); apply() }

        func apply() {
            var ancestor = parent
            while let controller = ancestor {
                if let host = controller as? TiebaHostingController {
                    host.forumChromeProgress = progress
                    host.applyNavigationChrome()
                    return
                }
                ancestor = controller.parent
            }
        }
    }
}
