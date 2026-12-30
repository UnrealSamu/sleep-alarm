import UIKit
import WatchConnectivity

final class PhoneLink: NSObject, WCSessionDelegate {
    private let service: AlarmService
    /// To tell whether a report started the app.
    private let startedAt = Date.now
    /// The Watch sends every report twice, by message and by queue.
    private var handled: [Double] = []

    init(service: AlarmService) {
        self.service = service
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// `done` is called when the report has been used, so a confirmed one is really safe.
    private func handle(_ payload: [String: Any], via channel: String, done: @escaping () -> Void = {}) {
        let onset = (payload[Report.onset] as? Double).map(Date.init(timeIntervalSince1970:))
        let detail = payload[Report.detail] as? String ?? "?"
        let diary = payload[Report.diary] as? String
        let sentAt = payload[Report.sentAt] as? Double
        if let sentAt {
            guard !handled.contains(sentAt) else { return done() }
            handled = Array((handled + [sentAt]).suffix(50))
        }
        let fresh = Date.now.timeIntervalSince(startedAt) < 5 ? ", app riavviata" : ""
        let delay = sentAt.map { Int(Date.now.timeIntervalSince1970 - $0) } ?? -1
        Task { @MainActor in
            let app = UIApplication.shared
            let state = app.isProtectedDataAvailable ? "sbloccato" : "bloccato"
            let token = app.beginBackgroundTask()
            await service.receive(
                onset: onset, detail: "\(detail) [\(channel), ritardo \(delay)s, iPhone \(state)\(fresh)]", diary: diary).value
            done()
            app.endBackgroundTask(token)
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message, via: "messaggio")
    }

    func session(
        _ session: WCSession, didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        handle(message, via: "messaggio") {
            Task { @MainActor in
                replyHandler([
                    Report.alarm: self.service.alarmDate?.timeIntervalSince1970 ?? 0,
                    Report.minutes: self.service.minutes,
                ])
            }
        }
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
