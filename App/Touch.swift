// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Direct finger tracking: reacts the moment a finger lands, and any number of these work at the same time.
struct Touch: UIViewRepresentable {
    enum Phase { case began, moved, ended, cancelled }
    let act: (Phase, CGPoint, CGSize) -> Void

    func makeUIView(context: Context) -> Surface { let v = Surface(); v.act = act; return v }
    func updateUIView(_ v: Surface, context: Context) { v.act = act }

    final class Surface: UIView {
        var act: ((Phase, CGPoint, CGSize) -> Void)?
        private weak var finger: UITouch?
        override init(frame: CGRect) { super.init(frame: frame); backgroundColor = .clear; isMultipleTouchEnabled = false; isAccessibilityElement = false }
        required init?(coder: NSCoder) { fatalError() }
        private func send(_ p: Phase, _ t: UITouch) { act?(p, t.location(in: self), bounds.size) }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { if finger == nil, let t = touches.first { finger = t; send(.began, t) } }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { if let t = finger, touches.contains(t) { send(.moved, t) } }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { if let t = finger, touches.contains(t) { finger = nil; send(.ended, t) } }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { if let t = finger, touches.contains(t) { finger = nil; send(.cancelled, t) } }
    }
}
