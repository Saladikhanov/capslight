import SwiftUI

struct Mascot: View {
    let state: State
    var frozenAt: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let aspect = 16.0 / 13.0

    var body: some View {
        if let time = frozenAt ?? (reduceMotion ? 0.3 : nil) {
            Canvas { Self.draw($0, $1, state, time) }
        } else {
            MovingMascot(state: state)
        }
    }

    private static func draw(_ context: GraphicsContext, _ size: CGSize, _ state: State, _ time: Double) {
        let cell = min(size.width / 16, size.height / 13)
        func fill(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: Color) {
            context.fill(Path(CGRect(x: x * cell, y: y * cell, width: w * cell, height: h * cell)),
                         with: .color(color), style: FillStyle(antialiased: false))
        }
        let skin = Color(red: 0.85, green: 0.47, blue: 0.34)
        let ink = Color(red: 0.12, green: 0.08, blue: 0.07)
        let step = Int(time * 6)

        let hop: Double = switch state {
        case .working: step % 2 == 0 ? 0 : 0.5
        case .asking: max(0, sin(time * 9)) * 1.6
        case .done: abs(sin(time * 5)) * 2.6
        }
        let top = 4 - hop

        fill(3, top, 10, 6, skin)

        switch state {
        case .working:
            fill(1, top + (step % 2 == 0 ? 2 : 2.5), 2, 2, skin)
            fill(13, top + (step % 2 == 0 ? 2.5 : 2), 2, 2, skin)
        case .asking:
            fill(1, top + 3, 2, 2, skin)
            fill(13, top + (Int(time * 5) % 2 == 0 ? -1 : 0.5), 2, 2.5, skin)
        case .done:
            fill(1, top - 0.5, 2, 2.5, skin)
            fill(13, top - 0.5, 2, 2.5, skin)
        }

        for (index, x) in [4.0, 6, 9, 11].enumerated() {
            let lifted = state == .working && (index + step) % 2 == 0
            fill(x, top + 6, 1, lifted ? 1 : 2, skin)
        }

        if state == .done {
            for x in [4.5, 9.5] {
                fill(x, top + 2.5, 0.7, 0.9, ink)
                fill(x + 0.65, top + 1.8, 0.7, 0.9, ink)
                fill(x + 1.3, top + 2.5, 0.7, 0.9, ink)
            }
        } else {
            let blinking = time.truncatingRemainder(dividingBy: 3.2) < 0.14
            let look = state == .working ? [0, 0, 0.5, 0.5, 0, -0.5][Int(time * 0.9) % 6] : 0
            for x in [5.0, 10] {
                fill(x + look, top + (blinking ? 2.6 : 1.7), 1, blinking ? 0.5 : 2, ink)
            }
        }

        if state == .done {
            let spots: [(Double, Double, Color)] = [(0.5, 2, .yellow), (14.6, 1.2, .white), (7.5, 0, .yellow)]
            for (index, spot) in spots.enumerated() where (Int(time * 5) + index) % 3 != 0 {
                fill(spot.0, spot.1, 0.8, 0.8, spot.2)
            }
        }
    }
}

private struct MovingMascot: NSViewRepresentable {
    let state: State

    func makeNSView(context: Context) -> FramesView { FramesView() }
    func updateNSView(_ view: FramesView, context: Context) { view.play(state) }

    final class FramesView: NSView {
        private var playing: State?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layerContentsRedrawPolicy = .never
            layer?.contentsGravity = .resizeAspect
            layer?.magnificationFilter = .nearest
        }
        required init?(coder: NSCoder) { fatalError() }

        func play(_ state: State) {
            guard state != playing, let layer else { return }
            playing = state
            let frames = Self.frames(state)
            let animation = CAKeyframeAnimation(keyPath: "contents")
            animation.values = frames
            animation.calculationMode = .discrete
            animation.duration = Double(frames.count) / Self.rate
            animation.repeatCount = .infinity
            animation.isRemovedOnCompletion = false
            layer.contents = frames.first
            layer.add(animation, forKey: "frames")
        }

        private static let rate = 12.0
        private static var drawn: [State: [CGImage]] = [:]

        private static func frames(_ state: State) -> [CGImage] {
            if let ready = drawn[state] { return ready }
            let seconds = state == .working ? 6.0 : 3.2
            let frames = (0..<Int(seconds * rate)).compactMap { index -> CGImage? in
                let picture = Mascot(state: state, frozenAt: Double(index) / rate).frame(width: 64, height: 52)
                let renderer = ImageRenderer(content: picture)
                renderer.scale = 2
                return renderer.cgImage
            }
            drawn[state] = frames
            return frames
        }
    }
}
