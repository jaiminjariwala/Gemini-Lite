import SwiftUI
import Combine
import AVFoundation
import Speech

/// Speech assets are managed by macOS; the app bundles no transcription model.
@MainActor final class SpeechInput: ObservableObject {
    @Published private(set) var busy = false
    @Published private(set) var status = ""
    @Published private(set) var waveformSamples: [WaveformSample] = []
    private var generation = 0
    private var session: (any DictationSession)?
    private var setup: Task<Void, Never>?
    func toggle(onText: @escaping @MainActor (String) -> Void, onError: @escaping @MainActor (String) -> Void) {
        if busy { stop(); return }
        guard #available(macOS 26, *) else { onError("On-device dictation requires macOS 26 or later."); return }
        busy = true; status = "Preparing dictation…"
        generation += 1; let currentGeneration = generation
        waveformSamples = []
        setup = Task { [self] in
            do {
                guard await AVCaptureDevice.requestAccess(for: .audio) else { throw DictationError.message("Allow microphone access in System Settings → Privacy & Security → Microphone.") }
                try Task.checkCancellation()
                let current = ModernDictation()
                session = current
                try await current.start(onText: { [weak self] text in
                    guard self?.generation == currentGeneration else { return }; onText(text)
                }, onLevel: { [weak self] level in
                    guard let self, self.generation == currentGeneration else { return }
                    self.waveformSamples.append(WaveformSample(time: Date().timeIntervalSinceReferenceDate, level: CGFloat(level)))
                    if self.waveformSamples.count > 256 { self.waveformSamples.removeFirst(self.waveformSamples.count - 256) }
                }, onStatus: { [weak self] in self?.status = $0 }, onError: { [weak self] message in
                    self?.stop(); onError(message)
                })
                try Task.checkCancellation()
                status = "Listening…"
            } catch is CancellationError { busy = false; status = "" }
            catch { stop(); onError(error.localizedDescription) }
        }
    }
    func stop(discard: Bool = false) {
        if discard { generation += 1 }
        setup?.cancel(); setup = nil
        guard let current = session else { busy = false; status = ""; return }
        session = nil; status = "Finishing dictation…"
        Task {
            await current.finish()
            busy = false; status = ""
        }
    }
}
@MainActor private protocol DictationSession: AnyObject { func finish() async }
private enum DictationError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let message) = self { return message }; return nil }
}
@available(macOS 26, *)
@MainActor private final class ModernDictation: DictationSession {
    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var analysisTask: Task<Void, Never>?
    private var resultTask: Task<Void, Never>?
    private var tapInstalled = false
    private var ending = false
    private var reservedLocale: Locale?
    func start(onText: @escaping @MainActor (String) -> Void, onLevel: @escaping @MainActor @Sendable (Float) -> Void, onStatus: @escaping @MainActor (String) -> Void, onError: @escaping @MainActor (String) -> Void) async throws {
        guard SpeechTranscriber.isAvailable else { throw DictationError.message("Apple's on-device transcription is unavailable on this Mac.") }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else { throw DictationError.message("English speech transcription is unavailable.") }
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        _ = try await AssetInventory.reserve(locale: locale); reservedLocale = locale
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            onStatus("Downloading Apple's speech assets…")
            try await install.downloadAndInstall()
        }
        try Task.checkCancellation()
        guard !ending else { throw CancellationError() }
        let sourceFormat = engine.inputNode.outputFormat(forBus: 0)
        guard sourceFormat.sampleRate > 0, sourceFormat.channelCount > 0,
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber], considering: sourceFormat) else { throw DictationError.message("No supported microphone format is available.") }
        let analyzer = SpeechAnalyzer(modules: [transcriber]); self.analyzer = analyzer
        try await analyzer.prepareToAnalyze(in: format)
        try Task.checkCancellation()
        guard !ending else { throw CancellationError() }
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        input = continuation
        let bridge = try AudioFeed(source: sourceFormat, target: format, continuation: continuation, onLevel: onLevel)
        resultTask = Task {
            var finalText = ""
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    let combined = finalText + (finalText.isEmpty || text.isEmpty ? "" : " ") + text
                    onText(combined)
                    if result.isFinal { finalText = combined }
                }
            } catch { if !Task.isCancelled { onError(error.localizedDescription) } }
        }
        analysisTask = Task {
            do { try await analyzer.start(inputSequence: stream) }
            catch { if !Task.isCancelled { onError(error.localizedDescription) } }
        }
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: sourceFormat) { buffer, _ in bridge.consume(buffer) }
        tapInstalled = true
        engine.prepare(); try engine.start()
    }
    func finish() async {
        guard !ending else { return }; ending = true
        engine.stop()
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        input?.finish(); input = nil
        if let analyzer { try? await analyzer.finalizeAndFinishThroughEndOfInput() }
        await resultTask?.value
        analysisTask?.cancel(); analysisTask = nil; resultTask = nil
        if let locale = reservedLocale { await AssetInventory.release(reservedLocale: locale); reservedLocale = nil }
    }
}
/// AVAudioEngine calls the tap serially. Conversion copies the tap's reused
/// buffer before yielding ownership to the analyzer's asynchronous input stream.
@available(macOS 26, *)
private final class AudioFeed: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let target: AVAudioFormat
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let onLevel: @MainActor @Sendable (Float) -> Void
    private var lastLevelTime = Date.distantPast
    private var smoothedLevel: Float = 0.06
    init(source: AVAudioFormat, target: AVAudioFormat, continuation: AsyncStream<AnalyzerInput>.Continuation, onLevel: @escaping @MainActor @Sendable (Float) -> Void) throws {
        guard let converter = AVAudioConverter(from: source, to: target) else { throw DictationError.message("Could not initialize microphone conversion.") }
        self.converter = converter; self.target = target; self.continuation = continuation; self.onLevel = onLevel
    }
    func consume(_ buffer: AVAudioPCMBuffer) {
        // Meter the microphone buffer, not the analyzer's converted buffer:
        // SpeechAnalyzer can request Int16 PCM, which has no floatChannelData.
        if Date().timeIntervalSince(lastLevelTime) >= 0.025 {
            let targetLevel = MicrophoneLevel.normalized(buffer)
            let response: Float = targetLevel > smoothedLevel ? 0.32 : 0.12
            smoothedLevel += (targetLevel - smoothedLevel) * response
            lastLevelTime = Date()
            let level = smoothedLevel
            Task { @MainActor [onLevel] in onLevel(level) }
        }
        let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate) + 64)
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, state in
            if supplied { state.pointee = .noDataNow; return nil }
            supplied = true; state.pointee = .haveData; return buffer
        }
        if error == nil, status != .error, output.frameLength > 0 {
            continuation.yield(AnalyzerInput(buffer: output))
        }
    }
}

/// Converts supported microphone PCM formats into a perceptual speech meter.
enum MicrophoneLevel {
    static func normalized(_ buffer: AVAudioPCMBuffer) -> Float {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return 0.06 }
        let stride = buffer.format.isInterleaved ? Int(buffer.format.channelCount) : 1
        var sum: Float = 0
        if let data = buffer.floatChannelData?[0] {
            for i in 0..<frames { let sample = data[i * stride]; sum += sample * sample }
        } else if let data = buffer.int16ChannelData?[0] {
            for i in 0..<frames { let sample = Float(data[i * stride]) / 32768; sum += sample * sample }
        } else if let data = buffer.int32ChannelData?[0] {
            for i in 0..<frames { let sample = Float(data[i * stride]) / 2147483648; sum += sample * sample }
        } else { return 0.06 }
        let rms = sqrt(sum / Float(frames))
        // Quiet speech remains visible without turning room noise into tall bars.
        let decibels = 20 * log10(max(rms, 0.00001))
        return min(1, max(0.06, (decibels + 60) / 42))
    }
}
