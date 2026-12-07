import AppKit
import AVFoundation
import SwiftUI

/// A local, silent character loop. Keep the poster visible until AVFoundation
/// has a decoded frame, and stop decoding while the card is offscreen.
struct WeatherMotion: NSViewRepresentable {
    let url: URL
    let poster: URL?
    let playing: Bool
    func makeNSView(context: Context) -> WeatherMotionView { WeatherMotionView() }
    func updateNSView(_ view: WeatherMotionView, context: Context) {
        view.configure(url: url, poster: poster, playing: playing)
    }
    static func dismantleNSView(_ view: WeatherMotionView, coordinator: ()) { view.stop() }
}

final class WeatherMotionView: NSView {
    private let videoLayer = AVPlayerLayer()
    private let posterLayer = CALayer()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var ready: NSKeyValueObservation?
    private var visibilityTimer: Timer?
    private var source: URL?
    private var shouldPlay = false
    private var aspect: CGFloat = 3

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        posterLayer.contentsGravity = .resizeAspect
        videoLayer.videoGravity = .resizeAspect
        layer?.addSublayer(posterLayer)
        layer?.addSublayer(videoLayer)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(url: URL, poster: URL?, playing: Bool) {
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
            let queue = AVQueuePlayer()
            queue.isMuted = true
            queue.preventsDisplaySleepDuringVideoPlayback = false
            let item = AVPlayerItem(url: url)
            looper = AVPlayerLooper(player: queue, templateItem: item)
            player = queue
            videoLayer.player = queue
            ready = videoLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.videoLayer.isHidden = !self.videoLayer.isReadyForDisplay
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
        posterLayer.frame = rect
        videoLayer.frame = rect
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
        if shouldPlay && visible { player?.play() } else { player?.pause() }
        // Reduce Motion uses the matching first-frame poster, never a black view.
        videoLayer.isHidden = !shouldPlay || !videoLayer.isReadyForDisplay
    }
    func stop() {
        visibilityTimer?.invalidate(); visibilityTimer = nil
        ready?.invalidate(); ready = nil
        player?.pause()
        looper?.disableLooping(); looper = nil
        player?.removeAllItems(); player = nil
        videoLayer.player = nil
        source = nil
    }
}
