import SwiftUI
import UIKit
import AVKit
import os

@MainActor
final class NativeVideoPlaybackSession {
    private static let logger = Logger(subsystem: "com.tieba.arc", category: "AudioSession")
    private(set) var player: AVPlayer?
    private var audioParticipant: TiebaAudioSessionCoordinator.Participant?
    private var statusObservation: NSKeyValueObservation?
    private var playbackFailureObservation: NSObjectProtocol?
    private var onFailure: ((String) -> Void)?
    private var reportedFailure = false

    init(video: TiebaVideoDescriptor) {
        guard let url = video.videoURL else { return }
        let options: [String: Any] = url.isFileURL ? [:] : [AVURLAssetHTTPUserAgentKey: TiebaVideoRequest.userAgent]
        let asset = AVURLAsset(url: url, options: options)
        player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        player?.allowsExternalPlayback = true
    }

    func play(onFailure: @escaping (String) -> Void = { _ in }) throws {
        guard let item = player?.currentItem else { return }
        self.onFailure = onFailure
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let message = item.error?.localizedDescription ?? "视频暂时无法播放，可尝试打开原帖网页。"
            Task { @MainActor [weak self] in self?.reportFailure(message) }
        }
        playbackFailureObservation = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main
        ) { [weak self] notification in
            let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            let message = error?.localizedDescription ?? "视频加载中断，可尝试打开原帖网页。"
            Task { @MainActor [weak self] in self?.reportFailure(message) }
        }
        if audioParticipant == nil {
            let participant = TiebaAudioSessionCoordinator.Participant.video()
            try TiebaAudioSessionCoordinator.shared.acquire(participant)
            audioParticipant = participant
        }
        player?.play()
    }

    func stop() {
        statusObservation = nil
        if let playbackFailureObservation {
            NotificationCenter.default.removeObserver(playbackFailureObservation)
            self.playbackFailureObservation = nil
        }
        onFailure = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        if let audioParticipant {
            do {
                try TiebaAudioSessionCoordinator.shared.release(audioParticipant)
            } catch {
                Self.logger.error("Failed to release video audio session: \(error.localizedDescription, privacy: .public)")
            }
            self.audioParticipant = nil
        }
    }

    private func reportFailure(_ message: String) {
        guard player != nil, !reportedFailure else { return }
        reportedFailure = true
        onFailure?(message)
    }
}

@MainActor
struct NativeVideoCard: View {
    let video: TiebaVideoDescriptor
    @State private var isPlaying = false
    @State private var showWeb = false
    @State private var playbackError: String?

    var body: some View {
        Button {
            if video.videoURL != nil { isPlaying = true }
            else if video.webURL != nil { showWeb = true }
        } label: {
            // Give lazy rows a stable footprint before the image's GeometryReader loads.
            Color.clear
                .aspectRatio(video.aspectRatio, contentMode: .fit)
                .frame(maxHeight: 360)
                .background(Color.black)
                .overlay {
                    RemoteImage(url: video.posterURL, contentMode: .fill, allowsRetry: false)
                }
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.system(size: 23, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(.ultraThinMaterial, in: Circle())
                        .environment(\.colorScheme, .dark)
                }
                .overlay(alignment: .bottomTrailing) {
                    if let text = video.durationText {
                        Text(text).font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 4)
                            .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 5))
                            .padding(10)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(video.videoURL == nil && video.webURL == nil)
        .accessibilityLabel(video.durationText.map { "播放视频，时长 \($0)" } ?? "播放视频")
        .accessibilityIdentifier("video.play")
        .background {
            NativeVideoPresenter(isPresented: $isPlaying, video: video) { playbackError = $0 }
                .frame(width: 0, height: 0)
        }
        .sheet(isPresented: $showWeb) {
            if let url = video.webURL {
                NavigationStack {
                    WebViewPage(url: url)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("关闭", systemImage: "xmark") { showWeb = false }
                            }
                        }
                }
            }
        }
        .alert("无法播放视频", isPresented: Binding(get: { playbackError != nil }, set: { if !$0 { playbackError = nil } })) {
            if video.webURL != nil { Button("打开网页") { showWeb = true } }
            Button("取消", role: .cancel) { }
        } message: { Text(playbackError ?? "") }
    }
}

