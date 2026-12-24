// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

@main struct SledApp: App {
    @StateObject private var box = Groovebox()
    var body: some Scene { WindowGroup { MainScreen().environmentObject(box) } }
}

struct MainScreen: View {
    @EnvironmentObject var box: Groovebox
    var body: some View {
        VStack(spacing: 8) {
            Header()
            TrackGrid()
            TargetBar()
            Controls().frame(maxHeight: .infinity)
            BarRow()
            StepGrid()
        }
        .padding(.horizontal, 12).padding(.bottom, 4)
        .background(Color(.systemBackground))
        .tint(box.track.hue)
        .dynamicTypeSize(.large)
        .alert(box.message ?? "", isPresented: Binding(get: { box.message != nil }, set: { if !$0 { box.message = nil } })) { Button("OK") {} }
    }
}

struct Header: View {
    @EnvironmentObject var box: Groovebox
    @State private var songs = false
    var body: some View {
        HStack(spacing: 10) {
            Button { box.togglePlay() } label: {
                Image(systemName: box.playing ? "stop.fill" : "play.fill").font(.title3).frame(width: 60, height: 44)
                    .foregroundStyle(Color(.systemBackground)).background(Color.primary, in: Capsule())
            }.accessibilityLabel(box.playing ? "Stop" : "Play").accessibilityIdentifier("play")
            HStack(spacing: 0) {
                Button { box.tempo(-1) } label: { Image(systemName: "minus").frame(width: 40, height: 44) }.accessibilityLabel("Slower")
                Text("\(box.bpm)").font(.title3.weight(.semibold).monospacedDigit()).frame(width: 46).accessibilityIdentifier("tempo")
                Button { box.tempo(1) } label: { Image(systemName: "plus").frame(width: 40, height: 44) }.accessibilityLabel("Faster")
            }.buttonRepeatBehavior(.enabled).background(Color(.secondarySystemBackground), in: Capsule())
            Spacer(minLength: 0)
            Button("Undo") { box.undo() }.opacity(box.canUndo ? 1 : 0.4).disabled(!box.canUndo).frame(height: 44).padding(.horizontal, 16)
                .background(Color(.secondarySystemBackground), in: Capsule()).accessibilityIdentifier("undo")
            Button { songs = true } label: { Image(systemName: "folder").frame(width: 48, height: 44).background(Color(.secondarySystemBackground), in: Capsule()) }
                .accessibilityLabel("Songs").accessibilityIdentifier("songs")
        }.sheet(isPresented: $songs) { SongsSheet() }
        .font(.body.weight(.semibold)).foregroundStyle(.primary)
    }
}

struct TrackGrid: View {
    @EnvironmentObject var box: Groovebox
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
            ForEach(0..<12, id: \.self) { i in
                let t = box.tracks[i], on = box.selected == i, quiet = box.isSilenced(i)
                Button { box.selected = i; box.hear() } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(t.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                        HStack(spacing: 1.5) {
                            ForEach(0..<16, id: \.self) { s in
                                Capsule().fill(on ? Color.white : t.hue).opacity(t.steps[box.page * 16 + s].on ? 1 : 0.22).frame(height: 5)
                            }
                        }
                    }
                    .padding(.horizontal, 7).frame(maxWidth: .infinity, minHeight: 46)
                    .foregroundStyle(on ? .white : .primary)
                    .background(on ? t.hue : t.hue.opacity(0.13 + 0.35 * Double(box.glow[i])), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .topTrailing) {
                        if t.mute || t.solo {
                            Text(t.mute ? "M" : "S").font(.system(size: 11, weight: .bold)).padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Color.primary, in: Capsule()).foregroundStyle(Color(.systemBackground)).offset(x: 3, y: -4)
                        }
                    }
                    .opacity(quiet ? 0.45 : 1)
                }
                .accessibilityLabel(t.name + (t.mute ? ", muted" : "") + (t.solo ? ", solo" : "")).accessibilityIdentifier("track\(i)")
            }
        }
    }
}

