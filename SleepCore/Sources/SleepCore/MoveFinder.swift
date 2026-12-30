import Foundation

/// Something the wearer did while asleep, as far as the wrist can tell.
public struct NightMove: Codable, Equatable, Sendable {
    public enum Kind: Int, Codable, Sendable {
        /// The wrist rests in another position: probably turned over. Only an estimate.
        case turn
        /// The forearm went up and came back.
        case lift
        /// Steps were counted.
        case up
    }

    public var kind: Kind
    public var date: Date
    /// Degrees between the forearm and the bed: the highest point of a lift, else at rest afterwards.
    public var tilt: Int
    /// Degrees the watch is turned around the forearm, 0 when it faces up.
    public var roll: Int

    public init(kind: Kind, date: Date, tilt: Int, roll: Int) {
        self.kind = kind
        self.date = date
        self.tilt = tilt
        self.roll = roll
    }
}

/// The movements of one night, sent by the Watch apart from the report for the alarm.
public struct NightMoves: Codable, Equatable, Sendable {
    public var onset: Date
    /// The last minute that was read.
    public var upTo: Date
    public var moves: [NightMove]

    public init(onset: Date, upTo: Date, moves: [NightMove]) {
        self.onset = onset
        self.upTo = upTo
        self.moves = moves
    }
}

/// Only for the picture of the night: the alarm never depends on it.
/// The thresholds are starting values, not yet compared with real nights.
public struct MoveFinder: Sendable {
    public var stillThreshold = 0.02
    public var turnAngle = 45.0
    public var liftAngle = 35
    /// One turn can span several minutes.
    public var sameTurn: TimeInterval = 180

    public init() {}

    /// The stretches worth asking the pedometer about.
    public func activeStretches(in epochs: [Epoch]) -> [DateInterval] {
        stretches(of: epochs.filter { $0.activity >= stillThreshold })
    }

    public func stillStretches(in epochs: [Epoch]) -> [DateInterval] {
        stretches(of: epochs.filter { $0.activity < stillThreshold })
    }

    /// Minutes in a row become one stretch. Sorted here too: an interval that ends before
    /// it starts closes the app.
    private func stretches(of epochs: [Epoch]) -> [DateInterval] {
        var result: [DateInterval] = []
        for epoch in epochs.ordered() {
            let end = epoch.start.addingTimeInterval(60)
            if let last = result.last, epoch.start.timeIntervalSince(last.end) < 30 {
                result[result.count - 1] = DateInterval(start: last.start, end: end)
            } else {
                result.append(DateInterval(start: epoch.start, end: end))
            }
        }
        return result
    }

    /// `epochs` must be sorted by start; `walks` are the active stretches with steps.
    public func moves(in epochs: [Epoch], walks: [DateInterval] = []) -> [NightMove] {
        var result: [NightMove] = []
        var reference: Epoch?
        var lastTurn = Date.distantPast
        var peak = 0
        for epoch in epochs {
            peak = max(peak, epoch.peak ?? 0)
            guard epoch.activity < stillThreshold, let posture = epoch.posture else { continue }
            defer { peak = 0 }
            guard let before = reference, let old = before.posture else {
                reference = epoch
                continue
            }
            // While the wearer walks the wrist never rests, so the walk is over here.
            if walks.contains(where: { $0.start > before.start && $0.start < epoch.start }) {
                reference = epoch
                continue
            }
            if posture.angle(to: old) >= turnAngle {
                if epoch.start.timeIntervalSince(lastTurn) > sameTurn {
                    result.append(NightMove(kind: .turn, date: epoch.start, tilt: posture.tilt, roll: posture.roll))
                }
                lastTurn = epoch.start
                reference = epoch
            } else if peak >= max(old.tilt, posture.tilt) + liftAngle {
                result.append(NightMove(kind: .lift, date: epoch.start, tilt: peak, roll: posture.roll))
            }
        }
        let ups = walks.map { NightMove(kind: .up, date: $0.start, tilt: 0, roll: 0) }
        return (result + ups).sorted { $0.date < $1.date }
    }
}
