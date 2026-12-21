import SwiftUI

/// Native vector artwork stays crisp in the notch. There is no audio or idle
/// timer: motion follows a state change, hover or one finite greeting only.
struct RoverMascot: View {
    let state: AgentSession.State
    var size: CGFloat = 88
    var effects = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    @State private var greetings = 0
    @State private var greetingAngle = 0.0

    private var motion: Bool { effects && !reduceMotion }
    private var angle: Double { motion ? greetingAngle + (hovering ? -5 : state == .waiting ? 5 : 0) : 0 }

    var body: some View {
        Button { if motion { greetings += 1 } } label: {
            ZStack {
                RoverBody().frame(width: size, height: size)
                RoverEyes(lookingUp: hovering || state == .waiting)
                    .frame(width: size, height: size)
                    .rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: 0.44))
                    .animation(motion ? .spring(response: 0.35, dampingFraction: 0.65) : nil, value: angle)
            }
            .frame(width: size, height: size)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("Rover robot companion")
        .accessibilityHint("Give your companion a silent greeting")
        .help("A little company. Always quiet.")
        .task(id: greetings) {
            guard greetings > 0, motion else { return }
            greetingAngle = -12
            do {
                try await Task.sleep(for: .milliseconds(200))
                greetingAngle = 8
                try await Task.sleep(for: .milliseconds(200))
            } catch { }
            greetingAngle = 0
        }
    }
}

private enum RoverPaint {
    static let edge = Color(red: 0.10, green: 0.13, blue: 0.15)
    static let steel = Color(red: 0.64, green: 0.72, blue: 0.76)

