// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import UniformTypeIdentifiers

/// Drum tracks get the groove map, bass, lead and chord get the progression.
struct Ideas: View {
    @EnvironmentObject var box: Groovebox
    @State private var choosing = false
    var body: some View {
        Group {
            if box.pack == nil {
                VStack(spacing: 14) {
                    Text("Your grooves and chords live in a private file.\nIt stays on this iPhone.").multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Button("Load my private file") { choosing = true }.font(.headline).buttonStyle(.borderedProminent).controlSize(.large).accessibilityIdentifier("loadPack")
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if (Groovebox.bass...Groovebox.chord).contains(box.selected) { ChordIdeas() } else { DrumIdeas() }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.json]) { box.loadPack($0) }
    }
}

struct DrumIdeas: View {
    @EnvironmentObject var box: Groovebox
    @State private var busyStart: Float?
    var body: some View {
        if let pack = box.pack {
            let m = pack.maps[min(box.map, pack.maps.count - 1)], hue = box.track.hue
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Menu { ForEach(pack.maps.indices, id: \.self) { i in Button(pack.maps[i].name) { box.map = i } } } label: {
                        Label(m.name, systemImage: "chevron.down").labelStyle(.titleAndIcon).lineLimit(1).minimumScaleFactor(0.7).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 40).background(Color(.secondarySystemBackground), in: Capsule()).foregroundStyle(Color.primary)
                    }.accessibilityIdentifier("maps")
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            hue.opacity(0.13); hue.opacity(0.34).frame(width: g.size.width * CGFloat(box.busy / 100))
                            HStack { Text("Busy"); Spacer(); Text("\(Int(box.busy))").monospacedDigit() }.font(.subheadline.weight(.semibold)).padding(.horizontal, 12)
                        }.overlay(Touch { phase, at, size in
                            if phase == .began { busyStart = box.busy - Float(at.x / size.width) * 100; box.remember() }
                            if phase == .moved, let b = busyStart { box.busy = min(100, max(0, b + Float(at.x / size.width) * 100)); if let p = box.mapSpot[box.map] { box.drums(at: p) } }
                        })
                    }.frame(width: 130, height: 40).clipShape(Capsule()).accessibilityElement().accessibilityLabel("Busy").accessibilityValue("\(Int(box.busy))")
                }
                GeometryReader { g in
                    let w = g.size.width, h = g.size.height, pad: CGFloat = 20, spot = box.mapSpot[box.map]
                    let place = { (x: CGFloat, y: CGFloat) in CGPoint(x: pad + x * (w - 2 * pad), y: pad + y * (h - 2 * pad)) }
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 18).fill(hue.opacity(0.13))
                        ForEach(m.grooves.indices, id: \.self) { i in
                            let v = m.grooves[i], near = spot.map { box.groove(near: $0)?.name == v.name } ?? false
                            Circle().fill(hue.opacity(near ? 0.9 : 0.4)).frame(width: near ? 14 : 10).position(place(CGFloat(v.x), CGFloat(v.y)))
                        }
                        if let p = spot { Circle().stroke(Color.primary, lineWidth: 3).frame(width: 34).position(place(p.x, p.y)) }
                        Text(spot.flatMap { box.groove(near: $0)?.name } ?? "Slide to find a beat").font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5).background(Color(.systemBackground).opacity(0.85), in: Capsule()).padding(8)
                    }
                    .overlay(Touch { phase, at, _ in
                        if phase == .began { box.remember() }
                        if phase != .cancelled { box.drums(at: CGPoint(x: min(1, max(0, (at.x - pad) / (w - 2 * pad))), y: min(1, max(0, (at.y - pad) / (h - 2 * pad))))) }
                    })
                }
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .accessibilityElement().accessibilityLabel("Groove map").accessibilityValue(box.mapSpot[box.map].flatMap { box.groove(near: $0)?.name } ?? "none").accessibilityIdentifier("grooveMap")
            }
        }
    }
}

