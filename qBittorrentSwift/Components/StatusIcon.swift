import SwiftUI

/// What a torrent's state looks like: `signs` or `circles`. Settings > Interface.
enum StatusIconStyle: String, CaseIterable, Identifiable {
    case signs, circles
    static let key = "statusIconStyle"
    static let animatesKey = "animatesStatusIcons"
    var id: Self { self }
    var label: String { self == .signs ? "Signs" : "Circles" }
}

/// The icon of a torrent's state. The signs for short jobs move: reading metadata, checking and moving.
struct StatusIcon: View {
    let state: TorrentState

    @AppStorage(StatusIconStyle.key) private var style = StatusIconStyle.signs
    @AppStorage(StatusIconStyle.animatesKey) private var animates = true
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        Group {
            if style == .circles {
                Image(systemName: state.symbol).foregroundStyle(RowTint(color: state.tint))
            } else if state.sign.moves, animates, !reducesMotion {
                MovingSign(sign: state.sign, color: prominence == .increased ? .white : state.tint)
            } else {
                Image(nsImage: state.sign.image).foregroundStyle(RowTint(color: state.tint))
            }
        }
        .frame(width: 16, height: 16)
        .accessibilityElement()
        .accessibilityLabel(state.displayName)
        .accessibilityAddTraits(.isImage)
    }
}

extension TorrentState {
    var sign: StatusSign {
        switch self {
        case .downloadingMetadata: .metadata
        case .downloading: .down
        case .stalledDownloading: .stalledDown
        case .uploading: .up
        case .stalledUploading: .stalledUp
        case .pausedDownload: .stopped
        case .queuedDownload, .queuedUpload: .waiting
        case .checking: .checking
        case .moving: .moving
        case .error: .error
        case .pausedUpload, .completed: .done
        }
    }
}

/// The signs, drawn in a square of 16 points with the origin at the top left.
enum StatusSign: CaseIterable {
    case down, up, stalledDown, stalledUp, waiting, stopped, done, checking, moving, metadata, error

    static let side: CGFloat = 16

    /// A piece of a sign, with its own tone and its own movement.
    struct Part {
        enum Style { case line(CGFloat, CGLineCap = .round), fill, hole(CGFloat) }
        /// Only jobs that are over soon move. Downloads and uploads go on for hours, and a list of them would never be still.
        enum Motion { case forward, turn, wave(delay: Double) }

        var path: CGPath
        var style = Style.line(2)
        var tone: CGFloat = 1
        var motion: Motion?
    }

    var moves: Bool { parts.contains { $0.motion != nil } }

    /// Two tones: arrows have a light tray under them, and what waits is on a light disc. Stopped, completed
    /// and the error are all full.
    var parts: [Part] {
        switch self {
        case .down: [Self.tray, Part(path: Self.lines([(8, 1.8), (8, 10.2)], [(4.3, 6.9), (8, 10.6), (11.7, 6.9)]))]
        case .up: [Self.tray, Part(path: Self.lines([(8, 10.6), (8, 2.4)], [(4.3, 5.7), (8, 2), (11.7, 5.7)]))]
        case .stalledDown: [Self.tray, Part(path: Self.lines([(8, 1.4), (8, 1.41)], [(8, 4.4), (8, 4.41)], [(4.3, 6.9), (8, 10.6), (11.7, 6.9)]))]
        case .stalledUp: [Self.tray, Part(path: Self.lines([(8, 11), (8, 11.01)], [(8, 8), (8, 8.01)], [(4.3, 5.7), (8, 2), (11.7, 5.7)]))]
        case .waiting: [Self.disc, Part(path: Self.lines([(8, 4.4), (8, 8.2), (10.5, 9.7)]), style: .line(1.8))]
        case .stopped:
            [Part(path: CGPath(roundedRect: CGRect(x: 3.4, y: 3.4, width: 9.2, height: 9.2), cornerWidth: 1.8, cornerHeight: 1.8, transform: nil), style: .fill)]
        case .done: [Part(path: Self.lines([(3, 8.7), (6.3, 12), (13, 4.6)]))]
        case .checking:
            [Part(path: Self.arc(from: -0.19, to: -2.49, head: [(3.3, 2), (3.3, 4.9), (6.2, 4.9)]), motion: .turn),
             Part(path: Self.arc(from: 2.95, to: 0.65, head: [(12.7, 14), (12.7, 11.1), (9.8, 11.1)]), tone: Self.light, motion: .turn)]
        case .moving:
            [Part(path: Self.lines([(2.4, 8), (10.4, 8)], [(7.2, 4.6), (10.6, 8), (7.2, 11.4)]), motion: .forward),
             Part(path: Self.lines([(13.5, 3.2), (13.5, 12.8)]), tone: Self.light)]
        case .metadata: Self.magnet
        case .error:
            [Part(path: Self.triangle, style: .fill), Part(path: Self.triangle, style: .line(1.4)),
             Part(path: Self.lines([(8, 6), (8, 9.8)], [(8, 12), (8, 12.1)]), style: .hole(1.7))]
        }
    }

