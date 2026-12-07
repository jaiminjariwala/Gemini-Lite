import AppKit
import AVFoundation
import SwiftUI

/// A local, silent character vignette. Keep the poster visible until AVFoundation
/// has a decoded frame, and stop decoding while the card is offscreen.
struct WeatherMotion: NSViewRepresentable {
    let url: URL
    let poster: URL?
    let playing: Bool
    var staticFrame = false
    func makeNSView(context: Context) -> WeatherMotionView { WeatherMotionView() }
    func updateNSView(_ view: WeatherMotionView, context: Context) {
        view.configure(url: url, poster: poster, playing: playing, staticFrame: staticFrame)
    }
    static func dismantleNSView(_ view: WeatherMotionView, coordinator: ()) { view.stop() }
}

final class WeatherMotionView: NSView {
    private let sceneLayer = CALayer()
    private let feather = CAGradientLayer()
    private let videoLayer = AVPlayerLayer()
    private let posterLayer = CALayer()
    private var player: AVPlayer?
    private var finished = false
    private var completion: NSObjectProtocol?
    private var ready: NSKeyValueObservation?
    private var visibilityTimer: Timer?
    private var source: URL?
    private var shouldPlay = false
    private var shouldShowPoster = false
    private var aspect: CGFloat = 3

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        posterLayer.contentsGravity = .resizeAspect
        videoLayer.videoGravity = .resizeAspect
        sceneLayer.addSublayer(posterLayer)
        sceneLayer.addSublayer(videoLayer)
        // AVPlayerLayer is composited by AppKit; a SwiftUI mask on the
        // representable alone does not reliably feather its video surface.
        let sky = NSColor(srgbRed: 0.95, green: 0.98, blue: 0.99, alpha: 1)
        feather.colors = [sky.cgColor, sky.withAlphaComponent(0).cgColor, sky.withAlphaComponent(0).cgColor, sky.cgColor]
        feather.locations = [0, 0.22, 0.78, 1]
        feather.startPoint = CGPoint(x: 0.5, y: 1)
        feather.endPoint = CGPoint(x: 0.5, y: 0)
        // Composite the card's sky over the opaque video instead of reducing
        // its alpha; a transparency mask would reveal the still poster below
        // and create a ghost of the frog as its pose changes.
        sceneLayer.addSublayer(feather)
        layer?.addSublayer(sceneLayer)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(url: URL, poster: URL?, playing: Bool, staticFrame: Bool = false) {
        shouldShowPoster = staticFrame
        shouldPlay = playing
        if source != url {
            stop()
            source = url
            shouldPlay = playing
            if let poster, let image = NSImage(contentsOf: poster) {
                aspect = image.size.width / max(1, image.size.height)
                posterLayer.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
            videoLayer.isHidden = true
            let item = AVPlayerItem(url: url)
            let video = AVPlayer(playerItem: item)
            video.isMuted = true
            video.actionAtItemEnd = .pause
            video.preventsDisplaySleepDuringVideoPlayback = false
            player = video
            videoLayer.player = video
            completion = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.finished = true
                    self?.player?.pause()
                }
            }
            ready = videoLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.updatePlayback()
                }
            }
            needsLayout = true
        }
        scheduleVisibilityCheck()
        updatePlayback()
    }
    override func layout() {
        super.layout()
        // Show the entire scene so walking/reading characters at the edges
        // remain visible even in a narrow chat column.
        let height = min(bounds.height, bounds.width / aspect)
        let rect = CGRect(x: 0, y: 0, width: bounds.width, height: height)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        sceneLayer.frame = rect
        posterLayer.frame = sceneLayer.bounds
        videoLayer.frame = sceneLayer.bounds
        feather.frame = sceneLayer.bounds
        CATransaction.commit()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        scheduleVisibilityCheck()
        updatePlayback()
    }
    private func scheduleVisibilityCheck() {
        guard window != nil else {
            visibilityTimer?.invalidate(); visibilityTimer = nil
            return
        }
        guard visibilityTimer == nil else { return }
        visibilityTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePlayback() }
        }
    }
    private func updatePlayback() {
        let visible = window?.isVisible == true && !isHiddenOrHasHiddenAncestor && !visibleRect.isEmpty
        if shouldPlay && visible && !finished { player?.play() } else { player?.pause() }
        // Reduce Motion uses the matching first-frame poster, never a black view.
        videoLayer.isHidden = shouldShowPoster || !videoLayer.isReadyForDisplay
    }
    func stop() {
        visibilityTimer?.invalidate(); visibilityTimer = nil
        ready?.invalidate(); ready = nil
        player?.pause()
        if let completion { NotificationCenter.default.removeObserver(completion) }
        completion = nil
        player?.replaceCurrentItem(with: nil); player = nil
        finished = false
        videoLayer.player = nil
        source = nil
    }
}