let keyNames = ["C", "D♭", "D", "E♭", "E", "F", "G♭", "G", "A♭", "A", "B♭", "B"]

struct ChordIdeas: View {
    @EnvironmentObject var box: Groovebox
    @State private var picking = false
    var body: some View {
        if let pack = box.pack {
            let h = box.harmony ?? SongHarmony(), hue = box.track.hue
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Button { step(-1) } label: { Image(systemName: "chevron.left").frame(width: 40, height: 40) }.accessibilityLabel("Previous progression")
                    Button { picking = true } label: { Text(box.harmony == nil ? "Choose chords" : pack.harmony.charts[min(h.chart, pack.harmony.charts.count - 1)].name).frame(maxWidth: .infinity, minHeight: 40) }.accessibilityIdentifier("pickChords")
                    Button { step(1) } label: { Image(systemName: "chevron.right").frame(width: 40, height: 40) }.accessibilityLabel("Next progression").accessibilityIdentifier("nextChords")
                    Menu { ForEach(0..<12, id: \.self) { k in Button(keyNames[k]) { var n = h; n.key = k; box.setHarmony(n) } } } label: { Text("Key \(keyNames[h.key % 12])").frame(minWidth: 62, minHeight: 40) }.accessibilityIdentifier("key")
                    if box.harmony != nil { Button { box.setHarmony(nil) } label: { Image(systemName: "xmark").frame(width: 36, height: 40) }.accessibilityLabel("Remove chords") }
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary).background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                GeometryReader { g in
                    let w = g.size.width / 7, t = g.size.height / 7
                    ZStack(alignment: .topLeading) {
                        ForEach(0..<49, id: \.self) { i in
                            let x = i % 7, y = i / 7, on = box.harmony != nil && x == h.opening && y == h.ending, home = i == 24
                            RoundedRectangle(cornerRadius: 7).fill(hue.opacity(on ? 1 : home ? 0.38 : 0.13)).padding(1.5).frame(width: w, height: t).offset(x: CGFloat(x) * w, y: CGFloat(y) * t)
                        }
                    }
                    .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                    .overlay(Touch { phase, at, size in
                        guard phase != .cancelled else { return }
                        var n = h; n.opening = min(6, max(0, Int(at.x / size.width * 7))); n.ending = min(6, max(0, Int(at.y / size.height * 7)))
                        if phase == .began { box.remember() }
                        if n != box.harmony { box.setHarmony(n, newGesture: false) }
                    })
                }
                .accessibilityElement().accessibilityLabel("Chord map").accessibilityValue((0..<4).compactMap { box.chord(bar: $0)?.name }.joined(separator: " ")).accessibilityIdentifier("chordMap")
                Text("Across changes bars 1–2, down changes bars 3–4").font(.footnote).foregroundStyle(.secondary)
            }
            .sheet(isPresented: $picking) { ChartList() }
        }
    }
    func step(_ by: Int) {
        guard let n = box.pack?.harmony.charts.count else { return }
        var h = box.harmony ?? SongHarmony(chart: by > 0 ? -1 : 0)
        h.chart = (h.chart + by + n) % n; box.setHarmony(h)
    }
}