    private static let light: CGFloat = 0.45
    private static var tray: Part { Part(path: lines([(2.8, 14.2), (13.2, 14.2)]), tone: light) }
    /// Lighter than a light line, because it is so much bigger.
    private static var disc: Part { Part(path: CGPath(ellipseIn: CGRect(x: 1, y: 1, width: 14, height: 14), transform: nil), style: .fill, tone: 0.32) }

    private static func lines(_ lines: [(CGFloat, CGFloat)]...) -> CGMutablePath {
        let path = CGMutablePath()
        for line in lines { path.addLines(between: line.map { CGPoint(x: $0.0, y: $0.1) }) }
        return path
    }

    private static func arc(from start: CGFloat, to end: CGFloat, head: [(CGFloat, CGFloat)]) -> CGPath {
        let path = lines(head)
        path.move(to: CGPoint(x: 8 + 5.4 * cos(start), y: 8 + 5.4 * sin(start)))
        path.addArc(center: CGPoint(x: 8, y: 8), radius: 5.4, startAngle: start, endAngle: end, clockwise: true)
        return path
    }

    private static var triangle: CGPath {
        let path = lines([(8, 1.8), (15, 14), (1, 14)])
        path.closeSubpath()
        return path
    }

    /// Drawn upright and then turned, so that the waves come to the poles, which are lighter.
    private static var magnet: [Part] {
        var turned = CGAffineTransform(translationX: 8, y: 8).rotated(by: .pi / 4).translatedBy(x: -8, y: -8)
        // Smaller and further back, to leave room for the waves.
        var back = turned.translatedBy(x: 1.6, y: 4).scaledBy(x: 0.8, y: 0.8)
        let body = CGMutablePath()
        body.move(to: CGPoint(x: 4.5, y: 5.2))
        body.addLine(to: CGPoint(x: 4.5, y: 9.5))
        body.addArc(center: CGPoint(x: 8, y: 9.5), radius: 3.5, startAngle: .pi, endAngle: 0, clockwise: true)
        body.addLine(to: CGPoint(x: 11.5, y: 5.2))
        let poles = lines([(4.5, 1.9), (4.5, 5.2)], [(11.5, 1.9), (11.5, 5.2)])
        func wave(_ start: CGPoint, _ top: CGPoint, _ end: CGPoint) -> CGPath {
            let path = CGMutablePath()
            path.move(to: start)
            path.addQuadCurve(to: end, control: top)
            return path.copy(using: &turned)!
        }
        return [
            Part(path: body.copy(using: &back)!, style: .line(2.8, .butt)),
            Part(path: poles.copy(using: &back)!, style: .line(2.8, .butt), tone: light),
            Part(path: wave(CGPoint(x: 4.2, y: 1.4), CGPoint(x: 8, y: -1.6), CGPoint(x: 11.8, y: 1.4)), style: .line(1.4), motion: .wave(delay: 0)),
            Part(path: wave(CGPoint(x: 6, y: 3.6), CGPoint(x: 8, y: 1.9), CGPoint(x: 10, y: 3.6)), style: .line(1.4), motion: .wave(delay: 0.3))
        ]
    }

    /// Without a colour of its own, so it takes the one it is given, like a system symbol.
    @MainActor var image: NSImage { Self.images[self]! }

