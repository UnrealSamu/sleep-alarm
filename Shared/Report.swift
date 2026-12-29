/// Keys of the dictionaries exchanged by the Watch and the iPhone.
enum Report {
    static let onset = "onset"
    static let detail = "detail"
    static let sentAt = "sentAt"
    /// The latest lines of the Watch diary, shown on the iPhone.
    static let diary = "diary"
    /// iPhone to Watch: when the iPhone asked the Watch to wake up.
    static let poke = "poke"
    /// iPhone to Watch: the test mode is on until this time (0 when off).
    static let testUntil = "testUntil"
    /// iPhone to Watch, with the confirmation of a report: when the alarm rings
    /// (0 when there is none) and how long to sleep. Only to be shown.
    static let alarm = "alarm"
    static let minutes = "minutes"
}
