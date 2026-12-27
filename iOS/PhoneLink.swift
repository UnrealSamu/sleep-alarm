import UIKit
import WatchConnectivity

final class PhoneLink: NSObject, WCSessionDelegate {
    private let service: AlarmService

    init(service: AlarmService) {
        self.service = service
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func handle(_ payload: [String: Any], via channel: String) {
        let onset = (payload[Report.onset] as? Double).map(Date.init(timeIntervalSince1970:))
        let detail = payload[Report.detail] as? String ?? "?"
        let sentAt = payload[Report.sentAt] as? Double
        let delay = sentAt.map { Int(Date.now.timeIntervalSince1970 - $0) } ?? -1
        Task { @MainActor in
            let app = UIApplication.shared
            let state = app.isProtectedDataAvailable ? "sbloccato" : "bloccato"
            let token = app.beginBackgroundTask()
            await service.receive(onset: onset, detail: "\(detail) [\(channel), ritardo \(delay)s, iPhone \(state)]").value
            app.endBackgroundTask(token)
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message, via: "messaggio")
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo, via: "coda")
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