    static func plate(_ context: inout GraphicsContext, _ rect: CGRect, radius: CGFloat,
                      top: Color, bottom: Color, stroke: Color = edge, width: CGFloat = 1.5) {
        let path = Path(roundedRect: rect, cornerRadius: radius)
        context.fill(path, with: .linearGradient(Gradient(colors: [top, bottom]),
                                                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                                                endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        context.stroke(path, with: .color(stroke), lineWidth: width)
    }

    static func line(_ context: inout GraphicsContext, _ points: [CGPoint], color: Color, width: CGFloat) {
        guard let first = points.first else { return }
        var path = Path(); path.move(to: first)
        for point in points.dropFirst() { path.addLine(to: point) }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

/// Chassis colours: the classic gold, plus one tint per agent for the parade.
struct RoverPalette {
    let light: Color
    let dark: Color
    let shine: Color
    let panel: Color

    static let classic = RoverPalette(light: Color(red: 1, green: 0.73, blue: 0.23), dark: Color(red: 0.69, green: 0.36, blue: 0.06),
                                      shine: Color(red: 1, green: 0.86, blue: 0.48), panel: Color(red: 0.91, green: 0.57, blue: 0.13))
    static let claude = RoverPalette(light: Color(red: 1, green: 0.62, blue: 0.27), dark: Color(red: 0.78, green: 0.33, blue: 0.05),
                                     shine: Color(red: 1, green: 0.80, blue: 0.55), panel: Color(red: 0.93, green: 0.47, blue: 0.13))
    static let codex = RoverPalette(light: Color(red: 0.49, green: 0.78, blue: 1), dark: Color(red: 0.11, green: 0.38, blue: 0.78),
                                    shine: Color(red: 0.76, green: 0.91, blue: 1), panel: Color(red: 0.28, green: 0.60, blue: 0.95))
}

struct RoverBody: View {
    var palette = RoverPalette.classic
    var treadPhase: CGFloat = 0

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 160, y: size.height / 160)
            // Treads: thick rubber, a recessed metal hub and individual ribs.
            for x: CGFloat in [27, 105] {
                RoverPaint.plate(&context, CGRect(x: x, y: 104, width: 29, height: 41), radius: 10,
                                 top: Color(white: 0.26), bottom: Color(white: 0.10), width: 2)
                RoverPaint.plate(&context, CGRect(x: x + 7, y: 111, width: 15, height: 27), radius: 7,
                                 top: Color(white: 0.40), bottom: Color(white: 0.20))
                for row in 0..<6 {
                    let y = 108 + (CGFloat(row) * 6 + treadPhase * 6).truncatingRemainder(dividingBy: 36)
                    RoverPaint.line(&context, [CGPoint(x: x + 1, y: y), CGPoint(x: x + 5, y: y - 1)], color: .white.opacity(0.24), width: 1.5)
                    RoverPaint.line(&context, [CGPoint(x: x + 24, y: y - 1), CGPoint(x: x + 28, y: y)], color: .black.opacity(0.55), width: 1.5)
                }
            }
            // Telescoping neck and pivot.
            RoverPaint.plate(&context, CGRect(x: 73, y: 52, width: 14, height: 33), radius: 4,
                             top: RoverPaint.steel, bottom: Color(white: 0.26))
            RoverPaint.line(&context, [CGPoint(x: 77, y: 59), CGPoint(x: 77, y: 75)], color: .white.opacity(0.7), width: 2)
            context.fill(Path(ellipseIn: CGRect(x: 70, y: 67, width: 20, height: 12)), with: .color(RoverPaint.edge))
            // Arms sit behind the torso, with articulated two-finger hands.
            RoverPaint.line(&context, [CGPoint(x: 47, y: 89), CGPoint(x: 29, y: 101), CGPoint(x: 24, y: 114)], color: RoverPaint.edge, width: 12)
            RoverPaint.line(&context, [CGPoint(x: 47, y: 89), CGPoint(x: 29, y: 101), CGPoint(x: 24, y: 114)], color: RoverPaint.steel, width: 7)
            RoverPaint.line(&context, [CGPoint(x: 114, y: 89), CGPoint(x: 133, y: 81), CGPoint(x: 138, y: 68)], color: RoverPaint.edge, width: 12)
            RoverPaint.line(&context, [CGPoint(x: 114, y: 89), CGPoint(x: 133, y: 81), CGPoint(x: 138, y: 68)], color: RoverPaint.steel, width: 7)
            for x: CGFloat in [17, 25] {
                RoverPaint.plate(&context, CGRect(x: x, y: 111, width: 6, height: 14), radius: 2,
                                 top: RoverPaint.steel, bottom: Color(white: 0.36))
            }
            for x: CGFloat in [132, 140] {
                RoverPaint.plate(&context, CGRect(x: x, y: 55, width: 6, height: 15), radius: 2,
                                 top: Color(white: 0.86), bottom: RoverPaint.steel)
            }
            // A warm, chamfered chassis with a recessed front panel.
            RoverPaint.plate(&context, CGRect(x: 44, y: 77, width: 72, height: 52), radius: 9,
                             top: palette.light, bottom: palette.dark, width: 2)
            RoverPaint.plate(&context, CGRect(x: 47, y: 79, width: 65, height: 8), radius: 4,
                             top: palette.shine, bottom: palette.light,
                             stroke: .white.opacity(0.2), width: 1)
            RoverPaint.plate(&context, CGRect(x: 53, y: 91, width: 53, height: 28), radius: 4,
                             top: palette.panel, bottom: palette.light,
                             stroke: palette.dark, width: 1)
            RoverPaint.plate(&context, CGRect(x: 59, y: 97, width: 24, height: 11), radius: 2,
                             top: RoverPaint.edge, bottom: Color(white: 0.22), width: 1)
            for x: CGFloat in [63, 68, 73, 78] {
                RoverPaint.line(&context, [CGPoint(x: x, y: 101), CGPoint(x: x, y: 104)], color: .mint.opacity(0.85), width: 2)
            }
            context.fill(Path(ellipseIn: CGRect(x: 92, y: 99, width: 6, height: 6)), with: .color(.orange))
            context.fill(Path(ellipseIn: CGRect(x: 93, y: 99, width: 3, height: 3)), with: .color(Color(red: 1, green: 0.94, blue: 0.63)))
            for x: CGFloat in [49, 109] {
                context.fill(Path(ellipseIn: CGRect(x: x, y: 121, width: 3, height: 3)), with: .color(RoverPaint.edge.opacity(0.7)))
            }
        }.accessibilityHidden(true)
    }
}

struct RoverEyes: View {
    let lookingUp: Bool

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 160, y: size.height / 160)
            RoverPaint.plate(&context, CGRect(x: 69, y: 37, width: 22, height: 17), radius: 5,
                             top: Color(white: 0.65), bottom: RoverPaint.edge)
            for (x, tilt): (CGFloat, Double) in [(32, -9), (82, 9)] {
                var eye = context
                eye.translateBy(x: x + 23, y: 43)
                eye.rotate(by: .degrees(tilt))
                eye.translateBy(x: -23, y: -23)
                RoverPaint.plate(&eye, CGRect(x: 0, y: 0, width: 46, height: 43), radius: 14,
                                 top: Color(red: 0.87, green: 0.91, blue: 0.91), bottom: Color(red: 0.37, green: 0.45, blue: 0.49), width: 2)
                RoverPaint.plate(&eye, CGRect(x: 4, y: 4, width: 38, height: 35), radius: 12,
                                 top: Color(white: 0.30), bottom: Color(white: 0.10), stroke: Color(white: 0.68), width: 1)
                let lens = CGRect(x: 10, y: lookingUp ? 6 : 9, width: 27, height: 27)
                eye.fill(Path(ellipseIn: lens), with: .radialGradient(Gradient(colors: [Color(red: 0.12, green: 0.32, blue: 0.41), Color(red: 0.01, green: 0.04, blue: 0.07)]),
                    center: CGPoint(x: lens.midX, y: lens.midY), startRadius: 0, endRadius: 15))
                eye.stroke(Path(ellipseIn: lens), with: .color(Color(red: 0.27, green: 0.48, blue: 0.57)), lineWidth: 1)
                eye.fill(Path(ellipseIn: lens.insetBy(dx: 6, dy: 6)), with: .color(Color(white: 0.025)))
                eye.fill(Path(ellipseIn: CGRect(x: lens.minX + 4, y: lens.minY + 3, width: 9, height: 7)), with: .color(.white.opacity(0.93)))
                eye.fill(Path(ellipseIn: CGRect(x: lens.maxX - 7, y: lens.maxY - 7, width: 3, height: 3)), with: .color(.cyan.opacity(0.6)))
            }
        }.accessibilityHidden(true)
    }
}