    @MainActor private static let images = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.draw()) })

    private func draw() -> NSImage {
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: rect.width / Self.side, y: rect.height / Self.side)
            context.setLineJoin(.round)
            for part in parts {
                context.setAlpha(part.tone)
                context.addPath(part.path)
                switch part.style {
                case .fill: context.fillPath()
                case .line(let width, let cap):
                    context.setLineWidth(width)
                    context.setLineCap(cap)
                    context.strokePath()
                case .hole(let width):
                    context.setBlendMode(.clear)
                    context.setLineWidth(width)
                    context.setLineCap(.round)
                    context.strokePath()
                    context.setBlendMode(.normal)
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// A sign that moves. Core Animation does it outside the app, so it costs the app nothing.
private struct MovingSign: NSViewRepresentable {
    let sign: StatusSign
    let color: Color

    func makeNSView(context: Context) -> SignView { SignView() }
    func updateNSView(_ view: SignView, context: Context) { view.show(sign, NSColor(color)) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SignView, context: Context) -> CGSize? { CGSize(width: 14, height: 14) }

    final class SignView: NSView {
        private var layers: [(layer: CAShapeLayer, part: StatusSign.Part)] = []
        private var sign: StatusSign?
        private var color = NSColor.labelColor

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
        }

        required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(_ sign: StatusSign, _ color: NSColor) {
            if color != self.color { self.color = color; tint() }
            guard sign != self.sign else { return }
            self.sign = sign
            layers.forEach { $0.layer.removeFromSuperlayer() }
            layers = sign.parts.map { part in
                let shape = CAShapeLayer()
                shape.path = part.path
                shape.opacity = Float(part.tone)
                shape.lineJoin = .round
                if case .line(let width, let cap) = part.style {
                    shape.lineWidth = width
                    shape.lineCap = cap == .butt ? .butt : .round
                }
                shape.bounds = CGRect(x: 0, y: 0, width: StatusSign.side, height: StatusSign.side)
                // In the sign's own points, as are the moves below: the layer around it makes both smaller.
                shape.position = CGPoint(x: StatusSign.side / 2, y: StatusSign.side / 2)
                layer?.addSublayer(shape)
                return (shape, part)
            }
            tint()
            move()
            needsLayout = true
        }

        override func layout() {
            super.layout()
            withoutAnimation {
                let scale = bounds.width / StatusSign.side
                for (shape, _) in layers { shape.contentsScale = (window?.backingScaleFactor ?? 2) * 2 }
                layer?.sublayerTransform = CATransform3DMakeScale(scale, scale, 1)
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { move() }
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            tint()
        }

        private func tint() {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                withoutAnimation {
                    for (shape, part) in layers {
                        if case .fill = part.style { shape.fillColor = color.cgColor } else { shape.fillColor = nil; shape.strokeColor = color.cgColor }
                    }
                }
            }
        }

        private func withoutAnimation(_ change: () -> Void) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            change()
            CATransaction.commit()
        }

        private func move() {
            let now = CACurrentMediaTime()
            for (shape, part) in layers {
                shape.removeAllAnimations()
                var period = 2.0, delay = 0.0
                let animations: [CAAnimation]
                switch part.motion {
                case nil: continue
                case .forward: animations = slide
                case .turn: animations = [turn]
                case .wave(let later): animations = [wave]; period = 1.6; delay = later
                }
                for (index, animation) in animations.enumerated() {
                    animation.duration = period
                    animation.repeatCount = .infinity
                    animation.isRemovedOnCompletion = false
                    // The same moment for every row, so that they move together. One turn back, so that none has to wait for its start.
                    animation.beginTime = now - now.truncatingRemainder(dividingBy: period) - period + delay
                    animation.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 30)
                    shape.add(animation, forKey: "move \(index)")
                }
            }
        }

        /// Out to the wall, and in again from the other side.
        private var slide: [CAAnimation] {
            let place = CAKeyframeAnimation(keyPath: "transform.translation.x"), fade = CAKeyframeAnimation(keyPath: "opacity")
            place.values = [0, 3, -8, 0, 0]
            fade.values = [1, 0, 0, 1, 1]
            for part in [place, fade] {
                part.keyTimes = [0, 0.24, 0.241, 0.55, 1]
                part.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 4)
            }
            return [place, fade]
        }

        private var turn: CAAnimation {
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = 2 * CGFloat.pi
            return turn
        }

        private var wave: CAAnimation {
            let wave = CAKeyframeAnimation(keyPath: "opacity")
            wave.values = [0.15, 1, 0.15, 0.15]
            wave.keyTimes = [0, 0.3, 0.7, 1]
            wave.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 3)
            return wave
        }
    }
}

#Preview {
    Grid(horizontalSpacing: 14, verticalSpacing: 6) {
        ForEach(TorrentState.allCases) { state in
            GridRow {
                StatusIcon(state: state)
                Text(state.displayName).gridColumnAlignment(.leading)
            }
        }
    }
    .padding()
}
