import WatchConnectivity

final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()

    func activate() {
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// A message can wake the iPhone app; the queue is the fallback.
    func send(onset: Date?, detail: String) async {
        let session = WCSession.default
        // Activation is asynchronous after a background launch.
        for _ in 0..<20 where session.activationState != .activated {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard session.activationState == .activated else { return }

        var payload: [String: Any] = [Report.detail: detail, Report.sentAt: Date.now.timeIntervalSince1970]
        if let onset { payload[Report.onset] = onset.timeIntervalSince1970 }

        if onset == nil {
            session.transferUserInfo(payload)
        } else {
            session.sendMessage(payload, replyHandler: nil) { _ in
                session.transferUserInfo(payload)
            }
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
}
