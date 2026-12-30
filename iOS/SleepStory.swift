import Foundation
import SleepCore

enum SleeperMood { case awake, asleep, morning, away }

/// How the sleeper lies, seen from above. Points are relative to the middle of the bed;
/// angles are in degrees, 0 towards the feet and 90 towards the right of the screen.
struct SleeperPose {
    var shoulderWidth: Double
    var chest: Double
    var hips: CGPoint
    var hipsRadius: Double
    var knees: (CGPoint, CGPoint)
    var feet: (CGPoint, CGPoint)
    /// The arm with the Watch is the one on the right of the screen.
    var watchShoulder: CGPoint
    var watchArm: (upper: Double, fore: Double)
    var otherShoulder: CGPoint
    var otherArm: (upper: Double, fore: Double)
    var yaw: Double
    var head: Double

    static let back = SleeperPose(
        shoulderWidth: 26, chest: 0, hips: CGPoint(x: 0, y: 32), hipsRadius: 20,
        knees: (CGPoint(x: -12, y: 74), CGPoint(x: 13, y: 72)),
        feet: (CGPoint(x: -13, y: 114), CGPoint(x: 16, y: 113)),
        watchShoulder: CGPoint(x: 25, y: -36), watchArm: (22, -68),
        otherShoulder: CGPoint(x: -25, y: -36), otherArm: (-26, 4), yaw: 12, head: 0)

    static let left = SleeperPose(
        shoulderWidth: 15, chest: -2, hips: CGPoint(x: 8, y: 30), hipsRadius: 19,
        knees: (CGPoint(x: -30, y: 54), CGPoint(x: -18, y: 68)),
        feet: (CGPoint(x: 10, y: 92), CGPoint(x: 2, y: 104)),
        watchShoulder: CGPoint(x: 7, y: -34), watchArm: (-28, -72),
        otherShoulder: CGPoint(x: -8, y: -40), otherArm: (-78, -152), yaw: -72, head: -4)

    static let right = SleeperPose(
        shoulderWidth: 15, chest: 2, hips: CGPoint(x: -8, y: 30), hipsRadius: 19,
        knees: (CGPoint(x: 18, y: 68), CGPoint(x: 30, y: 54)),
        feet: (CGPoint(x: -4, y: 106), CGPoint(x: -12, y: 94)),
        watchShoulder: CGPoint(x: 8, y: -40), watchArm: (78, 152),
        otherShoulder: CGPoint(x: -7, y: -34), otherArm: (28, 72), yaw: 72, head: 4)

    func mixed(with other: SleeperPose, _ k: Double) -> SleeperPose {
        SleeperPose(
            shoulderWidth: mix(shoulderWidth, other.shoulderWidth, k), chest: mix(chest, other.chest, k),
            hips: mix(hips, other.hips, k), hipsRadius: mix(hipsRadius, other.hipsRadius, k),
            knees: (mix(knees.0, other.knees.0, k), mix(knees.1, other.knees.1, k)),
            feet: (mix(feet.0, other.feet.0, k), mix(feet.1, other.feet.1, k)),
            watchShoulder: mix(watchShoulder, other.watchShoulder, k),
            watchArm: (mix(watchArm.upper, other.watchArm.upper, k), mix(watchArm.fore, other.watchArm.fore, k)),
            otherShoulder: mix(otherShoulder, other.otherShoulder, k),
            otherArm: (mix(otherArm.upper, other.otherArm.upper, k), mix(otherArm.fore, other.otherArm.fore, k)),
            yaw: mix(yaw, other.yaw, k), head: mix(head, other.head, k))
    }
}

func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }

func mix(_ a: CGPoint, _ b: CGPoint, _ k: Double) -> CGPoint {
    CGPoint(x: mix(a.x, b.x, k), y: mix(a.y, b.y, k))
}

/// 0 before `a`, 1 after `b`, smooth in between.
func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let k = min(max((x - a) / (b - a), 0), 1)
    return k * k * (3 - 2 * k)
}

/// The night in a few seconds. The Watch knows when the sleeper moved and how the wrist
/// was turned, not on which side they lay: the sides simply alternate.
struct SleepStory {
    struct Frame {
        var pose = SleeperPose.back
        var inBed = 1.0
        /// Of the forearm with the Watch, in degrees.
        var tilt = 0.0
        var roll = 0.0
    }

    private var keys: [(time: Double, frame: Frame)] = []
    let mood: SleeperMood
    /// When the eyes open, for the morning.
    private(set) var length = 0.0

    init(mood: SleeperMood, moves: [NightMove]) {
        self.mood = mood
        var frame = Frame()
        guard mood == .asleep || mood == .morning else {
            frame.inBed = mood == .away ? 0 : 1
            keys = [(0, frame)]
            return
        }
        // Lying on the back between one side and the other.
        let order: [SleeperPose] = [.back, .left, .back, .right]
        var time = 0.8
        var turns = 0
        keys = [(0, frame)]

        for move in Self.selection(of: moves) {
            keys.append((time, frame))
            switch move.kind {
            case .turn:
                turns += 1
                frame.pose = order[turns % order.count]
                frame.tilt = min(Double(move.tilt), 60)
                frame.roll = Double(move.roll)
                keys.append((time + 1, frame))
                time += 1.5
            case .lift:
                var raised = frame
                raised.tilt = Double(move.tilt)
                raised.roll = Double(move.roll)
                keys.append((time + 0.7, raised))
                keys.append((time + 1.1, raised))
                keys.append((time + 1.8, frame))
                time += 2.1
            case .up:
                var empty = frame
                empty.inBed = 0
                keys.append((time + 0.4, empty))
                keys.append((time + 1.4, empty))
                keys.append((time + 1.8, frame))
                time += 2.2
            }
        }
        if mood == .morning {
            keys.append((time, frame))
            time += 1.2
            keys.append((time, Frame()))
        }
        length = time
    }

    /// At most 8, spread over the night: getting up first, it is the surest one.
    private static func selection(of moves: [NightMove]) -> [NightMove] {
        let ups = moves.filter { $0.kind == .up }.prefix(2)
        let others = moves.filter { $0.kind != .up }
        let places = min(8 - ups.count, others.count)
        let chosen = (0..<places).map { others[$0 * others.count / places] }
        return (Array(ups) + chosen).sorted { $0.date < $1.date }
    }

    func frame(at time: Double) -> Frame {
        guard let next = keys.firstIndex(where: { $0.time > time }) else { return keys[keys.count - 1].frame }
        guard next > 0 else { return keys[0].frame }
        let a = keys[next - 1], b = keys[next]
        let k = smooth(a.time, b.time, time)
        return Frame(
            pose: a.frame.pose.mixed(with: b.frame.pose, k), inBed: mix(a.frame.inBed, b.frame.inBed, k),
            tilt: mix(a.frame.tilt, b.frame.tilt, k), roll: mix(a.frame.roll, b.frame.roll, k))
    }

    /// 0 with the eyes closed, 1 awake.
    func awake(at time: Double) -> Double {
        switch mood {
        case .awake: 1
        case .morning: smooth(length, length + 0.4, time)
        case .asleep, .away: 0
        }
    }
}
