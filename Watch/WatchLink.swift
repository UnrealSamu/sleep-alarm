import Foundation
import SleepCore
import WatchConnectivity
import WidgetKit

/// Set from the queue WatchConnectivity uses for its replies.
private final class Confirmation: @unchecked Sendable {
    private let lock = NSLock()
    private var received = false

    func confirm() { lock.withLock { received = true } }
    var isReceived: Bool { lock.withLock { received } }
}

final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()

    func activate() {
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Waits (at most 3 seconds) until the link is up and what the iPhone sent has been received.
    func settle() async {
        let session = WCSession.default
        for _ in 0..<30 where session.activationState != .activated || session.hasContentPending {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Sent twice on purpose: the message can wake the iPhone app and is confirmed,
    /// the queue survives if we get suspended. The iPhone ignores the second copy.
    /// Returns only after the delivery (at most 10 seconds): a report still on its way
    /// when the app is suspended stays on the watch until the next wake.
    func send(_ night: NightResult) async {
        await settle()
        let session = WCSession.default
        guard session.activationState == .activated else {
            Diary.add("collegamento con l'iPhone non riuscito")
            return
        }
        var payload: [String: Any] = [
            Report.detail: night.detail, Report.sentAt: Date.now.timeIntervalSince1970,
            Report.diary: Diary.recent,
        ]
        if let onset = night.onset { payload[Report.onset] = onset.timeIntervalSince1970 }
        if let upTo = night.upTo { payload[Report.upTo] = upTo.timeIntervalSince1970 }
        if let problem = night.problem { payload[Report.problem] = problem }
        // Before the delivery, so that it can still stop the alarm from ringing again.
        if let stopped = Self.stoppedAt {
            let steps = await Steps.count(from: stopped, to: .now)
            payload[Report.stopped] = stopped.timeIntervalSince1970
            payload[Report.steps] = steps
            Diary.add("passi dopo la sveglia fermata alle \(Diary.time(stopped)): \(steps)")
        }
        let start = Date.now
        let confirmation = Confirmation()
        let transfer = session.transferUserInfo(payload)
        session.sendMessage(payload, replyHandler: { reply in
            Self.save(status: reply)
            confirmation.confirm()
        }, errorHandler: { _ in })
        while !confirmation.isReceived && transfer.isTransferring
            && Date.now.timeIntervalSince(start) < 10 && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
        }
        let seconds = String(format: "%.1f", Date.now.timeIntervalSince(start))
        if confirmation.isReceived {
            Diary.add("risposta CONSEGNATA all'iPhone in \(seconds) s")
        } else if !transfer.isTransferring {
            Diary.add("risposta partita verso l'iPhone in \(seconds) s")
        } else {
            Diary.add("risposta NON ancora consegnata dopo \(seconds) s, resta in coda")
        }
    }

    /// Only the latest movements matter, so they replace the ones not delivered yet and
    /// never wait in the queue of the reports.
    func send(_ moves: NightMoves) {
        guard WCSession.default.activationState == .activated,
              let data = try? JSONEncoder().encode(moves) else { return }
        try? WCSession.default.updateApplicationContext([Report.moves: data])
    }

    /// The alarm was stopped and is going to ring again, unless the wearer is up.
    static var stoppedAt: Date? {
        let stopped = Date(timeIntervalSince1970: Store.defaults.double(forKey: Report.stopped))
        return (0..<RingAgain.delay).contains(Date.now.timeIntervalSince(stopped)) ? stopped : nil
    }

    /// What the iPhone says about the alarm. The icon shows it too, so it is redrawn
    /// when something changes.
    private static func save(status: [String: Any]) {
        guard let ready = status[Report.ready] as? Bool, let alarm = status[Report.alarm] as? Double,
              let minutes = status[Report.minutes] as? Int else { return }
        let test = status[Report.testAlarm] as? Double ?? 0
        // Also compared with what the icon last asked watchOS to draw, in case watchOS skipped an update.
        let expected = alarm > Date.now.timeIntervalSince1970 ? alarm : 0
        let changed = ready != Store.isReady || alarm != Store.defaults.double(forKey: Report.alarm)
            || test != Store.defaults.double(forKey: Report.testAlarm)
            || expected != Store.defaults.double(forKey: Store.iconAlarmKey)
        Store.defaults.set(ready, forKey: Report.ready)
        Store.defaults.set(alarm, forKey: Report.alarm)
        Store.defaults.set(minutes, forKey: Report.minutes)
        Store.defaults.set(test, forKey: Report.testAlarm)
        Store.defaults.set(status[Report.stopped] as? Double ?? 0, forKey: Report.stopped)
        guard changed else { return }
        let shown = alarm > Date.now.timeIntervalSince1970 ? Diary.time(Date(timeIntervalSince1970: alarm)) : "nessuna"
        Diary.add("dall'iPhone: sveglia \(shown)\(test > 0 ? ", prova" : ""), icona da aggiornare")
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func received(_ payload: [String: Any]) {
        Self.save(status: payload)
        guard let sent = payload[Report.poke] as? Double else { return }
        Store.defaults.set(payload[Report.testUntil] as? Double ?? 0, forKey: Report.testUntil)
        Diary.add("chiamata dall'iPhone, partita alle \(Diary.time(Date(timeIntervalSince1970: sent)))")
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        received(userInfo)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        received(applicationContext)
    }
}