struct TargetBar: View {
    @EnvironmentObject var box: Groovebox
    var body: some View {
        HStack(spacing: 6) {
            Text(box.target).font(.title3.weight(.bold)).foregroundStyle(box.track.hue).lineLimit(1).minimumScaleFactor(0.7).accessibilityIdentifier("target")
            Spacer(minLength: 4)
            if box.pins.isEmpty {
                chip("Mute", box.track.mute) { box.mute(box.selected) }.accessibilityIdentifier("mute")
                chip("Solo", box.track.solo) { box.solo(box.selected) }.accessibilityIdentifier("solo")
            } else {
                chip("Clear", false) { box.clearLocks() }.accessibilityIdentifier("clear")
                chip("Done", true) { box.pins = [] }.accessibilityIdentifier("done")
            }
        }.frame(height: 44)
        if let p = box.problem { Text(p).font(.footnote).foregroundStyle(.red) }
    }
    func chip(_ s: String, _ on: Bool, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            Text(s).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 38)
                .background(on ? box.track.hue : Color(.secondarySystemBackground), in: Capsule()).foregroundStyle(on ? .white : .primary)
        }.accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Controls: View {
    @EnvironmentObject var box: Groovebox
    @State private var tab = 1
    @State private var view = 0
    var body: some View {
        let e = Int(box.value(P.engine)), pages = Engine.pages(e), names = Engine.controls(e)
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(Array(["Ideas", "Sound", "Filter", "Track"].enumerated()), id: \.offset) { i, n in
                    Button { tab = i } label: {
                        Text(n).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 36)
                            .background(tab == i ? box.track.hue.opacity(0.2) : .clear, in: Capsule()).foregroundStyle(tab == i ? box.track.hue : .secondary)
                    }.accessibilityIdentifier("tab\(n)")
                }
            }
            if tab == 0 {
                Ideas()
            } else if tab == 1 {
                HStack(spacing: 6) {
                    Button { box.browse(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel("Previous sound")
                    Menu {
                        ForEach(Sound.families, id: \.self) { f in
                            Menu(f) { ForEach(Sound.all.filter { $0.family == f }) { s in Button("\(s.name)  \(Engine.name(s.engine))") { box.use(s) } } }
                        }
                    } label: {
                        VStack(spacing: 0) {
                            Text(box.currentSound.name).font(.headline).foregroundStyle(Color.primary)
                            Text(Engine.name(e)).font(.footnote).foregroundStyle(Color(.secondaryLabel))
                        }.frame(maxWidth: .infinity, minHeight: 44)
                    }.accessibilityIdentifier("sound")
                    Button { box.browse(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.accessibilityLabel("Next sound").accessibilityIdentifier("next")
                }.font(.body.weight(.bold)).background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                if pages.count > 1 {
                    Picker("", selection: $view) { ForEach(pages.indices, id: \.self) { Text(pages[$0].id).tag($0) } }.pickerStyle(.segmented)
                }
                SurfaceView(items: pages[min(view, pages.count - 1)].items, names: names)
            } else if tab == 2 {
                let f = Int(box.value(P.filter))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(Engine.filters.indices, id: \.self) { i in
                        Button { box.remember(); box.set([P.filter: Float(i)]); box.hear() } label: {
                            Text(Engine.filters[i]).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 40)
                                .background(i == f ? box.track.hue : Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(i == f ? .white : .primary)
                        }.accessibilityIdentifier("filter\(i)")
                    }
                }
                Pad(x: P.cutoff, y: P.resonance, nx: "Cutoff", ny: "Resonance").opacity(f == 0 ? 0.35 : 1).allowsHitTesting(f != 0)
            } else {
                VStack(spacing: 6) {
                    if (box.selected == Groovebox.bass || box.selected == Groovebox.lead), let s = box.pins.min() { DegreeBar(step: s) }
                    Bar(p: P.note, name: "Pitch", range: 12...108, step: 1) { noteName($0) }
                    Bar(p: P.level, name: "Level", range: 0...1) { "\(Int($0 * 100))" }
                    Bar(p: P.pan, name: "Pan", range: -1...1) { abs($0) < 0.02 ? "Center" : ($0 < 0 ? "L" : "R") + "\(Int(abs($0) * 100))" }
                    Bar(p: P.gate, name: "Hold", range: 0...16) { $0 < 0.05 ? "Struck" : String(format: "%.1f steps", $0) }
                    if e / 100 == 1 { Bar(p: P.fade, name: "Fade", range: 0...3) { String(format: "%.2f s", $0) } }
                }
            }
        }
    }
}
func noteName(_ v: Float) -> String {
    let n = Int(v.rounded()); return ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"][((n % 12) + 12) % 12] + "\(n / 12 - 1)"
}

