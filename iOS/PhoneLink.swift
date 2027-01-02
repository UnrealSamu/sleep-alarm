import SleepCore
import UIKit
import WatchConnectivity

final class PhoneLink: NSObject, WCSessionDelegate {
    private let service: AlarmService
    /// To tell whether a report started the app.
    private let startedAt = Date.now

    init(service: AlarmService) {
        self.service = service
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// What the Watch shows about the alarm.
    @MainActor
    static func status(of service: AlarmService) -> [String: Any] {
        [
            Report.ready: service.enabled && service.isAuthorized,
            Report.alarm: service.alarmDate?.timeIntervalSince1970 ?? 0,
            Report.minutes: service.minutes,
            Report.testAlarm: service.testAlarmDate?.timeIntervalSince1970 ?? 0,
            Report.stopped: service.stoppedAt?.timeIntervalSince1970 ?? 0,
        ]
    }

    /// `done` is called when the report has been used, so a confirmed one is really safe.
    private func handle(_ payload: [String: Any], via channel: String, done: @escaping () -> Void = {}) {
        func date(_ key: String) -> Date? { (payload[key] as? Double).map(Date.init(timeIntervalSince1970:)) }
        let sentAt = date(Report.sentAt) ?? .now
        let report = WatchReport(
            onset: date(Report.onset), upTo: date(Report.upTo), sentAt: sentAt,
            detail: payload[Report.detail] as? String ?? "?",
            diary: payload[Report.diary] as? String, problem: payload[Report.problem] as? String)
        let fresh = Date.now.timeIntervalSince(startedAt) < 5 ? ", app riavviata" : ""
        let delay = Int(Date.now.timeIntervalSince(sentAt))
        Task { @MainActor in
            let app = UIApplication.shared
            let state = app.isProtectedDataAvailable ? "sbloccato" : "bloccato"
            let token = app.beginBackgroundTask()
            if let stopped = date(Report.stopped), let steps = payload[Report.steps] as? Int {
                await service.receive(steps: steps, since: stopped)
            }
            await service.receive(report, route: "\(channel), ritardo \(delay)s, iPhone \(state)\(fresh)")
            done()
            app.endBackgroundTask(token)
        }
    }

    func session(
        _ session: WCSession, didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        handle(message, via: "messaggio") {
            Task { @MainActor in replyHandler(Self.status(of: self.service)) }
        }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo, via: "coda")
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext[Report.moves] as? Data,
              let moves = try? JSONDecoder().decode(NightMoves.self, from: data) else { return }
        Task { @MainActor in service.receive(moves) }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
