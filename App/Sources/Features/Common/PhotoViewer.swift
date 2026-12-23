import SwiftUI
import UIKit
import Photos
import ImageIO
import UniformTypeIdentifiers

@MainActor
struct NativePhotoViewer: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var gallery: PhotoGallerySnapshot
    @State private var controlsVisible = true
    @State private var exporting = false
    @State private var exportTask: Task<Void, Never>?
    @State private var share: PhotoShareItem?
    @State private var message: String?
    @State private var isClosing = false
    private let context: PicPageContext?
    private let onSelection: (String) -> Void
    private let onClose: (() -> Void)?
    private let onPagerReady: (PhotoPagerController) -> Void
    private let onDismissPan: (UIPanGestureRecognizer) -> PhotoDismissResolution
    private let showsBackground: Bool
    @State private var dismissalActive = false

    init(initialItems: [PicViewItem], initialIndex: Int, context: PicPageContext? = nil,
         onSelection: @escaping (String) -> Void = { _ in },
         onClose: (() -> Void)? = nil,
         onPagerReady: @escaping (PhotoPagerController) -> Void = { _ in },
         onDismissPan: @escaping (UIPanGestureRecognizer) -> PhotoDismissResolution = { _ in .cancelled },
         showsBackground: Bool = true) {
        _gallery = State(initialValue: PhotoGallerySnapshot(items: initialItems, index: initialIndex))
        self.context = context
        self.onSelection = onSelection
        self.onClose = onClose
        self.onPagerReady = onPagerReady
        self.onDismissPan = onDismissPan
        self.showsBackground = showsBackground
    }

    var body: some View {
        ZStack(alignment: .top) {
            if showsBackground { Color.black.ignoresSafeArea() }
            if !gallery.items.isEmpty {
                NativePhotoPager(items: gallery.items, index: gallery.index, reduceMotion: reduceMotion,
                                 onReady: onPagerReady, onDismissPan: onDismissPan,
                                 onDismissResolution: {
                                     isClosing = PhotoDismissClosingPolicy.isClosing(after: $0)
                                 },
                                 onSelect: { gallery = gallery.selecting($0) },
                                 onShare: { export(save: false, item: $0) },
                                 onTap: {
                                     withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                                         controlsVisible.toggle()
                                     }
                                 }, onDismissInteraction: {
                                     dismissalActive = $0
                                 })
                    .ignoresSafeArea()
                    .accessibilityIdentifier("photo.gallery")
            } else {
                ContentUnavailableView("没有可显示的图片", systemImage: "photo")
            }
            if controlsVisible || gallery.items.isEmpty {
                controls
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
                    .opacity(dismissalActive ? 0 : 1)
                    .allowsHitTesting(!dismissalActive)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: dismissalActive)
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .presentationBackground(.clear)
        .onChange(of: gallery.selected?.id) { _, id in
            if let id { onSelection(id) }
        }
        .task {
            let fallback = gallery
            let server = await Self.fetchGallery(fallback: fallback, context: context)
            guard !Task.isCancelled, !isClosing else { return }
            // The user may already have swiped while picpage was in flight.
            gallery = gallery.merging(serverItems: server)
        }
        .onDisappear { exportTask?.cancel() }
        .sheet(item: $share) { item in
            PhotoShareSheet(url: item.url)
                .presentationDetents([.medium, .large])
        }
        .alert("图片", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好", role: .cancel) { message = nil }
        } message: { Text(message ?? "") }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            FloatingControlGroup(spacing: 16) {
                HStack(spacing: 16) {
                    Button {
                        isClosing = true
                        if let onClose { onClose() } else { dismiss() }
                    } label: {
                        Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 44, height: 44)
                    }
                    .floatingButtonStyle()
                    .accessibilityLabel("关闭看图器")
                    .accessibilityIdentifier("photo.close")
                    Spacer()
                    if horizontalSizeClass != .regular {
                        positionIndicator
                        Spacer()
                    }
                    Menu {
                        Button { export(save: true) } label: { Label("保存图片", systemImage: "square.and.arrow.down") }
                        Button { export(save: false) } label: { Label("分享图片", systemImage: "square.and.arrow.up") }
                    } label: {
                        Group {
                            if exporting { ProgressView() }
                            else { Image(systemName: "ellipsis").font(.body.weight(.semibold)) }
                        }.frame(width: 44, height: 44)
                    }
                    .floatingButtonStyle()
                    .disabled(exporting || gallery.selected == nil)
                    .accessibilityLabel("图片操作")
                }
            }
            Spacer(minLength: 0)
            if horizontalSizeClass == .regular { positionIndicator }
        }
        .foregroundStyle(.primary)
    }

    private var positionIndicator: some View {
        Text(gallery.items.isEmpty ? "0 / 0" : "\(gallery.index + 1) / \(gallery.items.count)")
            .font(.subheadline.weight(.medium)).monospacedDigit()
            .padding(.horizontal, 14).frame(height: 36)
            .glassSurface(in: Capsule())
            .allowsHitTesting(false)
            .accessibilityIdentifier("photo.position")
    }

    private func export(save: Bool, item requestedItem: PicViewItem? = nil) {
        guard !exporting, share == nil, let item = requestedItem ?? gallery.selected else { return }
        exporting = true
        exportTask = Task { @MainActor in
            defer { exporting = false }
            do {
                let data = try await PhotoExport.data(for: item)
                try Task.checkCancellation()
                if save {
                    let permission = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                    guard permission == .authorized || permission == .limited else {
                        message = "请在系统设置中允许添加照片。"
                        return
                    }
                    try await PHPhotoLibrary.shared().performChanges {
                        PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                    }
                    guard !Task.isCancelled else { return }
                    message = "已保存到相册"
                } else {
                    let url = try await PhotoExport.shareURL(data: data)
                    guard !Task.isCancelled else { PhotoExport.remove(url); return }
                    share = PhotoShareItem(url: url)
                }
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { message = "图片操作失败：\(error.localizedDescription)" }
            }
        }
    }

    private static func fetchGallery(fallback: PhotoGallerySnapshot, context: PicPageContext?) async -> [PicViewItem] {
        guard let ctx = context, let anchor = fallback.selected else { return [] }
        do {
            let response = try await TiebaWriteEndpoints.picPage(
                forumId: ctx.forumId, forumName: ctx.forumName, threadId: ctx.threadId,
                picId: anchor.id, picIndex: fallback.index + 1, objType: ctx.objType, seeLz: ctx.seeLz, prev: false)
            return (response.pic_list ?? []).compactMap { pic in
                let info = pic.img?.original
                let original = tiebaImageURL(info?.original_src ?? "")
                let preview = tiebaImageURL(info?.big_cdn_src ?? "")
                guard let url = preview ?? original else { return nil }
                let origin = original ?? url
                let id = info?.id ?? tiebaPicId(from: origin.absoluteString)
                return PicViewItem(id: id, url: url.absoluteString, originUrl: origin.absoluteString)
            }
        } catch { return [] }
    }
}

