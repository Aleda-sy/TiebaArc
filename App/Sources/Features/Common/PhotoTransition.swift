import SwiftUI
import Observation
import UIKit

struct PhotoSourceID: Hashable {
    let postID: UInt64
    let index: Int
}

@MainActor
@Observable
final class PhotoTransitionState {
    private(set) var sourceID: PhotoSourceID?
    @ObservationIgnored private var origin: PhotoSourceID?
    @ObservationIgnored private var sources: [PhotoSourceID: String] = [:]
    @ObservationIgnored private var disappearedSources = Set<PhotoSourceID>()
    @ObservationIgnored private var presenting = false
    @ObservationIgnored private var views: [PhotoSourceID: WeakPhotoSource] = [:]

    func register(_ id: PhotoSourceID, photoID: String) {
        sources[id] = photoID
        disappearedSources.remove(id)
    }
    func remove(_ id: PhotoSourceID) {
        if presenting { disappearedSources.insert(id) }
        else { sources.removeValue(forKey: id) }
    }

    func attach(_ view: UIView, id: PhotoSourceID, photoID: String, radius: CGFloat,
                darkeningOpacity: CGFloat = 0) {
        register(id, photoID: photoID)
        let previous = views[id]
        views[id] = WeakPhotoSource(view: view, radius: radius, darkeningOpacity: darkeningOpacity,
                                   image: previous?.view === view ? previous?.image : nil)
    }

    func rememberSourceImage(_ image: UIImage, id: PhotoSourceID) {
        views[id]?.image = image
    }

    func detach(_ view: UIView, id: PhotoSourceID) {
        guard views[id]?.view === view else { return }
        views.removeValue(forKey: id)
        remove(id)
    }

    /// Resolve live coordinates on dismissal; never reuse the opening rect after scrolling.
    func source(for item: PicViewItem, in window: UIWindow, capture: Bool) -> PhotoHeroSource? {
        let candidates = views.keys.filter { sources[$0] == item.id }
            .sorted { lhs, rhs in
                if lhs == rhs { return false }
                if lhs == origin { return true }
                if rhs == origin { return false }
                return (lhs.postID, lhs.index) < (rhs.postID, rhs.index)
            }
        for id in candidates {
            guard let entry = views[id], let view = entry.view, view.window === window,
                  !view.isHidden, view.alpha > 0 else { continue }
            let rect = view.convert(view.bounds, to: window)
            var visible = rect.intersection(window.bounds.inset(by: window.safeAreaInsets))
            var ancestor = view.superview
            var hidden = false
            while let parent = ancestor, parent !== window {
                if parent.isHidden || parent.alpha <= 0.01 { hidden = true; break }
                if parent.clipsToBounds { visible = visible.intersection(parent.convert(parent.bounds, to: window)) }
                ancestor = parent.superview
            }
            guard !hidden else { continue }
            guard PhotoHeroGeometry.isUsableSource(rect, visible: visible) else { continue }
            var image: UIImage?
            var imageIncludesDarkening = false
            if capture {
                image = entry.image ?? KingfisherManager.shared.cache.retrieveImageInMemoryCache(forKey: item.url)
                    ?? PhotoImageCache.original.retrieveImageInMemoryCache(forKey: item.originUrl)
                if image == nil {
                    imageIncludesDarkening = entry.darkeningOpacity > 0
                    image = UIGraphicsImageRenderer(size: rect.size).image { context in
                        context.cgContext.translateBy(x: -rect.minX, y: -rect.minY)
                        window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
                    }
                }
            }
            return PhotoHeroSource(frame: rect, radius: entry.radius, image: image,
                                   darkeningOpacity: entry.darkeningOpacity,
                                   imageIncludesDarkening: imageIncludesDarkening)
        }
        return nil
    }

    func begin(at id: PhotoSourceID) { presenting = true; origin = id; sourceID = id }
    func end() {
        presenting = false
        origin = nil
        sourceID = nil
        for id in disappearedSources { sources.removeValue(forKey: id) }
        disappearedSources.removeAll()
    }

    func isSourceHidden(_ id: PhotoSourceID) -> Bool {
        presenting && sourceID == id
    }

    func select(photoID: String) {
        if let origin, sources[origin] == photoID { sourceID = origin; return }
        sourceID = sources.keys.sorted {
            if $0.postID == $1.postID { return $0.index < $1.index }
            return $0.postID < $1.postID
        }.first { sources[$0] == photoID }
    }
}

private final class WeakPhotoSource {
    weak var view: UIView?
    let radius: CGFloat
    let darkeningOpacity: CGFloat
    var image: UIImage?
    init(view: UIView, radius: CGFloat, darkeningOpacity: CGFloat, image: UIImage?) {
        self.view = view
        self.radius = radius
        self.darkeningOpacity = darkeningOpacity
        self.image = image
    }
}

struct PhotoHeroSource {
    let frame: CGRect
    let radius: CGFloat
    let image: UIImage?
    let darkeningOpacity: CGFloat
    let imageIncludesDarkening: Bool
}

enum PhotoHeroAppearance {
    static func thumbnailDarkeningOpacity(enabled: Bool, isDark: Bool) -> CGFloat {
        enabled && isDark ? 0.35 : 0
    }
}

enum PhotoHeroGeometry {
    static func isUsableSource(_ rect: CGRect, visible: CGRect) -> Bool {
        rect.width.isFinite && rect.height.isFinite && rect.width > 1 && rect.height > 1 &&
        !visible.isNull && visible.width * visible.height >= rect.width * rect.height * 0.7
    }

    static func draggedFrame(_ frame: CGRect, translation: CGPoint, viewportHeight: CGFloat) -> CGRect {
        let scale = max(0.65, 1 - max(0, translation.y) / max(1, viewportHeight) * 0.45)
        let size = CGSize(width: frame.width * scale, height: frame.height * scale)
        return CGRect(x: frame.midX + translation.x - size.width / 2,
                      y: frame.midY + translation.y - size.height / 2, width: size.width, height: size.height)
    }
}

extension View {
    func photoTransitionSource(_ id: PhotoSourceID, photoID: String,
                               state: PhotoTransitionState?, radius: CGFloat = 12,
                               darkeningOpacity: CGFloat = 0) -> some View {
        opacity(state?.isSourceHidden(id) == true ? 0 : 1)
            .background(PhotoSourceMarker(id: id, photoID: photoID, state: state, radius: radius,
                                          darkeningOpacity: darkeningOpacity)
                .allowsHitTesting(false))
    }
}

private struct PhotoSourceMarker: UIViewRepresentable {
    let id: PhotoSourceID
    let photoID: String
    let state: PhotoTransitionState?
    let radius: CGFloat
    let darkeningOpacity: CGFloat

    func makeUIView(context: Context) -> Marker {
        let view = Marker()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: Marker, context: Context) {
        if view.id != id || view.state !== state {
            if let old = view.id { view.state?.detach(view, id: old) }
        }
        view.id = id
        view.state = state
        state?.attach(view, id: id, photoID: photoID, radius: radius, darkeningOpacity: darkeningOpacity)
    }
    static func dismantleUIView(_ view: Marker, coordinator: ()) {
        if let id = view.id { view.state?.detach(view, id: id) }
    }
    final class Marker: UIView {
        var id: PhotoSourceID?
        weak var state: PhotoTransitionState?
    }
}
