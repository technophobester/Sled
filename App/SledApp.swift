// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

@main struct SledApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}

struct ContentView: View {
    @StateObject private var audio = AudioEngine()
    var body: some View {
        VStack(spacing: 28) {
            Text("Sled").font(.largeTitle.bold())
            Text("\(audio.hits)").font(.system(size: 88, weight: .semibold).monospacedDigit())
                .accessibilityIdentifier("hits")
            Text(audio.status).accessibilityIdentifier("status")
            Button(audio.playing ? "Stop" : "Play") { audio.toggle() }
                .font(.title2.bold()).buttonStyle(.borderedProminent).controlSize(.large)
                .accessibilityIdentifier("play")
            Stepper("Tempo \(Int(audio.bpm))", value: $audio.bpm, in: 60...200, step: 1)
                .padding(.horizontal, 40)
        }.tint(.orange)
    }
}
