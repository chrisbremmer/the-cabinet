import AVFAudio

/// Called on the player run loop. Schedule a few buffers ahead to absorb
/// jitter, with bounded latency after window drags or an audio route change.
@MainActor
final class AudioOutput {
    private let engine = AVAudioEngine()
    private let speaker = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    private var queued = 0
    private var generation = 0
    private var dc: [Float] = [0, 0]

    init() {
        engine.attach(speaker)
        engine.connect(speaker, to: engine.mainMixerNode, format: format)
    }

    func stop() {
        generation += 1
        speaker.stop()
        engine.pause()
        queued = 0
    }

    func play(_ stereo: UnsafeBufferPointer<UInt8>, volume: Double) throws {
        guard volume > 0 else {
            if queued > 0 || engine.isRunning { stop() }
            return
        }
        if !engine.isRunning {
            if queued > 0 { stop() }
            try engine.start()
        }
        speaker.volume = Float(volume)
        guard queued < 7, let pcm = AVAudioPCMBuffer(pcmFormat: format,
                                                     frameCapacity: AVAudioFrameCount(stereo.count / 2)),
              let channels = pcm.floatChannelData else { return }
        pcm.frameLength = pcm.frameCapacity
        for channel in 0..<2 {
            var baseline = dc[channel]
            for i in 0..<Int(pcm.frameLength) {
                let sample = Float(stereo[i * 2 + channel]) / 255.0
                baseline += 0.002 * (sample - baseline)
                channels[channel][i] = sample - baseline
            }
            dc[channel] = baseline
        }
        queued += 1
        speaker.scheduleBuffer(pcm, completionCallbackType: .dataPlayedBack) { [weak self, generation] _ in
            DispatchQueue.main.async { [weak self] in
                guard let self, generation == self.generation else { return }
                self.queued -= 1
            }
        }
        if queued >= 3 && !speaker.isPlaying { speaker.play() }
    }
}
