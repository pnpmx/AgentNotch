import AppKit
import SwiftUI

/// Colours carry meaning, so each has exactly one: the two agents, the three
/// states worth noticing, and white for whatever can be pressed.
enum Theme {
    static let claude = Color(red: 0.91, green: 0.53, blue: 0.40)
    static let codex = Color(red: 0.42, green: 0.80, blue: 0.78)
    static let attention = Color(red: 1.00, green: 0.78, blue: 0.30)
    static let success = Color(red: 0.44, green: 0.83, blue: 0.53)
    static let failure = Color(red: 1.00, green: 0.47, blue: 0.45)

    static let secondary = Color.white.opacity(0.66)
    static let tertiary = Color.white.opacity(0.50)
    static let surface = Color.white.opacity(0.07)
    static let raised = Color.white.opacity(0.12)
    static let hairline = Color.white.opacity(0.10)
    static let window = Color(red: 0.075, green: 0.078, blue: 0.088)
    static let sidebar = Color(red: 0.055, green: 0.058, blue: 0.066)

    static func agent(_ source: String) -> Color { source == "codex" ? codex : claude }

    static func color(_ kind: NotchStatus.Kind) -> Color {
        switch kind {
        case .needsYou, .question: return attention
        case .failed: return failure
        case .done: return success
        case .working: return .white
        case .idle: return tertiary
        }
    }

    /// Usage bars keep their agent's colour until the limit is close.
    static func usage(_ percent: Double, source: UsageSource) -> Color {
        percent >= 95 ? failure : percent >= 80 ? attention : agent(source.rawValue)
    }
}

/// A turning arc. Core Animation runs it outside the app, so an agent that
/// works for an hour costs no more to show than one that is idle.
struct Spinner: NSViewRepresentable {
    var color: Color = .white
    var size: CGFloat = 14
    var turns = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Previews are drawn into an image, where layers don't appear.
    static var drawsStill = false

    func makeNSView(context: Context) -> SpinnerView { SpinnerView() }
    func updateNSView(_ view: SpinnerView, context: Context) {
        view.configure(color: NSColor(color), turns: turns && !reduceMotion)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SpinnerView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

final class SpinnerView: NSView {
    private let track = CAShapeLayer(), arc = CAShapeLayer()
    private var color = NSColor.white
    private var turns = true
    private let lineWidth: CGFloat = 2

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for shape in [track, arc] {
            shape.fillColor = nil
            shape.lineWidth = lineWidth
            shape.lineCap = .round
            layer?.addSublayer(shape)
        }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used from a nib") }

    func configure(color: NSColor, turns: Bool) {
        self.color = color
        self.turns = turns
        track.strokeColor = color.withAlphaComponent(0.22).cgColor
        arc.strokeColor = color.cgColor
        animate()
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        let square = bounds.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
        for shape in [track, arc] {
            shape.frame = bounds
            shape.path = CGPath(ellipseIn: square, transform: nil)
        }
        arc.strokeEnd = 0.3
        animate()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        animate()
    }

    private func animate() {
        track.isHidden = Spinner.drawsStill
        arc.isHidden = Spinner.drawsStill
        guard turns, window != nil, !Spinner.drawsStill else { arc.removeAnimation(forKey: "turn"); return }
        guard arc.animation(forKey: "turn") == nil else { return }
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = 0
        turn.toValue = -2 * Double.pi
        turn.duration = 1.1
        turn.repeatCount = .infinity
        turn.isRemovedOnCompletion = false
        arc.add(turn, forKey: "turn")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard Spinner.drawsStill else { return }
        let square = bounds.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
        let ring = NSBezierPath(ovalIn: square)
        ring.lineWidth = lineWidth
        color.withAlphaComponent(0.22).setStroke()
        ring.stroke()
        let part = NSBezierPath()
        part.appendArc(withCenter: NSPoint(x: bounds.midX, y: bounds.midY), radius: square.width / 2, startAngle: 90, endAngle: -20, clockwise: true)
        part.lineWidth = lineWidth
        part.lineCapStyle = .round
        color.setStroke()
        part.stroke()
    }
}

/// The same mark everywhere for the same state.
struct StateMark: View {
    let kind: NotchStatus.Kind
    var source = "claude"
    var size: CGFloat = 14
    var animated = true

    var body: some View {
        switch kind {
        case .working: Spinner(color: Theme.agent(source), size: size, turns: animated).frame(width: size, height: size)
        case .idle: Circle().fill(Theme.tertiary).frame(width: size * 0.42, height: size * 0.42).frame(width: size, height: size)
        case .needsYou: symbol("hand.raised.fill")
        case .question: symbol("questionmark.bubble.fill")
        case .failed: symbol("exclamationmark.circle.fill")
        case .done: symbol("checkmark.circle.fill")
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: size * 0.95, weight: .semibold))
            .foregroundStyle(Theme.color(kind)).frame(width: size + 2, height: size + 2)
    }
}

/// White is the one action a screen is asking for; the rest stay quiet.
struct ActionButton: ButtonStyle {
    enum Role { case primary, normal, destructive }
    var role = Role.normal
    var compact = false
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: role == .primary ? .semibold : .medium))
            .lineLimit(1)
            .padding(.horizontal, compact ? 10 : 14)
            .frame(height: compact ? 26 : 30)
            .foregroundStyle(role == .primary ? .black : role == .destructive ? Theme.failure : .white)
            .background(background(configuration.isPressed), in: RoundedRectangle(cornerRadius: compact ? 7 : 8))
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.4)
            .onHover { hovering = $0 }
    }

    private func background(_ pressed: Bool) -> Color {
        if role == .primary { return .white.opacity(pressed ? 0.75 : hovering ? 0.9 : 1) }
        return .white.opacity(pressed ? 0.22 : hovering ? 0.17 : 0.11)
    }
}

/// A symbol that behaves like a button: comfortable to hit, visible on hover.
struct IconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 13
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .medium))
                .foregroundStyle(hovering ? .white : Theme.secondary)
                .frame(width: 28, height: 26)
                .background(hovering ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

struct UsageBar: View {
    let percent: Double
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(.white.opacity(0.14))
                .overlay(alignment: .leading) {
                    let share = min(1, max(0, percent / 100))
                    Capsule().fill(color).frame(width: share > 0 ? max(height, proxy.size.width * share) : 0)
                }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
