import SwiftUI
import Observation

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

    func register(_ id: PhotoSourceID, photoID: String) {
        sources[id] = photoID
        disappearedSources.remove(id)
    }
    func remove(_ id: PhotoSourceID) {
        if presenting { disappearedSources.insert(id) }
        else { sources.removeValue(forKey: id) }
    }

    func begin(at id: PhotoSourceID) { presenting = true; origin = id; sourceID = id }
    func end() {
        presenting = false
        for id in disappearedSources { sources.removeValue(forKey: id) }
        disappearedSources.removeAll()
    }

    func select(photoID: String) {
        if let origin, sources[origin] == photoID { sourceID = origin; return }
        sourceID = sources.keys.sorted {
            if $0.postID == $1.postID { return $0.index < $1.index }
            return $0.postID < $1.postID
        }.first { sources[$0] == photoID } ?? origin
    }
}

extension View {
    @ViewBuilder
    func photoTransitionSource(_ id: PhotoSourceID, photoID: String,
                               namespace: Namespace.ID?, state: PhotoTransitionState?) -> some View {
        if #available(iOS 18, *), let namespace, let state {
            matchedTransitionSource(id: id, in: namespace)
                .onAppear { state.register(id, photoID: photoID) }
                .onDisappear { state.remove(id) }
        } else { self }
    }

    @ViewBuilder
    func photoZoomTransition(source: PhotoSourceID?, namespace: Namespace.ID) -> some View {
        if #available(iOS 18, *), let source {
            navigationTransition(.zoom(sourceID: source, in: namespace))
        } else { self }
    }
}
