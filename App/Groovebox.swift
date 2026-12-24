// SPDX-License-Identifier: GPL-3.0-or-later
import AVFoundation
import SwiftUI

struct StepState: Equatable {
    var on = false
    var velocity: Float = 1
    var locks: [Int: Float] = [:]
    var notes: [Float] = []
}

struct TrackState: Equatable {
    var name: String
    var hue: Color
    var sound: Sound
    var values: [Float]
    var steps = [StepState](repeating: StepState(), count: 64)
    var mute = false, solo = false

    init(_ name: String, _ hue: Color, _ sound: String, level: Float = 0.75, pan: Float = 0) {
        self.name = name; self.hue = hue; self.sound = Sound.named(sound)
        values = [Float](repeating: 0.5, count: P.count)
        values[P.level] = level; values[P.pan] = pan
        values[P.filter] = 0; values[P.cutoff] = 1; values[P.resonance] = 0.1
        for (k, v) in Self.values(of: self.sound) { values[k] = v }
    }
    static func values(of s: Sound) -> [Int: Float] {
        var d: [Int: Float] = [P.engine: Float(s.engine), P.note: s.note, P.gate: s.gate, P.attack: s.attack, P.fade: s.fade, P.trim: s.trim]
        for (i, c) in s.controls.enumerated() where i < 14 { d[i] = c }
        return d
    }
}

/// The whole instrument: what the screen shows, and what the sound core plays.
@MainActor final class Groovebox: ObservableObject {
    @Published private(set) var tracks: [TrackState]
    @Published var selected = 0 { didSet { if selected != oldValue { pins = [] } } }
    @Published var pins: Set<Int> = []              // steps being edited; empty = the whole track
    @Published var page = 0
    @Published private(set) var length = 16
    @Published private(set) var bpm = 122
    @Published private(set) var playing = false
    @Published private(set) var playhead = -1
    @Published private(set) var glow = [Float](repeating: 0, count: 12)
    @Published private(set) var problem: String?
    @Published private(set) var canUndo = false
    var wroteWhileHeld = false

    private let core = sled_create()!
    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    private var timer: Timer?
    private var history: [(tracks: [TrackState], length: Int)] = []

    var track: TrackState { tracks[selected] }
    var target: String {
        guard let s = pins.min() else { return track.name }
        return pins.count == 1 ? "\(track.name) · only step \(s + 1)" : "\(track.name) · \(pins.count) steps"
    }

