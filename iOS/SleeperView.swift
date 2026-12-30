import SleepCore
import SwiftUI

/// The moon as a round bed seen from above, with the sleeper on it.
struct SleeperView: View {
    /// How full the moon is; in the morning it fills up while the night is shown.
    let phase: Double
    let mood: SleeperMood
    let moves: [NightMove]
    /// The latest movements were asked to the Watch: give them time to arrive.
    let waiting: Bool
    /// Set when the sleeper wakes up in the morning, so that the sky can follow.
    @Binding var day: Bool

    @State private var start = Date.now
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = 268.0

    init(phase: Double, mood: SleeperMood, moves: [NightMove], waiting: Bool = false, day: Binding<Bool>) {
        self.phase = phase
        self.mood = mood
        self.moves = moves
        self.waiting = waiting
        _day = day
    }

    var body: some View {
        let story = SleepStory(mood: mood, moves: moves)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || mood == .away)) { context in
            let time = reduceMotion ? story.length + 1 : max(0, context.date.timeIntervalSince(start))
            ZStack {
                MoonView(phase: mood == .morning ? filling(time, story.length) : phase)
                Canvas { canvas, _ in
                    SleeperDrawing(
                        frame: story.frame(at: time), awake: story.awake(at: time),
                        time: reduceMotion ? 1 : time
                    ).draw(in: canvas)
                }
            }
        }
        .frame(width: Self.size, height: Self.size)
        .onAppear {
            // Coming back from another page must not show the night again.
            guard !shown else { return }
            shown = true
            start = .now.addingTimeInterval(waiting ? 5 : 0)
        }
        .onChange(of: moves) { start = .now }
        .task(id: start) { await dawn(story.length) }
        .accessibilityHidden(true)
    }

    /// The sky brightens while the last part of the night is shown.
    private func dawn(_ length: Double) async {
        guard mood == .morning, !reduceMotion else {
            day = mood == .morning
            return
        }
        let wait = start.timeIntervalSinceNow + max(length - 2.5, 0)
        if wait > 0 {
            if day { withAnimation { day = false } }
            try? await Task.sleep(for: .seconds(wait))
        }
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 4)) { day = true }
    }

    private func filling(_ time: Double, _ length: Double) -> Double {
        mix(MoonView.evening, phase, smooth(0.3, max(length, 1), time))
    }
}

private extension Color {
    init(hex: Int) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }

    static let skin = Color(hex: 0xE8C9BA)
    static let skinShade = Color(hex: 0xD4B0A3)
    static let hair = Color(hex: 0x2B2147)
    static let hairLight = Color(hex: 0x4B3D73)
    static let sleeve = Color(hex: 0xD9D3F7)
    static let shirt = Color(hex: 0xBDB4EA)
    static let night = Color(hex: 0x181142)
}

private extension GraphicsContext {
    func fill(_ path: Path, _ color: Color) { fill(path, with: .color(color)) }

    func line(_ path: Path, _ color: Color, _ width: Double) {
        stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    /// Everything drawn inside throws a single shadow.
    func shadowed(_ opacity: Double, radius: Double, y: Double, _ content: (GraphicsContext) -> Void) {
        var context = self
        context.addFilter(.shadow(color: .night.opacity(opacity), radius: radius, x: 0, y: y))
        context.drawLayer { content($0) }
    }

    /// A rounded stick, thicker at one end.
    func limb(_ a: CGPoint, _ b: CGPoint, _ ra: Double, _ rb: Double, _ color: Color) {
        fill(Path(points: SleeperDrawing.hull([(a, ra), (b, rb)])), color)
    }

    func ellipse(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ color: Color) {
        fill(Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)), color)
    }
}

private extension Path {
    init(points: [CGPoint]) {
        self.init()
        addLines(points)
        closeSubpath()
    }

    init(from a: CGPoint, bend: CGPoint, to b: CGPoint) {
        self.init()
        move(to: a)
        addQuadCurve(to: b, control: bend)
    }
}

private func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

private struct SleeperDrawing {
    let frame: SleepStory.Frame
    let awake: Double
    let time: Double

    private var pose: SleeperPose { frame.pose }

    func draw(in canvas: GraphicsContext) {
        var bed = canvas
        bed.translateBy(x: SleeperView.size / 2, y: SleeperView.size / 2 - 8)
        bed.rotate(by: .degrees(9))
        // Getting up is quick: a slow fade would look like a ghost.
        let visible = smooth(0.4, 0.6, frame.inBed)

        pillow(bed)
        var body = bed
        body.opacity = visible
        body.drawLayer { shoulders($0) }
        blanket(bed, visible: visible)
        body.drawLayer { layer in
            if pose.yaw > 30 {
                watchArm(layer)
                otherArm(layer)
            } else {
                otherArm(layer)
                watchArm(layer)
            }
            head(layer)
        }
    }