/// Lays out one engine's own controls.
struct SurfaceView: View {
    let items: [Surface.Kind], names: [String]
    var body: some View {
        let pads = items.compactMap { k -> (Int, Int)? in if case .pad(let a, let b) = k { return (a, b) }; return nil }
        let bars = items.compactMap { k -> Int? in if case .slider(let a) = k { return a }; return nil }
        VStack(spacing: 8) {
            if !pads.isEmpty { HStack(spacing: 8) { ForEach(pads, id: \.0) { a, b in Pad(x: a, y: b, nx: names[a], ny: names[b]) } } }
            if !bars.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: min(3, bars.count)), spacing: 6) {
                    ForEach(bars, id: \.self) { Bar(p: $0, name: names[$0], range: 0...1) { "\(Int($0 * 100))" } }
                }
            }
            if items.isEmpty { Text("This one has no controls of its own.\nShape it with Filter and Track.").multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxHeight: .infinity) }
        }
    }
}

/// One finger, two controls.
struct Pad: View {
    @EnvironmentObject var box: Groovebox
    let x: Int, y: Int, nx: String, ny: String
    @State private var active = false
    var body: some View {
        GeometryReader { g in
            let vx = CGFloat(box.value(x)), vy = CGFloat(box.value(y)), w = g.size.width, h = g.size.height, r: CGFloat = 17
            let at = CGPoint(x: r + vx * (w - 2 * r), y: h - r - vy * (h - 2 * r))
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 18).fill(box.track.hue.opacity(0.13))
                Path { p in p.move(to: CGPoint(x: at.x, y: 0)); p.addLine(to: CGPoint(x: at.x, y: h)); p.move(to: CGPoint(x: 0, y: at.y)); p.addLine(to: CGPoint(x: w, y: at.y)) }
                    .stroke(box.track.hue.opacity(0.35), lineWidth: 1.5)
                VStack(alignment: .leading, spacing: 1) {
                    Text("↑ \(ny) \(Int(vy * 100))"); Text("→ \(nx) \(Int(vx * 100))")
                }.font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(10)
                Circle().fill(box.track.hue).frame(width: active ? 42 : 34, height: active ? 42 : 34)
                    .overlay(Circle().stroke(.white, lineWidth: box.isLocked(x) || box.isLocked(y) ? 4 : 0)).position(at)
            }
            .overlay(Touch { phase, at, size in
                if phase == .began { active = true; box.remember() }
                if phase != .cancelled {
                    box.set([x: Float(min(1, max(0, (at.x - r) / (size.width - 2 * r)))), y: Float(min(1, max(0, (size.height - r - at.y) / (size.height - 2 * r))))])
                }
                if phase == .ended || phase == .cancelled { active = false; box.hear() }
            })
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement().accessibilityLabel("\(nx) and \(ny)").accessibilityValue("\(Int(box.value(x) * 100)), \(Int(box.value(y) * 100))").accessibilityIdentifier("pad\(x)")
    }
}

/// A wide slider: drag anywhere on it. Moves from where it is, so a touch never makes it jump.
struct Bar: View {
    @EnvironmentObject var box: Groovebox
    let p: Int, name: String, range: ClosedRange<Float>
    var step: Float = 0
    let say: (Float) -> String
    @State private var start: (Float, CGFloat)?
    @State private var moved = false
    var body: some View {
        GeometryReader { g in
            let v = box.value(p), span = range.upperBound - range.lowerBound, f = CGFloat((v - range.lowerBound) / span)
            ZStack(alignment: .leading) {
                box.track.hue.opacity(0.13)
                box.track.hue.opacity(box.isLocked(p) ? 0.6 : 0.34).frame(width: g.size.width * min(1, max(0, f)))
                HStack(spacing: 4) { Text(name).lineLimit(1).minimumScaleFactor(0.65); Spacer(minLength: 2); Text(say(v)).monospacedDigit().lineLimit(1) }
                    .font(.system(size: 14, weight: .semibold)).padding(.horizontal, 10)
            }
            .overlay(Touch { phase, at, size in
                switch phase {
                case .began: start = (box.value(p), at.x); moved = false
                case .moved:
                    guard let (from, x) = start, moved || abs(at.x - x) > 3 else { return }
                    if !moved { moved = true; box.remember() }
                    var n = min(range.upperBound, max(range.lowerBound, from + Float((at.x - x) / size.width) * span))
                    if step > 0 { n = (n / step).rounded() * step }
                    if n != box.value(p) { box.set([p: n]) }
                default: start = nil; if moved { box.hear() }
                }
            })
        }
        .frame(minHeight: 28, maxHeight: 54).clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement().accessibilityLabel(name).accessibilityValue(say(box.value(p))).accessibilityIdentifier("bar\(p)")
        .accessibilityAdjustableAction { d in
            box.remember(); let k = step > 0 ? step : (range.upperBound - range.lowerBound) / 20
            box.set([p: min(range.upperBound, max(range.lowerBound, box.value(p) + (d == .increment ? k : -k)))])
        }
    }
}