    init() {
        tracks = Self.starter()
        for i in tracks.indices { push(i) }
        sled_set_choke(core, 2, 1); sled_set_choke(core, 3, 1)
        sled_set_tempo(core, Float(bpm)); sled_set_length(core, Int32(length))
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            MainActor.assumeIsolated { if began { self?.stop() } }
        }
    }

    /// A plain house beat, so there is something to play with straight away.
    static func starter() -> [TrackState] {
        let red = Color(red: 0.87, green: 0.23, blue: 0.07), pink = Color(red: 0.85, green: 0.11, blue: 0.45)
        let gold = Color(red: 0.66, green: 0.39, blue: 0), plum = Color(red: 0.71, green: 0.18, blue: 0.77)
        var t = [TrackState("Kick", red, "Kick 01", level: 0.95), TrackState("Snare", pink, "Snare 01", level: 0.7),
                 TrackState("Hat", gold, "Hat 01", level: 0.55, pan: 0.15), TrackState("Open", gold, "Hat 03", level: 0.5, pan: 0.15),
                 TrackState("Clap", pink, "Clap 01", level: 0.75), TrackState("Low tom", plum, "Tom 06", level: 0.7, pan: -0.3),
                 TrackState("High tom", plum, "Tom 03", level: 0.65, pan: 0.3), TrackState("Cymbal", gold, "Cymbal 01", level: 0.5, pan: -0.2),
                 TrackState("Bass", Color(red: 0.44, green: 0.25, blue: 0.96), "Bass 01", level: 0.75),
                 TrackState("Lead", Color(red: 0.1, green: 0.38, blue: 0.94), "Lead 08", level: 0.5, pan: 0.1),
                 TrackState("Chord", Color(red: 0.03, green: 0.5, blue: 0.32), "Chord 06", level: 0.6),
                 TrackState("Extra", Color(red: 0, green: 0.48, blue: 0.54), "Tom 05", level: 0.6)]
        func put(_ i: Int, _ steps: [Int], velocity: Float = 1) { for s in steps { t[i].steps[s].on = true; t[i].steps[s].velocity = velocity } }
        put(0, [0, 4, 8, 12]); put(4, [4, 12]); put(2, [0, 4, 6, 8, 12, 14], velocity: 0.7); put(3, [2, 10], velocity: 0.8)
        put(8, [2, 3, 6, 10, 11, 14]); t[8].steps[11].locks[P.note] = t[8].values[P.note] + 12
        put(10, [3, 6]); for s in [3, 6] { t[10].steps[s].notes = [57, 60, 64, 67] }
        put(6, [15], velocity: 0.7)
        return t
    }

    // MARK: talking to the sound core

    private func push(_ i: Int) {
        let n = Int32(i), t = tracks[i]
        for (k, v) in t.values.enumerated() { sled_set_param(core, n, Int32(k), v) }
        sled_set_mute(core, n, t.mute ? 1 : 0); sled_set_solo(core, n, t.solo ? 1 : 0)
        for s in t.steps.indices { push(i, step: s) }
    }
    private func push(_ i: Int, step s: Int) {
        let n = Int32(i), k = Int32(s), st = tracks[i].steps[s]
        sled_unlock(core, n, k, -1)
        for (p, v) in st.locks { sled_lock(core, n, k, Int32(p), v) }
        sled_set_step_notes(core, n, k, st.notes, Int32(st.notes.count))
        sled_set_step(core, n, k, st.on ? 1 : 0, st.velocity)
    }

    // MARK: editing

    func remember() {
        history.append((tracks, length)); if history.count > 80 { history.removeFirst() }
        canUndo = true
    }
    func undo() {
        guard let last = history.popLast() else { return }
        tracks = last.tracks; length = last.length; pins = []; canUndo = !history.isEmpty
        if page * 16 >= length { page = 0 }
        for i in tracks.indices { push(i) }
        sled_set_length(core, Int32(length))
    }

    func value(_ p: Int) -> Float {
        if let s = pins.min(), let v = track.steps[s].locks[p] { return v }
        return track.values[p]
    }
    func isLocked(_ p: Int) -> Bool { pins.contains { track.steps[$0].locks[p] != nil } }

    /// Changes the pinned steps if there are any, otherwise the whole track. Call `remember()` once per gesture first.
    func set(_ changes: [Int: Float]) {
        if pins.isEmpty {
            for (p, v) in changes { tracks[selected].values[p] = v; sled_set_param(core, Int32(selected), Int32(p), v) }
        } else {
            wroteWhileHeld = true
            for s in pins {
                for (p, v) in changes { tracks[selected].steps[s].locks[p] = v }
                tracks[selected].steps[s].on = true
                push(selected, step: s)
            }
        }
    }
    func use(_ s: Sound) {
        remember()
        if pins.isEmpty { tracks[selected].sound = s }
        set(TrackState.values(of: s))
        hear()
    }
    func browse(_ by: Int) {
        let list = Sound.all, now = currentSound
        guard let i = list.firstIndex(where: { $0.name == now.name }) else { return }
        use(list[(i + by + list.count) % list.count])
    }
    /// The sound now being edited: a locked step may use a different one from its track.
    var currentSound: Sound {
        guard let s = pins.min(), track.steps[s].locks[P.trim] != nil else { return track.sound }
        let l = track.steps[s].locks
        return Sound.all.first { Float($0.engine) == l[P.engine] && $0.trim == l[P.trim] } ?? track.sound
    }

    func toggle(step s: Int) {
        remember()
        tracks[selected].steps[s].on.toggle()
        if tracks[selected].steps[s].on, selected == 10, tracks[selected].steps[s].notes.isEmpty {
            tracks[selected].steps[s].notes = tracks[selected].steps.first { !$0.notes.isEmpty }?.notes ?? [57, 60, 64, 67]
        }
        push(selected, step: s)
    }
    func clearLocks() {
        remember()
        for s in pins { tracks[selected].steps[s].locks = [:]; push(selected, step: s) }
    }
    func mute(_ i: Int) { tracks[i].mute.toggle(); sled_set_mute(core, Int32(i), tracks[i].mute ? 1 : 0) }
    func solo(_ i: Int) { tracks[i].solo.toggle(); sled_set_solo(core, Int32(i), tracks[i].solo ? 1 : 0) }
    func isSilenced(_ i: Int) -> Bool { tracks[i].mute || (!tracks[i].solo && tracks.contains { $0.solo }) }

    func setLength(_ n: Int) {
        remember()
        if n > length {  // a longer pattern starts as a repeat of what is there
            for i in tracks.indices { for s in length..<n where !tracks[i].steps[s].on { tracks[i].steps[s] = tracks[i].steps[s % length]; push(i, step: s) } }
        }
        length = n; sled_set_length(core, Int32(n)); if page * 16 >= n { page = 0 }
    }
    func tempo(_ by: Int) { bpm = min(220, max(50, bpm + by)); sled_set_tempo(core, Float(bpm)) }

    // MARK: playing

    func hear() { guard !playing, wake() else { return }; sled_play_now(core, Int32(selected), Int32(pins.min() ?? -1)) }
    func togglePlay() {
        if playing { stop(); return }
        guard wake() else { return }
        playing = true; sled_set_playing(core, 1)
    }
    private func stop() { playing = false; playhead = -1; sled_set_playing(core, 0) }

    private func wake() -> Bool {
        do {
            if node == nil {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback)
                try session.setPreferredSampleRate(48000)
                try session.setPreferredIOBufferDuration(0.005)
                try session.setActive(true)
                let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
                let n = Self.makeNode(core, format)
                engine.attach(n); engine.connect(n, to: engine.mainMixerNode, format: format)
                node = n
                timer = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
            }
            if !engine.isRunning { try AVAudioSession.sharedInstance().setActive(true); try engine.start() }
            problem = nil
            return true
        } catch { problem = "Sound could not start: \(error.localizedDescription)"; return false }
    }
    private nonisolated static func makeNode(_ core: OpaquePointer, _ format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frames, list in
            let b = UnsafeMutableAudioBufferListPointer(list)
            if b.count > 1, let l = b[0].mData?.assumingMemoryBound(to: Float.self), let r = b[1].mData?.assumingMemoryBound(to: Float.self) {
                sled_render(core, l, r, frames)
            }
            return noErr
        }
    }
    private func poll() {
        let at = Int(sled_step(core)); if at != playhead { playhead = at }
        var g = glow
        for i in 0..<12 { let m = sled_meter(core, Int32(i)); g[i] = max(min(1, m * 1.6), g[i] * 0.75); if g[i] < 0.02 { g[i] = 0 } }
        if g != glow { glow = g }
    }
}