struct ChartList: View {
    @EnvironmentObject var box: Groovebox
    @Environment(\.dismiss) private var dismiss
    @State private var find = ""
    var body: some View {
        let h = box.harmony ?? SongHarmony()
        NavigationStack {
            List {
                if let p = box.pack?.harmony {
                    let words = find.lowercased().split(separator: " ")
                    let rows: [(Int, String, String)] = p.charts.enumerated().compactMap { i, c in
                        let names = c.chords.map { p.voicings[$0[3]][h.key].name }.joined(separator: "  ")
                        let hay = " " + (c.name + " " + names).lowercased() + " "
                        return words.allSatisfy { hay.contains(" " + $0) } ? (i, c.name, names) : nil
                    }
                    ForEach(rows, id: \.0) { r in
                        Button { var n = h; n.chart = r.0; n.opening = 3; n.ending = 3; box.setHarmony(n); dismiss() } label: {
                            VStack(alignment: .leading, spacing: 2) { Text(r.2).font(.body.weight(.semibold)); Text(r.1).font(.footnote).foregroundStyle(.secondary) }
                        }.foregroundStyle(Color.primary).accessibilityIdentifier("chart\(r.0)")
                    }
                }
            }
            .searchable(text: $find, prompt: "Chords, like Am9 Fmaj7")
            .navigationTitle("Progressions").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
    }
}

struct DegreeBar: View {
    @EnvironmentObject var box: Groovebox
    let step: Int
    @State private var start: (Int, CGFloat)?
    var body: some View {
        let d = box.track.steps[step].degree, name = box.sounding(box.selected, step: step).first.map(noteName) ?? ""
        GeometryReader { g in
            ZStack(alignment: .leading) {
                box.track.hue.opacity(0.13); box.track.hue.opacity(0.6).frame(width: g.size.width * CGFloat(d + 7) / 21)
                HStack { Text("Note in the chord's scale"); Spacer(); Text(name) }.font(.system(size: 14, weight: .semibold)).padding(.horizontal, 10)
            }.overlay(Touch { phase, at, size in
                if phase == .began { start = (d, at.x); box.remember() }
                if phase == .moved, let (from, x) = start { let n = min(14, max(-7, from + Int(((at.x - x) / size.width * 21).rounded()))); if n != box.track.steps[step].degree { box.setDegree(n) } }
                if phase == .ended { box.hear() }
            })
        }.frame(minHeight: 28, maxHeight: 54).clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement().accessibilityLabel("Note in the chord's scale").accessibilityValue(name).accessibilityIdentifier("degree")
    }
}

struct SongsSheet: View {
    @EnvironmentObject var box: Groovebox
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var choosing = false
    @State private var doomed: String?
    var body: some View {
        let names = Files.songNames()
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Song name", text: $name).accessibilityIdentifier("songName").submitLabel(.done)
                        Button("Save") { box.save(as: name) }.buttonStyle(.borderedProminent).disabled(Files.tidy(name).isEmpty).accessibilityIdentifier("saveSong")
                    }
                    Button("New song") { box.newSong(); name = ""; dismiss() }.accessibilityIdentifier("newSong")
                } header: { Text(box.songName.map { "Now: \($0)" } ?? "Not named yet") } footer: { Text("Changes are kept automatically. A name keeps this song when you start another.") }
                if !names.isEmpty {
                    Section("Songs") {
                        ForEach(names, id: \.self) { n in
                            Button { box.open(n); dismiss() } label: { HStack { Text(n); Spacer(); if n == box.songName { Image(systemName: "checkmark") } } }
                                .foregroundStyle(Color.primary).accessibilityIdentifier("song-\(n)")
                                .swipeActions { Button("Delete") { doomed = n }.tint(.red) }
                        }
                    }
                }
                Section {
                    Button(box.pack == nil ? "Load my private file" : "Replace my private file") { choosing = true }
                } header: { Text("Grooves and chords") } footer: { Text(box.pack.map { "\($0.maps.reduce(0) { $0 + $1.grooves.count }) grooves and \($0.harmony.charts.count) progressions, only on this iPhone." } ?? "None loaded.") }
            }
            .navigationTitle("Songs").navigationBarTitleDisplayMode(.inline).toolbar { Button("Done") { dismiss() }.accessibilityIdentifier("closeSongs") }
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.json]) { r in dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { box.loadPack(r) } }
            .confirmationDialog("Delete “\(doomed ?? "")”? This cannot be undone.", isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }), titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if let d = doomed { box.delete(d) } }
            }
            .onAppear { name = box.songName ?? "" }
        }
    }
}