    // MARK: - Bed

    private func pillow(_ context: GraphicsContext) {
        var shape = Path()
        shape.move(to: point(-44, -104))
        shape.addCurve(to: point(44, -104), control1: point(-20, -109), control2: point(20, -109))
        shape.addCurve(to: point(45, -57), control1: point(50, -90), control2: point(50, -72))
        shape.addCurve(to: point(-45, -57), control1: point(20, -53), control2: point(-20, -53))
        shape.addCurve(to: point(-44, -104), control1: point(-50, -72), control2: point(-50, -90))
        context.shadowed(0.35, radius: 3, y: 4) { $0.fill(shape, Color(hex: 0x8F84DD)) }
        context.ellipse(pose.head, -74, 24, 18, Color(hex: 0x7F74CF))
    }

    private func shoulders(_ context: GraphicsContext) {
        context.limb(point(pose.chest + pose.head / 2, -60), point(pose.chest, -46), 6.5, 9, .skinShade)
        let w = pose.shoulderWidth
        let shape = Self.hull([
            (point(pose.chest - w + 9, -36), 10), (point(pose.chest + w - 9, -36), 10),
            (point(pose.chest - w * 0.7, 0), 9), (point(pose.chest + w * 0.7, 0), 9),
        ])
        context.fill(Path(points: shape), .shirt)
    }

    /// Follows the body; flat when the bed is empty.
    private func blanket(_ context: GraphicsContext, visible: Double) {
        let breath = sin(time * (awake > 0.5 ? 1.9 : 1.4)) * 0.8 * visible
        let knees = Double(pose.knees.0.x + pose.knees.1.x) * 0.35
        let middle = Double(pose.hips.x) * 0.7
        let feet = (Double(pose.feet.0.x) * 0.6 - 14, Double(pose.feet.1.x) * 0.6 + 14)
        let corners: [(CGPoint, Double)] = [
            (point(pose.chest / 2 - 44, -8), 12), (point(pose.chest / 2 + 44, -8), 12),
            (point(middle, Double(pose.hips.y) + 6), 50 + breath),
            (point(knees - 24, 70), 30), (point(knees + 24, 70), 30),
            (point(feet.0, 96), 26), (point(feet.1, 96), 26),
        ]
        let edge = Self.hull(corners).map { p -> CGPoint in
            let x = Double(p.x), y = Double(p.y)
            let wave = sin(atan2(y - 45, x) * 7 + pose.chest * 0.12)
            let k = 1 + 0.022 * wave * smooth(0, 30, y)
            return point(x * k, 45 + (y - 45) * k)
        }
        let shape = Path(points: edge)
        let colors = Gradient(colors: [Color(hex: 0x7468CF), Color(hex: 0x5A4EB0)])
        context.shadowed(0.45, radius: 4, y: 5) {
            $0.fill(shape, with: .linearGradient(colors, startPoint: point(-40, -20), endPoint: point(40, 110)))
        }

        var inside = context
        inside.clip(to: shape)
        // The body under the blanket.
        var relief = inside
        relief.opacity = 0.42 * visible
        relief.addFilter(.blur(radius: 6.5))
        relief.drawLayer { layer in
            let color = Color(hex: 0x9A8FF0)
            layer.limb(point(pose.chest, -6), pose.hips, pose.shoulderWidth * 0.8, pose.hipsRadius * 0.95, color)
            for (knee, foot) in [(pose.knees.0, pose.feet.0), (pose.knees.1, pose.feet.1)] {
                layer.limb(pose.hips, knee, pose.hipsRadius * 0.7, 13, color)
                layer.limb(knee, foot, 13, 9, color)
            }
        }
        let folds: [(Double, Double, Double, Double)] = [
            (-50, 30, -34, 44), (-44, 66, -30, 72), (50, 18, 36, 34),
            (47, 58, 32, 70), (-20, 116, -14, 100), (20, 118, 17, 101),
        ]
        for (x, y, u, v) in folds {
            let bend = point(middle + (x + u) / 2, y + (v - y) * 0.2)
            inside.line(Path(from: point(middle + x, y), bend: bend, to: point(middle + u, v)), .white.opacity(0.11), 1.6)
        }
        let top = -24 - 6 * (1 - visible)
        var hem = Path()
        hem.move(to: point(-80, top))
        hem.addQuadCurve(to: point(80, top), control: point(pose.chest, top + 9))
        hem.addLine(to: point(80, top + 15))
        hem.addQuadCurve(to: point(-80, top + 15), control: point(pose.chest, top + 25))
        inside.fill(hem, Color(hex: 0xC9C1F4))
    }