private struct NativeVideoPresenter: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let video: TiebaVideoDescriptor
    let onError: (String) -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.update(requested: isPresented, video: video, onClosed: { isPresented = false }, onError: onError)
    }
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) { controller.close() }

    @MainActor
    final class Controller: UIViewController, @MainActor AVPlayerViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
        private var pending: TiebaVideoDescriptor?
        private var session: NativeVideoPlaybackSession?
        private var modal: AVPlayerViewController?
        private var onClosed: () -> Void = {}
        private var onError: (String) -> Void = { _ in }
        private var pictureInPicture = false

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); presentIfReady() }
        override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); presentIfReady() }

        func update(requested: Bool, video: TiebaVideoDescriptor,
                    onClosed: @escaping () -> Void, onError: @escaping (String) -> Void) {
            self.onClosed = onClosed
            self.onError = onError
            pending = requested ? video : nil
            if requested { presentIfReady() } else { close() }
        }

        func close() {
            pending = nil
            pictureInPicture = false
            session?.stop()
            session = nil
            let current = modal
            modal = nil
            current?.player = nil
            if current?.presentingViewController != nil { current?.dismiss(animated: false) }
        }

        private func finish(_ playerController: AVPlayerViewController) {
            guard modal === playerController else { return }
            session?.stop()
            session = nil
            playerController.player = nil
            modal = nil
            pending = nil
            onClosed()
        }

        private func presentIfReady() {
            guard viewIfLoaded?.window != nil, modal == nil, let pending else { return }
            var presenter: UIViewController = self
            while let parent = presenter.parent { presenter = parent }
            guard presenter.presentedViewController == nil, !presenter.isBeingDismissed else { return }
            let session = NativeVideoPlaybackSession(video: pending)
            guard let player = session.player else { return }
            let modal = AVPlayerViewController()
            modal.player = player
            modal.delegate = self
            modal.modalPresentationStyle = .fullScreen
            modal.allowsPictureInPicturePlayback = true
            modal.canStartPictureInPictureAutomaticallyFromInline = false
            modal.updatesNowPlayingInfoCenter = true
            self.session = session
            self.modal = modal
            // Observe normal dismissal without subclassing AVPlayerViewController.
            let lifetime = LifetimeObserver()
            lifetime.onDisappeared = { [weak self, weak modal] in
                guard let self, let modal, !self.pictureInPicture,
                      modal.presentingViewController == nil || modal.isBeingDismissed else { return }
                self.finish(modal)
            }
            modal.addChild(lifetime)
            lifetime.view.frame = .zero
            modal.view.addSubview(lifetime.view)
            lifetime.didMove(toParent: modal)
            presenter.present(modal, animated: true) { [weak self, weak modal] in
                guard let self, let modal, self.modal === modal else { return }
                modal.presentationController?.delegate = self
                do {
                    try session.play { [weak self, weak modal] message in
                        guard let self, let modal else { return }
                        self.fail(modal, message: message)
                    }
                } catch { self.fail(modal, message: error.localizedDescription) }
            }
        }

        private func fail(_ playerController: AVPlayerViewController, message: String) {
            guard modal === playerController else { return }
            session?.stop()
            playerController.dismiss(animated: true) { [weak self] in
                guard let self else { return }
                self.finish(playerController)
                self.onError(message)
            }
        }

        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            guard let modal = presentationController.presentedViewController as? AVPlayerViewController else { return }
            finish(modal)
        }

        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  willEndFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
            coordinator.animate(alongsideTransition: nil) { [weak self] context in
                guard let self, !context.isCancelled, !self.pictureInPicture else { return }
                self.finish(playerViewController)
            }
        }

        func playerViewControllerWillStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
            pictureInPicture = true
        }

        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  failedToStartPictureInPictureWithError error: Error) {
            pictureInPicture = false
        }

        func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
            pictureInPicture = false
            if playerViewController.presentingViewController == nil { finish(playerViewController) }
        }

        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
            if playerViewController.presentingViewController != nil { completionHandler(true); return }
            var presenter: UIViewController = self
            while let parent = presenter.parent { presenter = parent }
            guard viewIfLoaded?.window != nil, presenter.presentedViewController == nil else {
                completionHandler(false)
                return
            }
            presenter.present(playerViewController, animated: true) { completionHandler(true) }
        }
    }

    private final class LifetimeObserver: UIViewController {
        var onDisappeared: () -> Void = {}
        override func loadView() { view = UIView(); view.isUserInteractionEnabled = false }
        override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); onDisappeared() }
    }
}
