import Foundation

/// The image list and selection travel as one value through the modal presenter.
/// A Boolean presentation flag must never capture a stale, empty array on first tap.
struct PhotoPresentation: Identifiable {
    let id = UUID()
    let gallery: PhotoGallerySnapshot
    let context: PicPageContext?

    init?(items: [PicViewItem], index: Int, context: PicPageContext? = nil) {
        let gallery = PhotoGallerySnapshot(items: items, index: index)
        guard gallery.selected != nil else { return nil }
        self.gallery = gallery
        self.context = context
    }
}

struct PhotoGallerySnapshot: Equatable {
    let items: [PicViewItem]
    let index: Int

    init(items: [PicViewItem], index: Int) {
        let clamped = min(max(0, index), max(0, items.count - 1))
        let anchor = items.indices.contains(clamped) ? Self.key(items[clamped]) : nil
        var seen = Set<String>()
        let validItems = items.filter {
            (tiebaImageURL($0.originUrl) != nil || tiebaImageURL($0.url) != nil) && seen.insert(Self.key($0)).inserted
        }
        self.items = validItems
        self.index = anchor.flatMap { key in validItems.firstIndex { Self.key($0) == key } }
            ?? min(clamped, max(0, validItems.count - 1))
    }

    var selected: PicViewItem? { items.indices.contains(index) ? items[index] : nil }

    func selecting(_ index: Int) -> Self { Self(items: items, index: index) }

    func merging(serverItems: [PicViewItem]) -> Self {
        guard !serverItems.isEmpty else { return self }
        let merged = Self(items: serverItems + items, index: 0)
        let selectedKey = selected.map(Self.key)
        let newIndex = selectedKey.flatMap { key in merged.items.firstIndex { Self.key($0) == key } } ?? 0
        return Self(items: merged.items, index: newIndex)
    }

    private static func key(_ item: PicViewItem) -> String {
        item.id.isEmpty ? (item.originUrl.isEmpty ? item.url : item.originUrl) : item.id
    }
}

/// Uses the current window, never UIScreen or UIApplication's legacy global window.
struct PhotoZoomLayout {
    let minimumScale: CGFloat
    let maximumScale: CGFloat
    let doubleTapScale: CGFloat

    init(image: CGSize, viewport: CGSize) {
        guard image.width.isFinite, image.height.isFinite, viewport.width.isFinite, viewport.height.isFinite,
              image.width > 0, image.height > 0, viewport.width > 0, viewport.height > 0 else {
            minimumScale = 1
            maximumScale = 4
            doubleTapScale = 2.5
            return
        }
        let widthFit = viewport.width / image.width
        let heightFit = viewport.height / image.height
        minimumScale = min(widthFit, heightFit)
        maximumScale = max(max(minimumScale * 5, 1), widthFit)
        // Portraits open in full overview; a double tap makes narrow/long text readable.
        doubleTapScale = image.height > image.width && heightFit < widthFit
            ? widthFit : min(maximumScale, minimumScale * 2.5)
    }
}
