import AVFoundation

/// Small, original synthesized cues. Samples are generated locally and never
/// use the microphone, bundled audio assets or a network service.
@MainActor
final class SoundEffects {
    enum Cue { case attention, success }
    private var player: AVAudioPlayer?
    private var lastPlayed = Date.distantPast

    func play(_ cue: Cue) {
        guard Date().timeIntervalSince(lastPlayed) > 0.8 else { return }
        lastPlayed = Date()
        player = try? AVAudioPlayer(data: Self.wave(cue))
        player?.volume = 0.28
        player?.play()
    }

    static func wave(_ cue: Cue) -> Data {
        let notes: [Double]
        switch cue {
        case .attention: notes = [659.25, 880]
        case .success: notes = [523.25, 659.25, 1046.5]
        }
        let rate = 24_000
        let noteSpacing = 0.085
        let duration = Double(notes.count - 1) * noteSpacing + 0.22
        let samples = Int(duration * Double(rate))
        var pcm = Data(capacity: samples * 2)
        for index in 0..<samples {
            let time = Double(index) / Double(rate)
            var sample = 0.0
            for (n, frequency) in notes.enumerated() {
                let t = time - Double(n) * noteSpacing
                if t >= 0, t < 0.22 {
                    let envelope = min(1, t / 0.008) * pow(max(0, 1 - t / 0.22), 2)
                    sample += (sin(t * frequency * 2 * .pi) + 0.18 * sin(t * frequency * 4 * .pi)) * envelope * 0.22
                }
            }
            var value = Int16(max(-1, min(1, sample)) * 32767).littleEndian
            withUnsafeBytes(of: &value) { pcm.append(contentsOf: $0) }
        }
        var wave = Data("RIFF".utf8)
        func u32(_ value: UInt32) { var little = value.littleEndian; withUnsafeBytes(of: &little) { wave.append(contentsOf: $0) } }
        func u16(_ value: UInt16) { var little = value.littleEndian; withUnsafeBytes(of: &little) { wave.append(contentsOf: $0) } }
        u32(UInt32(36 + pcm.count)); wave.append(Data("WAVEfmt ".utf8)); u32(16)
        u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        wave.append(Data("data".utf8)); u32(UInt32(pcm.count)); wave.append(pcm)
        return wave
    }
}