@MainActor
private struct NativePhotoPager: UIViewControllerRepresentable {
    let items: [PicViewItem]
    let index: Int
    let reduceMotion: Bool
    let onReady: (PhotoPagerController) -> Void
    let onDismissPan: (UIPanGestureRecognizer) -> PhotoDismissResolution
    let onDismissResolution: (PhotoDismissResolution) -> Void
    let onSelect: (Int) -> Void
    let onShare: (PicViewItem) -> Void
    let onTap: () -> Void
    let onDismissInteraction: (Bool) -> Void

    func makeUIViewController(context: Context) -> PhotoPagerController {
        let controller = PhotoPagerController(transitionStyle: .scroll, navigationOrientation: .horizontal)
        updateUIViewController(controller, context: context)
        return controller
    }

    func updateUIViewController(_ controller: PhotoPagerController, context: Context) {
        controller.onSelect = onSelect
        controller.onTap = onTap
        controller.onShare = onShare
        controller.reduceMotion = reduceMotion
        controller.onDismissPan = onDismissPan
        controller.onDismissResolution = onDismissResolution
        controller.onDismissInteraction = onDismissInteraction
        controller.update(items: items, index: index)
        onReady(controller)
    }
}

@MainActor
final class PhotoPagerController: UIPageViewController, UIPageViewControllerDataSource,
                                          UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
    var onSelect: (Int) -> Void = { _ in }
    var onTap: () -> Void = {}
    var onShare: (PicViewItem) -> Void = { _ in }
    var onDismissPan: (UIPanGestureRecognizer) -> PhotoDismissResolution = { _ in .cancelled }
    var onDismissResolution: (PhotoDismissResolution) -> Void = { _ in }
    var reduceMotion = false
    var onDismissInteraction: (Bool) -> Void = { _ in }
    private var items: [PicViewItem] = []
    private var selectedIndex = 0
    private var pages: [Int: ZoomPhotoController] = [:]
    private var transitionState = PhotoPagerTransitionState()
    private var pending: (items: [PicViewItem], index: Int)?
    private lazy var dismissPan = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        dataSource = self
        delegate = self
        dismissPan.delegate = self
        dismissPan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(dismissPan)
        // Resolve dismissal direction before the page container claims a diagonal drag.
        for scrollView in view.subviews.compactMap({ $0 as? UIScrollView }) {
            scrollView.panGestureRecognizer.require(toFail: dismissPan)
        }
        if !items.isEmpty { setViewControllers([page(at: selectedIndex)], direction: .forward, animated: false) }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(sceneDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        releaseTransitionLock()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func update(items newItems: [PicViewItem], index: Int) {
        guard !newItems.isEmpty else { return }
        guard !transitionState.isTransitioning else { pending = (newItems, index); return }
        let safe = min(max(0, index), newItems.count - 1)
        let changed = items != newItems
        guard changed || safe != selectedIndex || viewControllers?.isEmpty != false else { return }
        items = newItems
        selectedIndex = safe
        if changed { pages.removeAll() }
        if isViewLoaded { setViewControllers([page(at: safe)], direction: .forward, animated: false) }
        trimPages()
    }

    private func page(at index: Int) -> ZoomPhotoController {
        if let cached = pages[index] { return cached }
        let page = ZoomPhotoController(item: items[index], index: index)
        page.onTap = { [weak self] in self?.onTap() }
        page.onShare = { [weak self] item in
            guard let self, !self.transitionState.isTransitioning else { return }
            self.onShare(item)
        }
        page.loadViewIfNeeded()
        page.scrollView.panGestureRecognizer.require(toFail: dismissPan)
        pages[index] = page
        return page
    }

    private func trimPages() {
        pages = pages.filter { abs($0.key - selectedIndex) <= 1 }
    }

    func pageViewController(_ pageViewController: UIPageViewController,
                            viewControllerBefore viewController: UIViewController) -> UIViewController? {
        guard let page = viewController as? ZoomPhotoController, page.index > 0 else { return nil }
        return self.page(at: page.index - 1)
    }

    func pageViewController(_ pageViewController: UIPageViewController,
                            viewControllerAfter viewController: UIViewController) -> UIViewController? {
        guard let page = viewController as? ZoomPhotoController, page.index + 1 < items.count else { return nil }
        return self.page(at: page.index + 1)
    }

    func pageViewController(_ pageViewController: UIPageViewController,
                            willTransitionTo pendingViewControllers: [UIViewController]) {
        transitionState.begin()
    }

    func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool,
                            previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        transitionState.reset()
        if let visible = viewControllers?.first as? ZoomPhotoController {
            selectedIndex = visible.index
            if completed { onSelect(selectedIndex) }
        }
        trimPages()
        if let pending {
            self.pending = nil
            // Preserve the image reached by a completed swipe across an async gallery refresh.
            let selectedID = items.indices.contains(selectedIndex) ? items[selectedIndex].id : ""
            let next = pending.items.firstIndex { $0.id == selectedID } ?? pending.index
            update(items: pending.items, index: next)
            onSelect(selectedIndex)
        }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === dismissPan, !transitionState.isTransitioning,
              let page = viewControllers?.first as? ZoomPhotoController, page.canDismiss else { return false }
        let velocity = dismissPan.velocity(in: view)
        return PhotoDismissGesturePolicy.isDownwardDismiss(velocity)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === dismissPan else { return true }
        var touchedView = touch.view
        while let current = touchedView, current !== view {
            if current is UIControl { return false }
            touchedView = current.superview
        }
        return true
    }

    var currentPage: ZoomPhotoController? { viewControllers?.first as? ZoomPhotoController }
    var currentItem: PicViewItem? { items.indices.contains(selectedIndex) ? items[selectedIndex] : nil }

    @objc private func dragged(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .began { onDismissInteraction(true) }
        let resolution = onDismissPan(gesture)
        onDismissResolution(resolution)
        if gesture.state == .ended || gesture.state == .cancelled || gesture.state == .failed {
            onDismissInteraction(PhotoDismissControlPolicy.controlsRemainHidden(
                after: resolution,
                currentlyHidden: true
            ))
        }
    }

    @objc private func sceneDidEnterBackground() {
        releaseTransitionLock()
    }

    private func releaseTransitionLock() {
        transitionState.reset()
        guard let pending else { return }
        self.pending = nil
        update(items: pending.items, index: pending.index)
    }
}

