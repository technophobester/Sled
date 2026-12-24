// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Positions of everything a track has. Matches `SledParam` in Core/sled.h.
enum P {
    static let engine = 14, note = 15, level = 16, pan = 17, gate = 18, attack = 19, fade = 20
    static let filter = 21, cutoff = 22, resonance = 23, trim = 24, count = 25
}

struct Sound: Codable, Identifiable, Hashable {
    var name: String, family: String, engine: Int, controls: [Float], note: Float
    var gate: Float, attack: Float, fade: Float, trim: Float
    var id: String { name }

    static let all: [Sound] = {
        guard let url = Bundle.main.url(forResource: "Starter", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([Sound].self, from: data) else { return [] }
        return list
    }()
    static let families = ["Kick", "Snare", "Clap", "Hat", "Cymbal", "Tom", "Bass", "Lead", "Chord"]
    static func named(_ n: String) -> Sound { all.first { $0.name == n } ?? all[0] }
}

/// Each engine keeps its own controls and gets a layout that suits it.
struct Surface: Identifiable {
    enum Kind { case pad(Int, Int), slider(Int) }
    let id = UUID()
    let kind: Kind
}
struct SurfacePage: Identifiable { let id: String; let items: [Surface.Kind] }

enum Engine {
    static let plaits = ["Filtered wave", "Phase bend", "", "", "", "Wave terrain", "String machine", "Chip", "Twin wave",
                         "Folded wave", "Two-tone FM", "Grains", "Harmonics", "Wavetable", "Chords", "Speech", "Swarm",
                         "Filtered noise", "Particles", "String", "Struck object", "Deep kick", "Snare", "Hi-hat"]
    static let braids = ["Soft saw", "Morphing wave", "Saw to square", "Sine to triangle", "Buzz", "Square and sub", "Saw and sub",
                         "Square sync", "Saw sync", "Triple saw", "Triple square", "Triple triangle", "Triple sine", "Triple ring",
                         "Saw swarm", "Saw comb", "Toy", "Low-pass voice", "Peak voice", "Band voice", "High voice", "Pulsed voice",
                         "Vowel", "Choir vowel", "Drawbars", "FM", "Feedback FM", "Wild FM", "Plucked", "Bowed", "Blown", "Flute",
                         "Bell", "Struck drum", "Round kick", "Cymbal", "Snappy snare", "Wavetables", "Wave map", "Wave line",
                         "Wave chord", "Tuned noise", "Twin noise", "Clocked noise", "Cloud", "Dust", "Data"]
    static let rings = ["Struck object", "Sympathetic strings", "Bent string", "FM strike", "Tuned strings", "String in a room"]
    static let peaks = ["Punch kick", "Tight snare", "FM drum", "FM snare", "Metal hat"]

    static func name(_ e: Int) -> String {
        let m = e % 100
        switch e / 100 {
        case 0: return plaits[min(m, 23)]
        case 1: return braids[min(m, braids.count - 1)]
        case 2: return rings[min(m, 5)]
        case 3: return "Bow, blow, strike"
        case 4: return peaks[min(m, 4)]
        default: return "Hand clap"
        }
    }
    static func controls(_ e: Int) -> [String] {
        switch e / 100 {
        case 0: return ["Harmonics", "Timbre", "Morph", "Decay", "Color"]
        case 1: return ["Timbre", "Color"]
        case 2: return ["Structure", "Brightness", "Damping", "Position"]
        case 3: return ["Contour", "Bow", "Blow", "Strike", "Flow", "Mallet", "Bow timbre", "Blow timbre", "Strike timbre",
                        "Geometry", "Brightness", "Damping", "Position", "Space"]
        case 4:
            switch e % 100 {
            case 0: return ["Pitch", "Punch", "Tone", "Decay"]
            case 1: return ["Pitch", "Tone", "Snap", "Decay"]
            case 4: return []
            default: return ["Pitch", "FM", "Decay", "Noise"]
            }
        default: return ["Spread", "Tone", "Decay", "Body"]
        }
    }
    static func pages(_ e: Int) -> [SurfacePage] {
        switch e / 100 {
        case 0: return [SurfacePage(id: "", items: [.pad(1, 2), .slider(0), .slider(3), .slider(4)])]
        case 1: return [SurfacePage(id: "", items: [.pad(0, 1)])]
        case 2: return [SurfacePage(id: "", items: [.pad(0, 1), .pad(2, 3)])]
        case 3: return [SurfacePage(id: "Hit", items: [.slider(1), .slider(2), .slider(3), .slider(6), .slider(7), .slider(8), .slider(0), .slider(4), .slider(5)]),
                        SurfacePage(id: "Object", items: [.pad(9, 10), .pad(11, 12), .slider(13)])]
        case 4: return e == 404 ? [SurfacePage(id: "", items: [])] : [SurfacePage(id: "", items: [.pad(0, 1), .pad(2, 3)])]
        default: return [SurfacePage(id: "", items: [.pad(0, 1), .pad(2, 3)])]
        }
    }
    static let filters = ["Off", "Ladder", "Diode", "Smooth", "Biting", "High-pass", "Band-pass"]
}
