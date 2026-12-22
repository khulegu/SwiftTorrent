import SwiftUI

/// What a torrent's state looks like: `signs` or `circles`. Settings > Behavior.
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

    var body: some View {
        Group {
            if style == .circles {
                Image(systemName: state.symbol).foregroundStyle(RowTint(color: state.tint))
            } else if state.sign.motion != nil, animates, !reducesMotion {
                MovingSign(sign: state.sign, color: state.tint)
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

    enum Motion { case forward, turn, pulse }

    /// Only jobs that are over soon move. Downloads and uploads go on for hours, and a list of them would never be still.
    var motion: Motion? {
        switch self {
        case .moving: .forward
        case .checking: .turn
        case .metadata: .pulse
        default: nil
        }
    }

    static let side: CGFloat = 16
    static let lineWidth: CGFloat = 2

    /// The lines that move.
    var lines: CGPath {
        let path = CGMutablePath()
        func line(_ points: (CGFloat, CGFloat)...) { path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) }) }
        func dot(_ y: CGFloat) { line((8, y), (8, y + 0.01)) }
        let middle = CGPoint(x: 8, y: 8)
        switch self {
        case .down:
            line((8, 2.6), (8, 12.8)); line((3.8, 8.8), (8, 13), (12.2, 8.8))
        case .up:
            line((8, 13.4), (8, 3.2)); line((3.8, 7.2), (8, 3), (12.2, 7.2))
        case .stalledDown:
            dot(2.6); dot(5.7); line((8, 8.8), (8, 12.6)); line((3.8, 8.8), (8, 13), (12.2, 8.8))
        case .stalledUp:
            dot(13.4); dot(10.3); line((8, 7.2), (8, 3.4)); line((3.8, 7.2), (8, 3), (12.2, 7.2))
        case .waiting:
            path.addEllipse(in: CGRect(x: 2.2, y: 2.2, width: 11.6, height: 11.6)); line((8, 5), (8, 8.2), (10.2, 9.5))
        case .done:
            line((3, 8.7), (6.3, 12), (13, 4.6))
        case .checking:
            path.addArc(center: middle, radius: 5.4, startAngle: -0.19, endAngle: -2.49, clockwise: true)
            line((3.3, 2), (3.3, 4.9), (6.2, 4.9))
            path.move(to: CGPoint(x: 8 + 5.4 * cos(2.95), y: 8 + 5.4 * sin(2.95)))
            path.addArc(center: middle, radius: 5.4, startAngle: 2.95, endAngle: 0.65, clockwise: true)
            line((12.7, 14), (12.7, 11.1), (9.8, 11.1))
        case .moving:
            line((2.4, 8), (10.4, 8)); line((7.2, 4.6), (10.6, 8), (7.2, 11.4))
        case .metadata:   // a magnet
            path.move(to: CGPoint(x: 3.3, y: 2.7))
            path.addLine(to: CGPoint(x: 3.3, y: 8.2))
            path.addArc(center: CGPoint(x: 8, y: 8.2), radius: 4.7, startAngle: .pi, endAngle: 0, clockwise: true)
            path.addLine(to: CGPoint(x: 12.7, y: 2.7)); path.addLine(to: CGPoint(x: 9.8, y: 2.7)); path.addLine(to: CGPoint(x: 9.8, y: 8.2))
            path.addArc(center: CGPoint(x: 8, y: 8.2), radius: 1.8, startAngle: 0, endAngle: .pi, clockwise: false)
            path.addLine(to: CGPoint(x: 6.2, y: 2.7)); path.closeSubpath()
            line((3.3, 5.7), (6.2, 5.7)); line((9.8, 5.7), (12.7, 5.7))
        case .stopped, .error: break
        }
        return path
    }

    /// The lines that stay where they are.
    var stillLines: CGPath {
        let path = CGMutablePath()
        if self == .moving { path.addLines(between: [CGPoint(x: 13.5, y: 3.2), CGPoint(x: 13.5, y: 12.8)]) }
        return path
    }

    /// Without a colour of its own, so it takes the one it is given, like a system symbol.
    var image: NSImage { Self.images[self]! }

    @MainActor private static let images = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.draw()) })

    private func draw() -> NSImage {
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: rect.width / Self.side, y: rect.height / Self.side)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineWidth(Self.lineWidth)
            switch self {
            case .stopped:
                context.addPath(CGPath(roundedRect: CGRect(x: 3.4, y: 3.4, width: 9.2, height: 9.2), cornerWidth: 1.8, cornerHeight: 1.8, transform: nil))
                context.fillPath()
            case .error:
                context.setLineWidth(1.4)
                context.addLines(between: [CGPoint(x: 8, y: 1.8), CGPoint(x: 15, y: 14), CGPoint(x: 1, y: 14)])
                context.closePath()
                context.drawPath(using: .fillStroke)
                // The mark is a hole.
                context.setBlendMode(.clear)
                context.setLineWidth(1.7)
                context.addLines(between: [CGPoint(x: 8, y: 6), CGPoint(x: 8, y: 9.8)])
                context.move(to: CGPoint(x: 8, y: 12)); context.addLine(to: CGPoint(x: 8, y: 12.1))
                context.strokePath()
            default:
                context.addPath(lines)
                context.addPath(stillLines)
                context.strokePath()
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
        private let moving = CAShapeLayer(), still = CAShapeLayer()
        private var sign: StatusSign?
        private var color = NSColor.labelColor

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
            for part in [moving, still] {
                part.fillColor = nil
                part.lineWidth = StatusSign.lineWidth
                part.lineCap = .round
                part.lineJoin = .round
                part.bounds = CGRect(x: 0, y: 0, width: StatusSign.side, height: StatusSign.side)
                layer?.addSublayer(part)
            }
        }

        required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(_ sign: StatusSign, _ color: NSColor) {
            if color != self.color { self.color = color; tint() }
            guard sign != self.sign else { return }
            self.sign = sign
            withoutAnimation {
                moving.path = sign.lines
                still.path = sign.stillLines
            }
            tint()
            move()
        }

        override func layout() {
            super.layout()
            withoutAnimation {
                let scale = bounds.width / StatusSign.side
                for part in [moving, still] {
                    // In the sign's own points, as are the moves below: the layer around it makes both smaller.
                    part.position = CGPoint(x: StatusSign.side / 2, y: StatusSign.side / 2)
                    part.contentsScale = (window?.backingScaleFactor ?? 2) * 2
                }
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
                withoutAnimation { for part in [moving, still] { part.strokeColor = color.cgColor } }
            }
        }

        private func withoutAnimation(_ change: () -> Void) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            change()
            CATransaction.commit()
        }

        /// One move every two seconds.
        private func move() {
            moving.removeAllAnimations()
            guard let motion = sign?.motion else { return }
            let animations: [CAAnimation] = switch motion {
            case .forward: slide
            case .turn: [turn]
            case .pulse: [pulse]
            }
            let period = 2.0, now = CACurrentMediaTime()
            for (index, animation) in animations.enumerated() {
                animation.duration = period
                animation.repeatCount = .infinity
                animation.isRemovedOnCompletion = false
                // The same moment for every row, so that they move together.
                animation.beginTime = now - now.truncatingRemainder(dividingBy: period)
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 30)
                moving.add(animation, forKey: "move \(index)")
            }
        }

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

        private var pulse: CAAnimation {
            let pulse = CAKeyframeAnimation(keyPath: "opacity")
            pulse.values = [1, 0.3, 1]
            pulse.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 2)
            return pulse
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
