import AVFoundation
import UIKit
import WatchConnectivity

/// Started at night by the Shortcuts automation. Calls the Watch: a transfer from the
/// iPhone wakes the Watch app in the background. Normally that is all, and the answer
/// starts the iPhone app again. Being tested: the morning automation still uses the old
/// way, silent audio and a call every 15 minutes until the alarm is settled.
@MainActor
final class PhonePulse {
    private let service: AlarmService
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var startedAt: Date?
    private var lastAsked = Date.distantPast
    private var observers: [NSObjectProtocol] = []

    init(service: AlarmService) {
        self.service = service
        observe(AVAudioSession.interruptionNotification)
        observe(AVAudioSession.mediaServicesWereResetNotification)
        observe(UIApplication.didBecomeActiveNotification)
    }

    /// The automation at 6:00 is the safety net of the one at 4:00.
    private var needsAudio: Bool { (5..<8).contains(Calendar.current.component(.hour, from: .now)) }

    /// Returns after the first answer of the Watch, or after 25 seconds, before iOS
    /// stops the automation.
    func start() async {
        let state = UIApplication.shared.isProtectedDataAvailable ? "sbloccato" : "bloccato"
        // Also an alarm that looks settled may have been set for a doze, but one call is enough.
        let withAudio = needsAudio && service.reasonNotToCall == nil
        service.automationStarted()
        service.note("AVVIO AUTOMATICO \(withAudio ? "con" : "senza") audio, iPhone \(state)")
        if let reason = service.reasonForNoAlarm { return service.note(reason) }
        let began = Date.now
        holdInBackground()
        if withAudio {
            startedAt = began
            keepAlive()
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.beat() }
            }
        }
        // The link is still coming up when the app has just been launched.
        for _ in 0..<50 where WCSession.default.activationState != .activated {
            try? await Task.sleep(for: .milliseconds(100))
        }
        let before = service.lastSync
        call()
        while service.lastSync == before && Date.now.timeIntervalSince(began) < 25 {
            try? await Task.sleep(for: .milliseconds(250))
        }
        let audio = !withAudio ? "non usato" : player?.isPlaying == true ? "attivo" : "FERMO"
        let seconds = Int(Date.now.timeIntervalSince(began))
        service.note(service.lastSync == before
            ? "ancora nessuna risposta dopo \(seconds) s, audio \(audio)"
            : "risposta ricevuta dopo \(seconds) s, audio \(audio)")
        await service.finish()
        if startedAt != nil, let reason = service.reasonNotToCall { stop(reason) }
    }

    /// The app was opened in the morning: asks for what is still missing. The alarm, if the
    /// automations did not start, the movements up to it, and those around the stop.
    func appOpened() async {
        guard service.needsReport || service.needsMoves || service.needsTrace,
              Date.now.timeIntervalSince(lastAsked) > 60 else { return }
        lastAsked = .now
        for _ in 0..<50 where WCSession.default.activationState != .activated {
            try? await Task.sleep(for: .milliseconds(100))
        }
        call()
    }

    /// The alarm was stopped: the Watch starts looking for the moment the user gets up.
    func alarmStopped(_ id: UUID?, at stoppedAt: Date, state: String) async {
        service.stopped(id, at: stoppedAt, state: state)
        holdInBackground()
        for _ in 0..<50 where WCSession.default.activationState != .activated {
            try? await Task.sleep(for: .milliseconds(100))
        }
        call()
        // Last, because it takes 3 seconds.
        let motion = await StopWitness.motion()
        service.note("iPhone subito dopo lo stop: \(motion)")
    }

    /// Extra time from iOS, so that the call can leave. iOS ends it by itself.
    private func holdInBackground() {
        var token = UIBackgroundTaskIdentifier.invalid
        token = UIApplication.shared.beginBackgroundTask {
            UIApplication.shared.endBackgroundTask(token)
        }
    }

    private func stop(_ reason: String) {
        timer?.invalidate()
        timer = nil
        startedAt = nil
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false)
        service.note("fine delle chiamate: \(reason)")
    }

    private func observe(_ name: Notification.Name) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.keepAlive() }
        })
    }

    private func beat() {
        guard let startedAt else { return }
        if let reason = service.reasonNotToCall { return stop(reason) }
        if service.hasRung(since: startedAt) { return stop("la sveglia è suonata") }
        // An onset is looked for until 8:00: later calls would find nothing new.
        if Date.now.timeIntervalSince(startedAt) > 4 * 3600 { return stop("passate 4 ore") }
        keepAlive()
        call()
    }

    /// A single call, also used by the button of the test section.
    func call() {
        let session = WCSession.default
        guard session.activationState == .activated else {
            service.note("chiamata al Watch non riuscita: collegamento spento")
            return
        }
        // With the status, because the context below replaces the one sent before.
        var payload = PhoneLink.status(of: service)
        payload[Report.poke] = Date.now.timeIntervalSince1970
        payload[Report.testUntil] = service.testUntil.timeIntervalSince1970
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
        guard startedAt != nil, player?.isPlaying != true else { return }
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
