import Foundation

/// The movement of the wrist around the moment the alarm was stopped, in steps of 5 seconds:
/// it tells whether the arm moved before the stop. The Watch vibrates too, and the other
/// hand may have stopped the alarm, so it is a clue and not a proof.
public struct StopTrace: Sendable {
    public static let step: TimeInterval = 5
    /// Before and after the stop.
    public static let margin: TimeInterval = 40

    private struct Slot: Sendable {
        var n = 0.0, sum = 0.0, squares = 0.0
        var x = 0.0, y = 0.0, z = 0.0
    }
    private var slots = [Slot](repeating: Slot(), count: Int(2 * margin / step))

    public init() {}

    /// `offset` is in seconds from the stop, negative before it.
    public mutating func add(offset: TimeInterval, x: Double, y: Double, z: Double) {
        let index = Int(((offset + Self.margin) / Self.step).rounded(.down))
        guard slots.indices.contains(index) else { return }
        let length = (x * x + y * y + z * z).squareRoot()
        slots[index].n += 1
        slots[index].sum += length
        slots[index].squares += length * length
        slots[index].x += x
        slots[index].y += y
        slots[index].z += z
    }

    public var isEmpty: Bool { slots.allSatisfy { $0.n == 0 } }

    /// For each step the movement in thousandths of g and how far the arm turned since the
    /// step before, such as "-5s: 120/35°". "?" where there is no data.
    public var text: String {
        slots.indices.map { index in
            let start = Int(Double(index) * Self.step - Self.margin)
            let label = "\(start < 0 ? "" : "+")\(start)s: "
            let slot = slots[index]
            guard slot.n > 0 else { return label + "?" }
            let mean = slot.sum / slot.n
            let movement = max(0, slot.squares / slot.n - mean * mean).squareRoot()
            let turn = index > 0 ? Self.angle(slots[index - 1], slot) : nil
            return label + "\(Int((movement * 1000).rounded()))/\(turn.map { "\($0)°" } ?? "?")"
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
