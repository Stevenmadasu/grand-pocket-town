import AVFoundation

/// Lightweight procedural chiptune sound effects (no external audio files).
@MainActor
final class SoundFX {
    static let shared = SoundFX()
    var muted = false

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 1)!
    private var ready = false

    private init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.25
    }

    enum Tone { case tap, step, door, coin, success, error }

    func play(_ tone: Tone) {
        guard !muted else { return }
        if !ready {
            try? engine.start()
            ready = true
        }
        if !engine.isRunning { try? engine.start() }
        switch tone {
        case .tap: schedule(freq: 520, dur: 0.04, gain: 0.15)
        case .step: schedule(freq: 220, dur: 0.03, gain: 0.08)
        case .door:
            schedule(freq: 330, dur: 0.06, gain: 0.18)
            schedule(freq: 440, dur: 0.08, gain: 0.18)
        case .coin:
            schedule(freq: 880, dur: 0.05, gain: 0.20)
            schedule(freq: 1320, dur: 0.09, gain: 0.18)
        case .success:
            schedule(freq: 523, dur: 0.06, gain: 0.18)
            schedule(freq: 659, dur: 0.08, gain: 0.18)
        case .error:
            schedule(freq: 190, dur: 0.09, gain: 0.16)
        }
    }

    private func schedule(freq: Double, dur: Double, gain: Float) {
        let count = AVAudioFrameCount(format.sampleRate * dur)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return }
        buf.frameLength = count
        guard let ch = buf.floatChannelData?[0] else { return }
        let sr = format.sampleRate
        for i in 0..<Int(count) {
            let env = Float(1.0 - Double(i) / Double(count))
            let wave: Float = sin(2 * .pi * freq * Double(i) / sr) >= 0 ? 1 : -1
            ch[i] = wave * gain * env
        }
        player.scheduleBuffer(buf, completionHandler: nil)
        if !player.isPlaying { player.play() }
    }
}
