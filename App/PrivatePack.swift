// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Drum grooves and chord progressions that live in a file on the phone, never in this repository.
struct PrivatePack: Codable {
    struct Groove: Codable { var name: String, x: Float, y: Float, levels: [Float], velocities: [Float] }
    struct Map: Codable { var name: String, grooves: [Groove] }
    struct Voicing: Codable { var name: String, root: Int, bass: Int, upper: [Int], scale: [Int] }
    struct Chart: Codable { var name: String, chords: [[Int]] }          // 4 bars, 7 choices each
    struct Harmony: Codable { var voicings: [[Voicing]], charts: [Chart] }  // each chord in 12 keys

    var sledPack: Int, maps: [Map], harmony: Harmony

    enum Problem: LocalizedError {
        case wrongFile, damaged(String)
        var errorDescription: String? {
            switch self {
            case .wrongFile: return "That is not a Sled private file."
            case .damaged(let what): return "The file is damaged: \(what)."
            }
        }
    }
    static func read(_ data: Data) throws -> PrivatePack {
        guard let p = try? JSONDecoder().decode(PrivatePack.self, from: data), p.sledPack == 1 else { throw Problem.wrongFile }
        for m in p.maps {
            guard !m.grooves.isEmpty, m.grooves.count <= 64 else { throw Problem.damaged(m.name) }
            for g in m.grooves where g.levels.count != 256 || g.velocities.count != 256 { throw Problem.damaged(g.name) }
        }
        let n = p.harmony.voicings.count
        guard p.harmony.voicings.allSatisfy({ $0.count == 12 && $0.allSatisfy { !$0.upper.isEmpty && $0.scale.count > 4 } }) else { throw Problem.damaged("chords") }
        for c in p.harmony.charts { guard c.chords.count == 4, c.chords.allSatisfy({ $0.count == 7 && $0.allSatisfy { (0..<n).contains($0) } }) else { throw Problem.damaged(c.name) } }
        guard !p.maps.isEmpty, !p.harmony.charts.isEmpty else { throw Problem.damaged("it is empty") }
        return p
    }

    private static var home: URL { Files.support.appendingPathComponent("private-pack.json") }
    static func stored() -> PrivatePack? { (try? Data(contentsOf: home)).flatMap { try? read($0) } }
    static func install(from url: URL) throws -> PrivatePack {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url), pack = try read(data)
        try data.write(to: home, options: .atomic)
        return pack
    }

    /// A tiny made-up pack so the automatic tests never need the real one.
    static func plain() -> PrivatePack {
        func groove(_ n: String, _ x: Float, _ y: Float, _ hits: [Int: [Int]]) -> Groove {
            var l = [Float](repeating: 0, count: 256)
            for (lane, steps) in hits { for s in steps { l[lane * 32 + s] = 100; l[lane * 32 + s + 16] = 100 } }
            return Groove(name: n, x: x, y: y, levels: l, velocities: [Float](repeating: 110, count: 256))
        }
        let grooves = [groove("Test four", 0.2, 0.2, [0: [0, 4, 8, 12], 1: [4, 12], 2: [2, 6, 10, 14]]),
                       groove("Test break", 0.8, 0.3, [0: [0, 10], 1: [4, 12], 2: [0, 2, 4, 6, 8, 10, 12, 14]]),
                       groove("Test low", 0.5, 0.8, [0: [0], 5: [6, 14], 3: [3, 11]])]
        let shapes: [(String, Int, [Int], [Int])] = [("m7", 0, [0, 3, 7, 10], [0, 2, 3, 5, 7, 9, 10]), ("maj7", 8, [0, 4, 7, 11], [0, 2, 4, 6, 7, 9, 11]),
                                                     ("m", 5, [0, 3, 7], [0, 2, 3, 5, 7, 9, 10]), ("7", 7, [0, 4, 7, 10], [0, 2, 4, 5, 7, 9, 10])]
        let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
        let voicings = shapes.map { s in (0..<12).map { k -> Voicing in
            let r = (s.1 + k) % 12
            return Voicing(name: names[r] + s.0, root: r, bass: 36 + r, upper: s.2.map { 52 + (r + $0 + 8) % 12 }.sorted(), scale: s.3.map { (r + $0) % 12 })
        } }
        let charts = [Chart(name: "Test one", chords: (0..<4).map { b in (0..<7).map { $0 == 3 ? b : (b + 1) % 4 } }),
                      Chart(name: "Test two", chords: (0..<4).map { b in (0..<7).map { $0 == 3 ? 3 - b : b } })]
        return PrivatePack(sledPack: 1, maps: [Map(name: "Test map", grooves: grooves)], harmony: Harmony(voicings: voicings, charts: charts))
    }
}

/// The progression a song uses: which chart, in which key, and where on its opening/ending map.
struct SongHarmony: Codable, Equatable {
    var chart: Int = 0
    var key: Int = 9
    var opening: Int = 3
    var ending: Int = 3
}

/// Files the app keeps.
enum Files {
    static var support: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static var songs: URL {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Songs")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static var current: URL { support.appendingPathComponent("current-song.json") }
    static func song(_ name: String) -> URL { songs.appendingPathComponent(name + ".sled") }
    static func songNames() -> [String] {
        let all = (try? FileManager.default.contentsOfDirectory(at: songs, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension == "sled" }.map { $0.deletingPathExtension().lastPathComponent }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    /// Keeps names safe to use as file names.
    static func tidy(_ s: String) -> String {
        String(s.map { "/\\:?%*|\"<>".contains($0) || $0.isNewline ? "-" : $0 }.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
    }
    static func wipeForTests() {
        try? FileManager.default.removeItem(at: current); try? FileManager.default.removeItem(at: songs)
        try? FileManager.default.removeItem(at: support.appendingPathComponent("private-pack.json"))
    }
}

/// What a saved song contains. Missing pieces fall back to defaults, so old songs keep opening.
struct SavedSong: Codable {
    struct Step: Codable {
        var i: Int
        var on: Bool
        var velocity: Float
        var locks: [Int: Float]?
        var notes: [Float]?
        var degree: Int?
        var mine: Bool?
    }
    struct Track: Codable {
        var name: String?
        var sound: String
        var values: [Float]
        var steps: [Step]
        var mute: Bool?
        var solo: Bool?
    }
    var version: Int = 1
    var name: String?
    var bpm: Int
    var length: Int
    var tracks: [Track]
    var harmony: SongHarmony?
}
