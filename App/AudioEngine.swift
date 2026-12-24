// SPDX-License-Identifier: GPL-3.0-or-later
import AVFoundation

/// Owns the sound core and feeds it to the phone's speaker.
@MainActor final class AudioEngine: ObservableObject {
    @Published private(set) var playing = false
    @Published private(set) var status = "Ready"
    @Published private(set) var hits: UInt64 = 0
    @Published var bpm = 120.0 { didSet { sled_set_tempo(core, Float(bpm)) } }

    private let core = sled_create()!
    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    private var timer: Timer?

    func toggle() {
        do {
            if node == nil { try start() }
            if !engine.isRunning { try engine.start() }
            playing.toggle()
            sled_set_playing(core, playing ? 1 : 0)
        } catch { status = "Audio error: \(error.localizedDescription)" }
    }

    private func start() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback)
        try session.setPreferredSampleRate(48000)
        try session.setPreferredIOBufferDuration(0.005)
        try session.setActive(true)
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
        let n = Self.makeNode(core: core, format: format)
        engine.attach(n)
        engine.connect(n, to: engine.mainMixerNode, format: format)
        node = n
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private nonisolated static func makeNode(core: OpaquePointer, format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frames, list in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            if let out = buffers[0].mData?.assumingMemoryBound(to: Float.self) {
                sled_render(core, out, frames)
            }
            return noErr
        }
    }

    private func poll() {
        hits = sled_hits(core)
        status = playing && sled_frames(core) > 0 ? "Playing" : "Ready"
    }
}
