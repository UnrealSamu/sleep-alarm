import Foundation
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
        guard WCSession.isSupported() else { return }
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
        guard WCSession.isSupported() else {
            Diary.add("collegamento con l'iPhone non permesso qui")
            return
        }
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
        let start = Date.now
        let confirmation = Confirmation()
        let transfer = session.transferUserInfo(payload)
        session.sendMessage(payload, replyHandler: { reply in
            if let minutes = reply[Report.minutes] as? Int { Store.defaults.set(minutes, forKey: Report.minutes) }
            if let alarm = reply[Report.alarm] as? Double, alarm != Store.defaults.double(forKey: Report.alarm) {
                Store.defaults.set(alarm, forKey: Report.alarm)
                // The icon on the watch face shows the time of the alarm.
                WidgetCenter.shared.reloadAllTimelines()
            }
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

    private func received(_ payload: [String: Any]) {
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
