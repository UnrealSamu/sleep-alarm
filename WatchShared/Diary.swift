import Foundation

/// What happened on the watch, newest first, so that a missing wake can be explained.
enum Diary {
    static let key = "diary"
    private static let lock = NSLock()

    static func add(_ text: String) {
        lock.lock()
        defer { lock.unlock() }
        let old = Store.defaults.string(forKey: key)?.split(separator: "\n").map(String.init) ?? []
        let day = Date.now.formatted(.dateTime.day().month(.twoDigits))
        let line = "\(day) \(time(.now))  \(text)"
        Store.defaults.set(([line] + old).prefix(150).joined(separator: "\n"), forKey: key)
    }

    /// Short enough for one transfer to the iPhone (limit about 65 KB).
    static var recent: String {
        (Store.defaults.string(forKey: key) ?? "").split(separator: "\n").prefix(100).joined(separator: "\n")
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