    // MARK: - Arms

    private func otherArm(_ context: GraphicsContext) {
        arm(context, from: point(Double(pose.otherShoulder.x) + pose.chest, Double(pose.otherShoulder.y)),
            upper: pose.otherArm.upper, fore: pose.otherArm.fore, tilt: 0)
    }

    private func watchArm(_ context: GraphicsContext) {
        let wrist = arm(
            context, from: point(Double(pose.watchShoulder.x) + pose.chest, Double(pose.watchShoulder.y)),
            upper: pose.watchArm.upper, fore: pose.watchArm.fore, tilt: frame.tilt)
        let roll = frame.roll * .pi / 180
        let width = 9.4 * max(0.3, cos(roll)), side = sin(roll) * 4.6
        var watch = context
        watch.translateBy(x: wrist.x, y: wrist.y)
        watch.rotate(by: .degrees(-pose.watchArm.fore))
        let zoom = Self.zoom(frame.tilt)
        watch.scaleBy(x: zoom, y: zoom)
        func rounded(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> Path {
            Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
        }
        let dark = Color(hex: 0x17123A)
        watch.fill(rounded(-6.3, -3.6, 12.6, 5.4, 1.5), dark)
        watch.fill(rounded(side - width / 2, -6.4, width, 11, 2.7 * min(1, width / 6)), dark)
        if cos(roll) > 0.2 {
            let screen = max(1, width - 3)
            watch.fill(rounded(side - screen / 2, -4.9, screen, 8, min(1.6, screen / 2)), .moon)
        }
    }

    /// A raised forearm comes towards the viewer: shorter, larger, with a deeper shadow.
    private static func zoom(_ tilt: Double) -> Double { 1 + 0.45 * sin(tilt * .pi / 180) }

    /// Returns the wrist.
    @discardableResult
    private func arm(
        _ context: GraphicsContext, from shoulder: CGPoint, upper: Double, fore: Double, tilt: Double
    ) -> CGPoint {
        let short = 1 - 0.42 * sin(tilt * .pi / 180), zoom = Self.zoom(tilt)
        func step(_ p: CGPoint, _ degrees: Double, _ length: Double) -> CGPoint {
            let a = degrees * .pi / 180
            return point(Double(p.x) + sin(a) * length, Double(p.y) + cos(a) * length)
        }
        let elbow = step(shoulder, upper, 34)
        let wrist = step(elbow, fore, 29 * short)
        let hand = step(wrist, fore, 10 * short)
        context.shadowed(0.42, radius: 1.5 + tilt * 0.045, y: 2 + tilt * 0.13) { layer in
            layer.limb(wrist, hand, 4.4 * zoom, 5 * zoom, .skin)
            layer.limb(shoulder, elbow, 8.8, 7.2, .sleeve)
            layer.limb(elbow, wrist, 7.2, 6 * zoom, .sleeve)
        }
        return wrist
    }

    // MARK: - Head

    private func head(_ body: GraphicsContext) {
        var context = body
        context.translateBy(x: pose.head, y: -72)
        context.rotate(by: .degrees(pose.yaw * 0.1))
        let yaw = pose.yaw * .pi / 180, side = sin(yaw)

        context.shadowed(0.4, radius: 2, y: 2.5) { $0.ellipse(-side * 2.5, -2.5, 16.5, 17.5, .hair) }
        for ear in [-1.0, 1.0] {
            let angle = yaw + ear * 88 * .pi / 180
            if abs(cos(angle)) < 0.55 { context.ellipse(14.3 * sin(angle), 2.5, 2.6, 3.6, .skinShade) }
        }
        context.ellipse(side * 1.2, 1.6, 14, 15.6, .skin)
        // The nose, seen from the side.
        if abs(side) > 0.6 { context.ellipse(15 * side, 3.4, 2.6, 2.6, .skin) }
        hair(context, side: side)
        face(context, yaw: yaw)
    }

    /// The hairline moves from the one seen from the front to the one seen from the side.
    private func hair(_ context: GraphicsContext, side: Double) {
        let way = side < 0 ? -1.0 : 1.0
        let k = smooth(0.12, 0.92, abs(side))
        let front: [(Double, Double)] = [
            (17, 2), (13.2, -2), (9.5, -6.2), (2, -8.4), (-6, -7), (-12, -3), (-14.2, 1), (-17, 3),
        ]
        let profile: [(Double, Double)] = [
            (14, -13), (11.6, -9.6), (7.5, -7), (3.2, -4.4), (2.2, 2.6), (-1.2, 1.6), (-6.6, 8.6), (-13, 15),
        ]
        let line: [CGPoint] = zip(front, profile).map { a, b in
            point(way * mix(a.0, b.0, k), mix(a.1, b.1, k))
        }
        var shape = Path()
        shape.move(to: line[0])
        for i in 1..<(line.count - 1) {
            shape.addQuadCurve(to: mix(line[i], line[i + 1], 0.5), control: line[i])
        }
        shape.addLine(to: line[line.count - 1])
        shape.addLine(to: point(-way * 24, mix(4, 16, k)))
        shape.addLine(to: point(-way * 24, -24))
        shape.addLine(to: point(way * 24, -24))
        shape.addLine(to: point(way * 24, mix(2, -13, k)))
        shape.closeSubpath()

        var inside = context
        inside.clip(to: Path(ellipseIn: CGRect(x: -side * 2 - 16.6, y: -19.2, width: 33.2, height: 35.2)))
        inside.fill(shape, .hair)
        let locks: [(CGPoint, CGPoint, CGPoint)] = [
            (point(3, -15), point(9, -13), point(11.5, -9.5)),
            (point(-2, -14.5), point(4, -11.5), point(6, -8.6)),
            (point(-7, -12.5), point(-3, -9), point(-1, -5)),
        ]
        for (a, bend, b) in locks {
            func moved(_ p: CGPoint, _ up: Double = 0) -> CGPoint { point(way * (Double(p.x) - k * 2), Double(p.y) - up) }
            inside.line(Path(from: moved(a), bend: moved(bend), to: moved(b, (1 - k) * 3.2)), .hairLight, 1)
        }

        let ear = smooth(0.45, 0.85, abs(side))
        guard ear > 0 else { return }
        var near = context
        near.opacity *= ear
        near.ellipse(-way * 1.9, 3.4, 2.7, 3.7, .skin)
        near.line(Path(from: point(-way * 2.4, 1.6), bend: point(-way * 4, 3.4), to: point(-way * 2.2, 4.8)), .skinShade, 1)
    }

    private func face(_ context: GraphicsContext, yaw: Double) {
        let ink = Color(hex: 0x4A3550)
        let open = awake > 0.5 && time.truncatingRemainder(dividingBy: 3.7) > 0.13
        for eye in [-1.0, 1.0] {
            let angle = yaw + eye * 25 * .pi / 180
            let c = cos(angle), x = 13.6 * sin(angle)
            guard c >= 0.25 else { continue }
            if open {
                context.ellipse(x, 2, 1.25 * c + 0.2, 1.6, ink)
            } else {
                context.line(Path(from: point(x - 2.7 * c, 2), bend: point(x, 3.9), to: point(x + 2.7 * c, 2)), ink, 1.3)
            }
        }
        let side = sin(yaw)
        if abs(side) < 0.6 {
            let x = 13.6 * side
            context.line(Path(from: point(x, 4.2), bend: point(x + 0.5, 5.2), to: point(x + 1, 6.2)), .skinShade, 1.4)
        }
        let x = 12.6 * side, half = 2.6 * cos(yaw) + 0.4
        context.line(
            Path(from: point(x - half, 9.6), bend: point(x, 10.4 + awake * 1.2), to: point(x + half, 9.6)),
            Color(hex: 0xA8716C), 1.3)
    }

    // MARK: - Shapes

    /// The outline of a band stretched around some circles.
    static func hull(_ circles: [(CGPoint, Double)]) -> [CGPoint] {
        var points: [CGPoint] = []
        for (center, radius) in circles {
            for i in 0..<36 {
                let a = Double(i) * .pi / 18
                points.append(point(Double(center.x) + radius * cos(a), Double(center.y) + radius * sin(a)))
            }
        }
        points.sort { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        func half(_ points: [CGPoint]) -> [CGPoint] {
            var result: [CGPoint] = []
            for p in points {
                while result.count > 1 {
                    let o = result[result.count - 2], a = result[result.count - 1]
                    let turn = (a.x - o.x) * (p.y - o.y) - (a.y - o.y) * (p.x - o.x)
                    guard turn <= 0 else { break }
                    result.removeLast()
                }
                result.append(p)
            }
            result.removeLast()
            return result
        }
        return half(points) + half(points.reversed())
    }
}