struct PhotoPagerTransitionState {
    private(set) var isTransitioning = false

    mutating func begin() { isTransitioning = true }
    mutating func reset() { isTransitioning = false }
}

enum PhotoDismissResolution: Equatable {
    case pending
    case confirmed
    case cancelled
}

enum PhotoDismissControlPolicy {
    static func controlsRemainHidden(after resolution: PhotoDismissResolution,
                                     currentlyHidden: Bool) -> Bool {
        switch resolution {
        case .pending, .confirmed: return currentlyHidden
        case .cancelled: return false
        }
    }
}

enum PhotoDismissClosingPolicy {
    /// A cancelled or still-pending drag keeps the viewer alive and may accept
    /// a late gallery response; only a confirmed dismissal closes the session.
    static func isClosing(after resolution: PhotoDismissResolution) -> Bool {
        resolution == .confirmed
    }
}

enum PhotoDismissGesturePolicy {
    static func isDownwardDismiss(_ velocity: CGPoint) -> Bool {
        velocity.y > 0 && abs(velocity.x) <= velocity.y * 1.5
    }

    static func isAtMinimumZoom(scale: CGFloat, minimum: CGFloat, isZooming: Bool) -> Bool {
        !isZooming && scale <= minimum * 1.01
    }
}

@MainActor
final class ZoomPhotoController: UIViewController, UIScrollViewDelegate {
    let index: Int
    let scrollView = UIScrollView()
    var onTap: () -> Void = {}
    var onShare: (PicViewItem) -> Void = { _ in }
    private let item: PicViewItem
    private let imageView = AnimatedImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let retryButton = UIButton(type: .system)
    private var imageSize = CGSize.zero
    private var lastViewport = CGSize.zero