struct BarRow: View {
    @EnvironmentObject var box: Groovebox
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<(box.length / 16), id: \.self) { i in
                Button { box.page = i; box.pins = [] } label: {
                    Text(box.chord(bar: i)?.name ?? "Bar \(i + 1)").font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 34)
                        .background(i == box.page ? box.track.hue.opacity(0.22) : Color(.secondarySystemBackground), in: Capsule())
                        .overlay(Capsule().stroke(box.track.hue, lineWidth: box.playhead >= 0 && box.playhead / 16 == i ? 2 : 0))
                }.accessibilityIdentifier("bar-page\(i)")
            }
            Menu { ForEach([16, 32, 64], id: \.self) { n in Button("\(n / 16) \(n == 16 ? "bar" : "bars")") { box.setLength(n) } } } label: {
                Text("Length").font(.system(size: 14, weight: .semibold)).padding(.horizontal, 12).frame(minHeight: 34).background(Color(.secondarySystemBackground), in: Capsule())
            }.accessibilityIdentifier("length")
        }.foregroundStyle(.primary)
    }
}

struct StepGrid: View {
    @EnvironmentObject var box: Groovebox
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 4), spacing: 7) {
            ForEach(0..<16, id: \.self) { StepButton(step: box.page * 16 + $0) }
        }
    }
}

/// Tap: on or off. Hold: change only this step, with the other hand or after letting go.
struct StepButton: View {
    @EnvironmentObject var box: Groovebox
    let step: Int
    @State private var pressed = false
    @State private var heldLong = false
    @State private var waiting: Task<Void, Never>?
    var body: some View {
        let s = box.track.steps[step], pinned = box.pins.contains(step), now = box.playhead == step, hue = box.track.hue
        RoundedRectangle(cornerRadius: 14)
            .fill(s.on ? hue.opacity(0.45 + 0.55 * Double(s.velocity)) : hue.opacity(step % 16 / 4 % 2 == 0 ? 0.16 : 0.09))
            .overlay(alignment: .bottomTrailing) { if !s.locks.isEmpty { Circle().fill(s.on ? .white : hue).frame(width: 9, height: 9).padding(8) } }
            .overlay(alignment: .topLeading) { Text("\(step % 16 + 1)").font(.system(size: 13, weight: .semibold)).foregroundStyle(s.on ? .white : .secondary).padding(8) }
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary, lineWidth: pinned ? 4 : now ? 2.5 : 0))
            .scaleEffect(pressed ? 0.95 : 1).frame(height: 50)
            .overlay(Touch { phase, _, _ in
                switch phase {
                case .began:
                    pressed = true; heldLong = false
                    waiting = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(280))
                        guard !Task.isCancelled else { return }
                        heldLong = true; box.wroteWhileHeld = false
                        if box.pins.contains(step) { box.pins.remove(step) } else { box.pins.insert(step) }
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                case .moved: break
                case .ended:
                    waiting?.cancel(); pressed = false
                    if !heldLong { box.toggle(step: step) } else if box.wroteWhileHeld { box.pins.remove(step) }
                case .cancelled: waiting?.cancel(); pressed = false
                }
            })
            .accessibilityElement().accessibilityLabel("Step \(step + 1)").accessibilityValue(s.on ? "on" : "off").accessibilityAddTraits(.isButton)
            .accessibilityAction { box.toggle(step: step) }.accessibilityIdentifier("step\(step)")
    }
}
