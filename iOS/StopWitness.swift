import AVFoundation
import CoreMotion
import UIKit

/// What the iPhone can tell about the moment the alarm was stopped. iOS does not say who
/// stopped it, nor on which device: these are only clues.
@MainActor
enum StopWitness {
    static var state: String {
        let app = UIApplication.shared
        let place = switch app.applicationState {
        case .active: "app aperta"
        case .inactive: "app coperta"
        default: "app in sfondo"
        }
        let route = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portName).joined(separator: ", ")
        return "iPhone \(app.isProtectedDataAvailable ? "sbloccato" : "bloccato"), \(place), "
            + "uscita audio \(route.isEmpty ? "sconosciuta" : route)"
    }

    /// In the hand the iPhone moves a little all the time, on a table it does not.
    static func motion() async -> String {
        let manager = CMMotionManager()
        guard manager.isAccelerometerAvailable else { return "movimento non disponibile" }
        manager.accelerometerUpdateInterval = 0.05
        manager.startAccelerometerUpdates()
        defer { manager.stopAccelerometerUpdates() }
        var lengths: [Double] = []
        var flat = 0.0
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(100))
            guard let a = manager.accelerometerData?.acceleration else { continue }
            lengths.append((a.x * a.x + a.y * a.y + a.z * a.z).squareRoot())
            flat += abs(a.z)
        }
        guard lengths.count >= 10 else { return "movimento non letto" }
        let count = Double(lengths.count)
        let mean = lengths.reduce(0, +) / count
        let spread = (lengths.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / count).squareRoot()
        let tilt = Int((acos(min(1, flat / count / max(mean, 0.01))) * 180 / .pi).rounded())
        return "movimento \(String(format: "%.1f", spread * 1000)) millesimi di g, inclinato di \(tilt)°"
    }
}
