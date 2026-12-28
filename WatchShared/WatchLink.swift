import Foundation
import WatchConnectivity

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

    /// Sent twice on purpose: the message is immediate but is lost if we get suspended,
    /// the queue survives. The iPhone ignores the second copy.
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
        session.transferUserInfo(payload)
        if night.onset != nil {
            session.sendMessage(payload, replyHandler: nil, errorHandler: { _ in })
        }
    }

    private func received(_ payload: [String: Any]) {
        guard let sent = payload[Report.poke] as? Double else { return }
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
