import Foundation

/// The movement of the wrist around the moment the alarm was stopped, in steps of 5 seconds:
/// it tells whether the arm moved before the stop. The Watch vibrates too, and the other
/// hand may have stopped the alarm, so it is a clue and not a proof.
public struct StopTrace: Sendable {
    public static let step: TimeInterval = 5
    /// Half seconds in a step. A flick of the wrist can silence the alarm too, and is over in
    /// about a second: the mean of a whole step hides it. Its speed tells it from reaching for
    /// the iPhone.
    private static let halves = 10
    /// Before and after the stop.
    public static let margin: TimeInterval = 40

    private struct Slot: Sendable {
        var n = 0.0, sum = 0.0, squares = 0.0
        var x = 0.0, y = 0.0, z = 0.0

        mutating func add(x ax: Double, y ay: Double, z az: Double) {
            let length = (ax * ax + ay * ay + az * az).squareRoot()
            n += 1
            sum += length
            squares += length * length
            x += ax
            y += ay
            z += az
        }
    }
    private var slots = [Slot](repeating: Slot(), count: Int(2 * margin / step))
    private var short = [Slot](repeating: Slot(), count: Int(2 * margin / step) * halves)

    public init() {}

    /// `offset` is in seconds from the stop, negative before it.
    public mutating func add(offset: TimeInterval, x: Double, y: Double, z: Double) {
        let index = Int(((offset + Self.margin) / Self.step * Double(Self.halves)).rounded(.down))
        guard short.indices.contains(index) else { return }
        short[index].add(x: x, y: y, z: z)
        slots[index / Self.halves].add(x: x, y: y, z: z)
    }

    public var isEmpty: Bool { slots.allSatisfy { $0.n == 0 } }

    /// For each step the movement in thousandths of g, how far the arm turned since the step
    /// before, and the widest turn from one half second to the next, such as "-5s: 120/35°/80°".
    /// "?" where there is no data.
    public var text: String {
        slots.indices.map { index in
            let start = Int(Double(index) * Self.step - Self.margin)
            let label = "\(start < 0 ? "" : "+")\(start)s: "
            let slot = slots[index]
            guard slot.n > 0 else { return label + "?" }
            let mean = slot.sum / slot.n
            let movement = max(0, slot.squares / slot.n - mean * mean).squareRoot()
            let turn = index > 0 ? Self.angle(slots[index - 1], slot) : nil
            let first = index * Self.halves
            let widest = (max(first, 1)..<(first + Self.halves)).compactMap { Self.angle(short[$0 - 1], short[$0]) }.max()
            func degrees(_ angle: Int?) -> String { angle.map { "\($0)°" } ?? "?" }
            return label + "\(Int((movement * 1000).rounded()))/\(degrees(turn))/\(degrees(widest))"
        }
        .joined(separator: ", ")
    }

    private static func angle(_ a: Slot, _ b: Slot) -> Int? {
        let lengths = ((a.x * a.x + a.y * a.y + a.z * a.z) * (b.x * b.x + b.y * b.y + b.z * b.z)).squareRoot()
        guard lengths > 0 else { return nil }
        let cosine = (a.x * b.x + a.y * b.y + a.z * b.z) / lengths
        return Int((acos(min(1, max(-1, cosine))) * 180 / .pi).rounded())
    }
}