    init(item: PicViewItem, index: Int) {
        self.item = item
        self.index = index
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var canDismiss: Bool {
        PhotoDismissGesturePolicy.isAtMinimumZoom(scale: scrollView.zoomScale,
                                                  minimum: scrollView.minimumZoomScale,
                                                  isZooming: scrollView.isZooming)
    }

    var transitionImage: UIImage? { imageView.image }
    func imageFrame(in container: UIView) -> CGRect? {
        guard imageView.image != nil, imageView.bounds.width > 1, imageView.bounds.height > 1 else { return nil }
        return imageView.convert(imageView.bounds, to: container)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.delegate = self
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = "图片"
        imageView.accessibilityIdentifier = "photo.image"
        imageView.accessibilityHint = "长按分享或保存图片"
        imageView.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "分享或保存图片", target: self, selector: #selector(shareImage))
        ]
        imageView.framePreloadCount = 3
        imageView.purgeFramesOnBackground = true
        scrollView.addSubview(imageView)
        spinner.color = .white
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)
        retryButton.setTitle("加载失败，轻点重试", for: .normal)
        retryButton.setTitleColor(.white, for: .normal)
        retryButton.addTarget(self, action: #selector(retry), for: .touchUpInside)
        retryButton.isHidden = true
        view.addSubview(retryButton)
        let single = UITapGestureRecognizer(target: self, action: #selector(tapped))
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        double.numberOfTapsRequired = 2
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        longPress.minimumPressDuration = 0.5
        imageView.addGestureRecognizer(longPress)
        single.require(toFail: double)
        single.require(toFail: longPress)
        double.require(toFail: longPress)
        scrollView.addGestureRecognizer(single)
        scrollView.addGestureRecognizer(double)
        loadImage()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        spinner.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        retryButton.frame = CGRect(x: 20, y: view.bounds.midY - 24, width: max(0, view.bounds.width - 40), height: 48)
        if lastViewport != scrollView.bounds.size { layoutImage(preserveZoom: true) }
    }

    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); imageView.startAnimating() }
    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); imageView.stopAnimating() }

    private func loadImage(preview: Bool = false) {
        let origin = tiebaImageURL(item.originUrl) ?? tiebaImageURL(item.url)
        let url = preview ? tiebaImageURL(item.url) : origin
        guard let url else { retryButton.isHidden = false; return }
        spinner.startAnimating()
        retryButton.isHidden = true
        imageView.kf.setImage(with: url, options: [.targetCache(PhotoImageCache.original),
                                                  .cacheSerializer(PhotoImageCache.serializer),
                                                  .backgroundDecode]) { [weak self] result in
            guard let self else { return }
            self.spinner.stopAnimating()
            switch result {
            case .success(let value):
                self.imageSize = value.image.size
                self.layoutImage(preserveZoom: false)
                if self.view.window == nil { self.imageView.stopAnimating() }
            case .failure:
                if !preview, let fallback = tiebaImageURL(self.item.url), fallback != origin {
                    self.loadImage(preview: true)
                } else { self.retryButton.isHidden = false }
            }
        }
    }

    private func layoutImage(preserveZoom: Bool) {
        guard imageSize.width > 0, imageSize.height > 0, scrollView.bounds.width > 0, scrollView.bounds.height > 0 else { return }
        let oldMinimum = max(0.0001, scrollView.minimumZoomScale)
        let ratio = preserveZoom ? scrollView.zoomScale / oldMinimum : 1
        let layout = PhotoZoomLayout(image: imageSize, viewport: scrollView.bounds.size)
        lastViewport = scrollView.bounds.size
        scrollView.minimumZoomScale = min(1, layout.minimumScale)
        scrollView.maximumZoomScale = max(1, layout.maximumScale)
        scrollView.zoomScale = 1
        imageView.frame = CGRect(origin: .zero, size: imageSize)
        scrollView.contentSize = imageSize
        scrollView.minimumZoomScale = layout.minimumScale
        scrollView.maximumZoomScale = layout.maximumScale
        scrollView.zoomScale = min(layout.maximumScale, max(layout.minimumScale, layout.minimumScale * ratio))
        centerImage()
        if !preserveZoom { scrollView.contentOffset = CGPoint(x: -scrollView.contentInset.left, y: -scrollView.contentInset.top) }
    }

    private func centerImage() {
        let size = scrollView.contentSize
        scrollView.contentInset = UIEdgeInsets(top: max(0, (scrollView.bounds.height - size.height) / 2), left: max(0, (scrollView.bounds.width - size.width) / 2), bottom: 0, right: 0)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerImage() }
    @objc private func tapped() { onTap() }
    @objc private func retry() { loadImage() }
    @objc private func longPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        _ = shareImage()
    }
    @objc private func shareImage() -> Bool {
        guard imageView.image != nil else { return false }
        onShare(item)
        return true
    }
    @objc private func doubleTapped(_ gesture: UITapGestureRecognizer) {
        if !canDismiss {
            scrollView.setZoomScale(scrollView.minimumZoomScale, animated: !UIAccessibility.isReduceMotionEnabled)
        } else {
            let target = PhotoZoomLayout(image: imageSize, viewport: scrollView.bounds.size).doubleTapScale
            let point = gesture.location(in: imageView)
            let size = CGSize(width: scrollView.bounds.width / target, height: scrollView.bounds.height / target)
            scrollView.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }
}

