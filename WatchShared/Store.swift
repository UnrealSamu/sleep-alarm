import Foundation

/// Storage shared by the Watch app and its complication. The installer grants both
/// the group "group.<iPhone bundle id>"; without it each one keeps its own data.
enum Store {
    static let groupID: String = {
        let id = Bundle.main.bundleIdentifier ?? ""
        return "group." + (id.components(separatedBy: ".watchkitapp").first ?? id)
    }()

    static let isShared =
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil

    static let defaults: UserDefaults =
        (isShared ? UserDefaults(suiteName: groupID) : nil) ?? .standard

    static let appOpenedKey = "appOpened"
    /// The alarm in the last drawing the icon gave to watchOS, 0 when there was none.
    static let iconAlarmKey = "iconAlarm"

    /// False when the iPhone said that no alarm can ring.
    static var isReady: Bool { defaults.object(forKey: Report.ready) as? Bool ?? true }

    /// How many times each route woke us without the user touching anything.
    enum Counter: String {
        case system = "wakeCount"
        case phone = "phoneWakeCount"
        case icon = "iconWakeCount"

        var value: Int { Store.defaults.integer(forKey: rawValue) }
        var last: Date? { Store.defaults.object(forKey: rawValue + "Last") as? Date }

        func increment() {
            Store.defaults.set(value + 1, forKey: rawValue)
            Store.defaults.set(Date.now, forKey: rawValue + "Last")
        }
    }
}
