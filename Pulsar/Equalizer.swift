import AVFoundation
import SwiftUI

// Only imported, locally decoded files pass through this processor.
final class EqualizedTrack {
    static let frequencies = [80, 250, 1000, 4000, 12000]
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: frequencies.count)
    private let tempo = AVAudioUnitTimePitch()
    private let file: AVAudioFile
    private var start: AVAudioFramePosition = 0
    private var generation = UUID()
    private var scheduled = false
    var finished: (() -> Void)?
    var rate: Float {
        get { tempo.rate }
        set { tempo.rate = newValue }
    }
    private var sampleRate: Double { file.processingFormat.sampleRate }
    var position: Double {
        guard let render = node.lastRenderTime, let time = node.playerTime(forNodeTime: render) else {
            return Double(start) / sampleRate
        }
        return max(0, Double(start + time.sampleTime) / sampleRate)
    }

    init(url: URL, gains: [Float], speed: Double) throws {
        file = try AVAudioFile(forReading: url)
        guard file.length > 0, file.length <= Int64(UInt32.max), file.processingFormat.channelCount <= 2 else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        engine.attach(node)
        engine.attach(eq)
        engine.attach(tempo)
        let format = file.processingFormat
        engine.connect(node, to: eq, format: format)
        engine.connect(eq, to: tempo, format: format)
        engine.connect(tempo, to: engine.mainMixerNode, format: format)
        for (band, frequency) in zip(eq.bands, Self.frequencies) {
            band.filterType = .parametric
            band.frequency = min(Float(frequency), Float(sampleRate * 0.45))
            band.bandwidth = 1.4
            band.bypass = false
        }
        rate = Float(speed)
        configure(gains)
    }

    func configure(_ gains: [Float]) {
        for (band, gain) in zip(eq.bands, gains) { band.gain = gain }
        eq.globalGain = -max(0, gains.max() ?? 0)
    }

    func seek(_ seconds: Double) {
        let resume = node.isPlaying
        generation = UUID()
        node.stop()
        start = min(file.length - 1, max(0, Int64(seconds * sampleRate)))
        let token = generation
        node.scheduleSegment(file, startingFrame: start, frameCount: AVAudioFrameCount(file.length - start),
                             at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.generation == token else { return }
                self.scheduled = false
                self.finished?()
            }
        }
        scheduled = true
        if resume && engine.isRunning { node.play() }
    }

    func play() throws {
        if !engine.isRunning { try engine.start() }
        if !scheduled { seek(Double(start) / sampleRate) }
        node.play()
    }

    func pause() {
        // The node no longer exposes its render time once the engine pauses.
        let frame = AVAudioFramePosition(position * sampleRate)
        generation = UUID()
        node.stop()
        engine.pause()
        scheduled = false
        start = min(file.length - 1, max(0, frame))
    }

    func stop() {
        generation = UUID()
        node.stop()
        engine.stop()
        scheduled = false
    }
}

struct EqualizerSettings: View {
    @Environment(Player.self) private var player
    var body: some View {
        List {
            ForEach(Array(EqualizedTrack.frequencies.enumerated()), id: \.element) { index, frequency in
                VStack {
                    HStack {
                        Text(frequency.formatted() + " Hz")
                        Spacer()
                        Text(Int(player.gains[index]).formatted() + " dB").monospacedDigit()
                    }
                    Slider(value: Binding(get: { player.gains[index] }, set: { player.gains[index] = $0 }),
                           in: -12...12, step: 1)
                        .accessibilityLabel(frequency.formatted() + " Hz")
                }
            }
            Button(Copy.flat) { player.gains = Array(repeating: 0, count: EqualizedTrack.frequencies.count) }
        }.settingsStyle(Copy.eq)
    }
}
