import AppKit
import AVFoundation
import CoreImage
import SwiftUI

/// Composite decoded frames and the card's sky in the same drawing surface.
/// This keeps a separately composited AVPlayerLayer from exposing a hard seam.
struct WeatherMotion: NSViewRepresentable {
    let url: URL
    let poster: URL?
    let playing: Bool
    var staticFrame = false
    var sky = NSColor(srgbRed: 0.96, green: 0.98, blue: 1, alpha: 1)
    func makeNSView(context: Context) -> WeatherMotionView { WeatherMotionView() }
    func updateNSView(_ view: WeatherMotionView, context: Context) {
        view.configure(url: url, poster: poster, playing: playing, staticFrame: staticFrame, sky: sky)
    }
    static func dismantleNSView(_ view: WeatherMotionView, coordinator: ()) { view.stop() }
}

final class WeatherMotionView: NSView {
    private var player: AVPlayer?
    private var output: AVPlayerItemVideoOutput?
    private let imageContext = CIContext(options: [.cacheIntermediates: false])
    private var frameImage: CGImage?
    private var posterImage: CGImage?
    private var finished = false
    private var completion: NSObjectProtocol?
    private var displayTimer: Timer?
    private var visibilityTimer: Timer?
    private var source: URL?
    private var shouldPlay = false
    private var shouldShowPoster = false
    private var sky = NSColor(srgbRed: 0.96, green: 0.98, blue: 1, alpha: 1)
    private var aspect: CGFloat = 3

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(url: URL, poster: URL?, playing: Bool, staticFrame: Bool = false, sky: NSColor? = nil) {
        shouldShowPoster = staticFrame
        shouldPlay = playing
        if let sky { self.sky = sky }
        if source != url {
            stop()
            source = url
            if let poster, let image = NSImage(contentsOf: poster) {
                aspect = image.size.width / max(1, image.size.height)
                posterImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
            let item = AVPlayerItem(url: url)
            let frames = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            item.add(frames)
            output = frames
            let video = AVPlayer(playerItem: item)
            video.isMuted = true
            video.actionAtItemEnd = .pause
            video.preventsDisplaySleepDuringVideoPlayback = false
            player = video
            completion = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.presentFrame()
                    self.finished = true
                    self.updatePlayback()
                }
            }
        }
        needsDisplay = true
        scheduleVisibilityCheck()
        updatePlayback()
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext,
              let image = shouldShowPoster ? posterImage : (frameImage ?? posterImage) else { return }
        let rect = CGRect(x: 0, y: 0, width: bounds.width, height: min(bounds.height, bounds.width / aspect))
        context.saveGState()
        context.clip(to: rect)
        context.interpolationQuality = .high
        context.draw(image, in: rect)
        // A broad flat section before the fade makes the boundary match the
        // card exactly. Smooth intermediate stops avoid the old bright stripe.
        let rgba = sky.usingColorSpace(.sRGB)!
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
            rgba.cgColor, rgba.cgColor, rgba.withAlphaComponent(0.82).cgColor,
            rgba.withAlphaComponent(0.34).cgColor, rgba.withAlphaComponent(0).cgColor,
            rgba.withAlphaComponent(0).cgColor, rgba.withAlphaComponent(0.22).cgColor,
            rgba.withAlphaComponent(0.72).cgColor, rgba.cgColor
        ] as CFArray, locations: [0, 0.025, 0.10, 0.23, 0.38, 0.72, 0.84, 0.95, 1])!
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.minY), options: [])
        context.restoreGState()
    }
    override func layout() { super.layout(); needsDisplay = true }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        scheduleVisibilityCheck()
        updatePlayback()
    }
    private func scheduleVisibilityCheck() {
        guard window != nil else { visibilityTimer?.invalidate(); visibilityTimer = nil; return }
        guard visibilityTimer == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePlayback() }
        }
        RunLoop.main.add(timer, forMode: .common)
        visibilityTimer = timer
    }
    private func updatePlayback() {
        let visible = window?.isVisible == true && !isHiddenOrHasHiddenAncestor && !visibleRect.isEmpty
        if shouldPlay && visible && !finished {
            player?.play()
            if displayTimer == nil {
                let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.presentFrame() }
                }
                RunLoop.main.add(timer, forMode: .common)
                displayTimer = timer
            }
        } else {
            player?.pause()
            displayTimer?.invalidate(); displayTimer = nil
        }
    }
    private func presentFrame() {
        guard let output, let player else { return }
        let time = player.currentTime()
        guard output.hasNewPixelBuffer(forItemTime: time),
              let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return }
        let image = CIImage(cvPixelBuffer: buffer)
        if let frame = imageContext.createCGImage(image, from: image.extent) {
            frameImage = frame
            needsDisplay = true
        }
    }
    func stop() {
        visibilityTimer?.invalidate(); visibilityTimer = nil
        displayTimer?.invalidate(); displayTimer = nil
        player?.pause()
        if let completion { NotificationCenter.default.removeObserver(completion) }
        completion = nil
        player?.replaceCurrentItem(with: nil); player = nil
        output = nil; frameImage = nil; posterImage = nil
        finished = false; source = nil
    }
}
