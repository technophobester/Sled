// SPDX-License-Identifier: GPL-3.0-or-later
import AVFoundation
import SwiftUI

struct StepState: Equatable {
    var on = false
    var velocity: Float = 1
    var locks: [Int: Float] = [:]
    var notes: [Float] = []   // exact notes, used when the song has no progression
    var degree = 0            // steps up the current chord's scale, used when it has one
    var mine = false          // placed or changed by hand: the drum map leaves it alone
    var isPlain: Bool { self == StepState() }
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
    @Published private(set) var pack: PrivatePack?
    @Published private(set) var harmony: SongHarmony?
    @Published private(set) var songName: String?
    @Published private(set) var mapSpot: [Int: CGPoint] = [:]   // last place touched on each drum map
    @Published var map = 0
    @Published var busy: Float = 55
    @Published var message: String?

    private let core = sled_create()!
    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    private var timer: Timer?
    private var history: [(tracks: [TrackState], length: Int, harmony: SongHarmony?, spots: [Int: CGPoint])] = []
    private var saving: Task<Void, Never>?
    static let bass = 8, lead = 9, chord = 10
    static let drumLanes = [0, 1, 2, 6, 11, 5, 3, 7]  // which track plays each lane of a groove

    var track: TrackState { tracks[selected] }
    var target: String {
        guard let s = pins.min() else { return track.name }
        return pins.count == 1 ? "\(track.name) · only step \(s + 1)" : "\(track.name) · \(pins.count) steps"
    }

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-fresh") { Files.wipeForTests() }
        tracks = Self.starter()
        if args.contains("-testPack"), let d = try? JSONEncoder().encode(PrivatePack.plain()) {
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("test.json")
            try? d.write(to: u); pack = try? PrivatePack.install(from: u)
        } else { pack = PrivatePack.stored() }
        if let d = try? Data(contentsOf: Files.current), let song = try? JSONDecoder().decode(SavedSong.self, from: d) { apply(song) }
        pushAll()
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            MainActor.assumeIsolated { if began { self?.stop() } }
        }
        for n in [UIApplication.willResignActiveNotification, UIApplication.willTerminateNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.saveNow() } }
        }
    }
    private func pushAll() {
        for i in tracks.indices { push(i) }
        sled_set_tempo(core, Float(bpm)); sled_set_length(core, Int32(length))
    }

    /// A plain house beat, so there is something to play with straight away.
    static func starter() -> [TrackState] {
        let red = Color(red: 0.87, green: 0.23, blue: 0.07), pink = Color(red: 0.85, green: 0.11, blue: 0.45)
        let gold = Color(red: 0.66, green: 0.39, blue: 0), plum = Color(red: 0.71, green: 0.18, blue: 0.77)
        var t = [TrackState("Kick", red, "Kick 01", level: 0.95), TrackState("Snare", pink, "Snare 01", level: 0.7),
                 TrackState("Hat", gold, "Hat 01", level: 0.55, pan: 0.15), TrackState("Ride", gold, "Cymbal 08", level: 0.45, pan: 0.2),
                 TrackState("Clap", pink, "Clap 01", level: 0.75), TrackState("Lo tom", plum, "Tom 06", level: 0.7, pan: -0.3),
                 TrackState("Hi tom", plum, "Tom 03", level: 0.65, pan: 0.3), TrackState("Cymbal", gold, "Cymbal 01", level: 0.5, pan: -0.2),
                 TrackState("Bass", Color(red: 0.44, green: 0.25, blue: 0.96), "Bass 01", level: 0.75),
                 TrackState("Lead", Color(red: 0.1, green: 0.38, blue: 0.94), "Lead 08", level: 0.5, pan: 0.1),
                 TrackState("Chord", Color(red: 0.03, green: 0.5, blue: 0.32), "Chord 06", level: 0.6),
                 TrackState("Mid tom", plum, "Tom 02", level: 0.65)]
        func put(_ i: Int, _ steps: [Int], velocity: Float = 1) { for s in steps { t[i].steps[s].on = true; t[i].steps[s].velocity = velocity } }
        put(0, [0, 4, 8, 12]); put(4, [4, 12]); put(2, [0, 4, 6, 8, 12, 14], velocity: 0.7); put(3, [2, 10], velocity: 0.8)
        put(8, [2, 3, 6, 10, 11, 14])
        put(10, [3, 6]); for s in [3, 6] { t[10].steps[s].notes = [57, 60, 64, 67] }
        put(6, [15], velocity: 0.7)
        t[8].steps[11].degree = 7
        return t
    }

    // MARK: talking to the sound core

    private func push(_ i: Int) {
        let n = Int32(i), t = tracks[i]
        for (k, v) in t.values.enumerated() { sled_set_param(core, n, Int32(k), v) }
        sled_set_mute(core, n, t.mute ? 1 : 0); sled_set_solo(core, n, t.solo ? 1 : 0)
        // Hats cut each other off, whichever track they are on.
        sled_set_choke(core, n, t.sound.family == "Hat" ? 1 : 0)
        for s in t.steps.indices { push(i, step: s) }
    }

    // MARK: chords

    func chord(bar: Int) -> PrivatePack.Voicing? {
        guard let h = harmony, let p = pack, p.harmony.charts.indices.contains(h.chart) else { return nil }
        let b = bar % 4, id = p.harmony.charts[h.chart].chords[b][min(6, max(0, b < 2 ? h.opening : h.ending))]
        return p.harmony.voicings[id][((h.key % 12) + 12) % 12]
    }
    /// The notes a step plays. Bass and lead are stored as steps of the chord's own scale, so they follow every chord.
    func sounding(_ i: Int, step s: Int) -> [Float] {
        let t = tracks[i], st = t.steps[s], shift = t.values[P.note] - t.sound.note
        guard [Self.bass, Self.lead, Self.chord].contains(i) else { return st.notes.map { $0 + shift } }
        guard let c = chord(bar: s / 16) else {
            if i == Self.chord { return st.notes.map { $0 + shift } }
            let minor = [0, 2, 3, 5, 7, 8, 10]
            return [t.values[P.note] + Float(Self.climb(minor, st.degree))]
        }
        if i == Self.chord { return c.upper.map { Float($0) + shift } }
        let up = c.scale.map { (($0 - c.root) % 12 + 12) % 12 }.sorted()
        if i == Self.bass {
            if st.degree == 0 { return [Float(c.bass) + shift] }     // slash chords keep their own bass note
            let root = c.bass - ((c.bass - c.root) % 12 + 12) % 12
            return [Float(root + Self.climb(up, st.degree)) + shift]
        }
        return [Float(60 + c.root - (c.root > 7 ? 12 : 0) + Self.climb(up, st.degree)) + shift]
    }
    static func climb(_ scale: [Int], _ degree: Int) -> Int {
        let n = scale.count, o = Int((Double(degree) / Double(n)).rounded(.down))
        return scale[degree - o * n] + 12 * o
    }
    func setHarmony(_ h: SongHarmony?, newGesture: Bool = true) {
        if newGesture { remember() }
        harmony = h
        if h != nil, length < 64 { grow(to: 64) }
        for i in [Self.bass, Self.lead, Self.chord] { for s in 0..<64 { push(i, step: s) } }
        touched()
    }

    // MARK: drum map

    func groove(near p: CGPoint) -> PrivatePack.Groove? {
        guard let p2 = pack, p2.maps.indices.contains(map) else { return nil }
        return p2.maps[map].grooves.min { hypot($0.x - Float(p.x), $0.y - Float(p.y)) < hypot($1.x - Float(p.x), $1.y - Float(p.y)) }
    }
    /// Writes the groove at a point into the drum tracks as ordinary steps. Steps you placed yourself stay.
    func drums(at point: CGPoint) {
        guard let pack, pack.maps.indices.contains(map) else { return }
        let g = pack.maps[map].grooves
        var at = point
        if let n = groove(near: point), hypot(n.x - Float(point.x), n.y - Float(point.y)) < 0.035 { at = CGPoint(x: CGFloat(n.x), y: CGFloat(n.y)) }
        mapSpot[map] = at
        var out = [Float](repeating: 0, count: 256)
        sled_blend(g.map(\.x), g.map(\.y), g.flatMap(\.levels), g.flatMap(\.velocities), Int32(g.count), Float(at.x), Float(at.y), busy, &out)
        if length < 32 { grow(to: 32) }
        var fresh: [Int: [Int: Float]] = [4: [:]]
        for lane in 0..<8 { fresh[Self.drumLanes[lane]] = Dictionary(uniqueKeysWithValues: (0..<32).compactMap { out[lane * 32 + $0] > 0 ? ($0, out[lane * 32 + $0]) : nil }) }
        for (i, hits) in fresh {
            for s in 0..<64 where !tracks[i].steps[s].mine {
                let v = hits[s % 32], on = v != nil, old = tracks[i].steps[s]
                if old.on != on || (on && old.velocity != v) { tracks[i].steps[s] = StepState(on: on, velocity: v ?? 1); push(i, step: s) }
            }
        }
        touched()
    }

    // MARK: songs

    private func saved() -> SavedSong {
        SavedSong(name: songName, bpm: bpm, length: length, tracks: tracks.map { t in
            .init(name: t.name, sound: t.sound.name, values: t.values, steps: t.steps.enumerated().compactMap { i, s in
                s.isPlain ? nil : .init(i: i, on: s.on, velocity: s.velocity, locks: s.locks.isEmpty ? nil : s.locks, notes: s.notes.isEmpty ? nil : s.notes, degree: s.degree == 0 ? nil : s.degree, mine: s.mine ? true : nil)
            }, mute: t.mute, solo: t.solo)
        }, harmony: harmony)
    }
    private func apply(_ song: SavedSong) {
        var new = Self.starter()
        for (i, t) in song.tracks.enumerated() where i < new.count {
            if let s = Sound.all.first(where: { $0.name == t.sound }) { new[i].sound = s }
            for (k, v) in t.values.enumerated() where k < P.count && v.isFinite { new[i].values[k] = v }
            new[i].mute = t.mute ?? false; new[i].solo = t.solo ?? false
            new[i].steps = [StepState](repeating: StepState(), count: 64)
            for s in t.steps where (0..<64).contains(s.i) {
                new[i].steps[s.i] = StepState(on: s.on, velocity: s.velocity, locks: (s.locks ?? [:]).filter { (0..<P.count).contains($0.key) }, notes: Array((s.notes ?? []).prefix(4)), degree: min(21, max(-14, s.degree ?? 0)), mine: s.mine ?? false)
            }
        }
        tracks = new; bpm = min(220, max(50, song.bpm)); length = [16, 32, 64].contains(song.length) ? song.length : 16
        harmony = song.harmony; songName = song.name; pins = []; page = 0; history = []; canUndo = false; mapSpot = [:]
    }
    /// Every change is kept automatically a moment later.
    private func touched() {
        saving?.cancel()
        saving = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { self?.saveNow() }
        }
    }
    func saveNow() {
        saving?.cancel()
        do {
            let data = try JSONEncoder().encode(saved())
            try data.write(to: Files.current, options: .atomic)
            if let n = songName { try data.write(to: Files.song(n), options: .atomic) }
        } catch { message = "Your song could not be saved: \(error.localizedDescription)" }
    }
    func save(as raw: String) {
        let n = Files.tidy(raw); guard !n.isEmpty else { return }
        songName = n; saveNow()
    }
    func open(_ name: String) {
        saveNow()
        do { apply(try JSONDecoder().decode(SavedSong.self, from: Data(contentsOf: Files.song(name)))); songName = name; pushAll(); saveNow() }
        catch { message = "“\(name)” could not be opened: \(error.localizedDescription)" }
    }
    func newSong() {
        saveNow(); songName = nil; harmony = nil
        tracks = Self.starter(); length = 16; pins = []; page = 0; history = []; canUndo = false; mapSpot = [:]
        pushAll(); saveNow()
    }
    func delete(_ name: String) {
        try? FileManager.default.removeItem(at: Files.song(name)); if songName == name { songName = nil }
        objectWillChange.send()
    }
    func loadPack(_ r: Result<URL, Error>) {
        do {
            let p = try PrivatePack.install(from: r.get()); pack = p; map = 0; pushAll()
            message = "Loaded \(p.maps.reduce(0) { $0 + $1.grooves.count }) drum grooves and \(p.harmony.charts.count) progressions. They stay on this iPhone."
        } catch { message = error.localizedDescription }
    }
    private func push(_ i: Int, step s: Int) {
        let n = Int32(i), k = Int32(s), st = tracks[i].steps[s]
        sled_unlock(core, n, k, -1)
        for (p, v) in st.locks { sled_lock(core, n, k, Int32(p), v) }
        let notes = sounding(i, step: s)
        sled_set_step_notes(core, n, k, notes, Int32(notes.count))
        sled_set_step(core, n, k, st.on ? 1 : 0, st.velocity)
    }

    // MARK: editing

    func remember() {
        history.append((tracks, length, harmony, mapSpot)); if history.count > 80 { history.removeFirst() }
        canUndo = true
    }
    func undo() {
        guard let last = history.popLast() else { return }
        tracks = last.tracks; length = last.length; harmony = last.harmony; mapSpot = last.spots; pins = []; canUndo = !history.isEmpty
        if page * 16 >= length { page = 0 }
        pushAll(); touched()
    }

    func value(_ p: Int) -> Float {
        if let s = pins.min(), let v = track.steps[s].locks[p] { return v }
        return track.values[p]
    }
    func isLocked(_ p: Int) -> Bool { pins.contains { track.steps[$0].locks[p] != nil } }

    /// Changes the pinned steps if there are any, otherwise the whole track. Call `remember()` once per gesture first.
    func set(_ changes: [Int: Float]) {
        defer { touched() }
        if pins.isEmpty {
            for (p, v) in changes { tracks[selected].values[p] = v; sled_set_param(core, Int32(selected), Int32(p), v) }
            if changes[P.note] != nil { for s in 0..<64 { push(selected, step: s) } }
        } else {
            wroteWhileHeld = true
            for s in pins {
                for (p, v) in changes { tracks[selected].steps[s].locks[p] = v }
                tracks[selected].steps[s].on = true; tracks[selected].steps[s].mine = true
                push(selected, step: s)
            }
        }
    }
    func use(_ s: Sound) {
        remember()
        if pins.isEmpty { tracks[selected].sound = s; sled_set_choke(core, Int32(selected), s.family == "Hat" ? 1 : 0) }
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
        tracks[selected].steps[s].on.toggle(); tracks[selected].steps[s].mine = true
        if tracks[selected].steps[s].on, selected == 10, tracks[selected].steps[s].notes.isEmpty {
            tracks[selected].steps[s].notes = tracks[selected].steps.first { !$0.notes.isEmpty }?.notes ?? [57, 60, 64, 67]
        }
        push(selected, step: s); touched()
    }
    /// Bass and lead: which note of the chord's scale the pinned steps play.
    func setDegree(_ d: Int) {
        wroteWhileHeld = true
        for s in pins { tracks[selected].steps[s].degree = min(14, max(-7, d)); tracks[selected].steps[s].on = true; tracks[selected].steps[s].mine = true; push(selected, step: s) }
        touched()
    }
    func clearLocks() {
        remember()
        for s in pins { tracks[selected].steps[s].locks = [:]; tracks[selected].steps[s].degree = 0; push(selected, step: s) }
        touched()
    }
    func mute(_ i: Int) { tracks[i].mute.toggle(); sled_set_mute(core, Int32(i), tracks[i].mute ? 1 : 0); touched() }
    func solo(_ i: Int) { tracks[i].solo.toggle(); sled_set_solo(core, Int32(i), tracks[i].solo ? 1 : 0); touched() }
    func isSilenced(_ i: Int) -> Bool { tracks[i].mute || (!tracks[i].solo && tracks.contains { $0.solo }) }

    func setLength(_ n: Int) {
        remember(); if n > length { grow(to: n) }
        length = n; sled_set_length(core, Int32(n)); if page * 16 >= n { page = 0 }
        touched()
    }
    /// A longer pattern starts as a repeat of what is there.
    private func grow(to n: Int) {
        for i in tracks.indices { for s in length..<n { tracks[i].steps[s] = tracks[i].steps[s % length]; push(i, step: s) } }
        length = n; sled_set_length(core, Int32(n))
    }
    func tempo(_ by: Int) { bpm = min(220, max(50, bpm + by)); sled_set_tempo(core, Float(bpm)); touched() }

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
