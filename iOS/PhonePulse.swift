import AVFoundation
import UIKit
import WatchConnectivity

/// Keeps the iPhone app running with silent audio and calls the Watch every
/// 15 minutes: a transfer from the iPhone wakes the Watch app in the background.
@MainActor
final class PhonePulse {
    private let service: AlarmService
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    init(service: AlarmService) {
        self.service = service
        observe(AVAudioSession.interruptionNotification)
        observe(AVAudioSession.mediaServicesWereResetNotification)
        observe(UIApplication.didBecomeActiveNotification)
        keepAlive()
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.beat() }
        }
    }

    private func observe(_ name: Notification.Name) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.keepAlive() }
        })
    }

    private func beat() {
        keepAlive()
        guard service.enabled else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            service.note("chiamata al Watch non riuscita: collegamento spento")
            return
        }
        let payload: [String: Any] = [Report.poke: Date.now.timeIntervalSince1970]
        let waiting = session.outstandingUserInfoTransfers.contains { $0.userInfo[Report.poke] != nil }
        if waiting {
            // The previous call is still queued: try the other channel, which keeps only the latest.
            try? session.updateApplicationContext(payload)
        } else {
            session.transferUserInfo(payload)
        }
        service.note("chiamata al Watch\(waiting ? " (la precedente è ancora in attesa)" : "")")
    }

    /// Mixed with other audio, so it never stops music or videos.
    private func keepAlive() {
        guard service.enabled else {
            player?.stop()
            return
        }
        if player?.isPlaying == true { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
            try AVAudioSession.sharedInstance().setActive(true)
            let player = try AVAudioPlayer(data: Self.silence)
            player.numberOfLoops = -1
            let started = player.play()
            self.player = player
            if !started { service.note("l'iPhone non resta sveglio: audio non partito") }
        } catch {
            service.note("l'iPhone non resta sveglio: \(error.localizedDescription)")
        }
    }

    /// Ten seconds of silence as a WAV file: 8 kHz, mono, 16 bit.
    private static let silence: Data = {
        let rate: UInt32 = 8000
        let size: UInt32 = rate * 2 * 10
        var data = Data()
        func text(_ s: String) { data.append(contentsOf: s.utf8) }
        func number<T: FixedWidthInteger>(_ n: T) {
            withUnsafeBytes(of: n.littleEndian) { data.append(contentsOf: $0) }
        }
        text("RIFF"); number(36 + size); text("WAVE")
        text("fmt "); number(UInt32(16)); number(UInt16(1)); number(UInt16(1))
        number(rate); number(rate * 2); number(UInt16(2)); number(UInt16(16))
        text("data"); number(size)
        data.append(Data(count: Int(size)))
        return data
    }()
}