private struct PhotoShareItem: Identifiable { let id = UUID(); let url: URL }

@MainActor
private struct PhotoShareSheet: UIViewControllerRepresentable {
    let url: URL
    final class Coordinator {
        let url: URL
        init(url: URL) { self.url = url }
    }
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = controller.view
        controller.popoverPresentationController?.sourceRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: UIActivityViewController, coordinator: Coordinator) {
        PhotoExport.remove(coordinator.url)
    }
}

enum PhotoImageCache {
    // Separate namespace excludes pre-P32 thumbnails re-encoded by the default serializer.
    static let original = ImageCache(name: "com.tieba.arc.photo.original.v1")
    static let serializer: DefaultCacheSerializer = {
        var serializer = DefaultCacheSerializer()
        serializer.preferCacheOriginalData = true
        return serializer
    }()
}

enum PhotoExport {
    static func data(for item: PicViewItem) async throws -> Data {
        guard let url = tiebaImageURL(item.originUrl) ?? tiebaImageURL(item.url) else { throw URLError(.badURL) }
        let cached = await Task.detached(priority: .userInitiated) {
            try? PhotoImageCache.original.diskStorage.value(forKey: url.absoluteString)
        }.value
        if let cached { return cached }
        // A memory-only image has no JPEG metadata. On a disk miss obtain the bytes,
        // never serialize that UIImage and call the re-encoded result an original.
        let result = try await KingfisherManager.shared.retrieveImage(with: url, options: [
            .forceRefresh, .targetCache(PhotoImageCache.original), .cacheSerializer(PhotoImageCache.serializer),
            .waitForCache, .onlyLoadFirstFrame
        ])
        return try await Task.detached(priority: .userInitiated) {
            guard let data = result.data() else { throw URLError(.cannotDecodeContentData) }
            return data
        }.value
    }

    static func shareURL(data: Data) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let type = CGImageSourceCreateWithData(data as CFData, nil).flatMap(CGImageSourceGetType).map { $0 as String }
            let ext = type.flatMap { UTType($0)?.preferredFilenameExtension } ?? "jpg"
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("TiebaPhoto-" + UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("image." + ext)
            try data.write(to: url, options: .atomic)
            return url
        }.value
    }

    static func remove(_ url: URL) { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
}
