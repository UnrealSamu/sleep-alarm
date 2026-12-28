/// Keys of the dictionaries exchanged by the Watch and the iPhone.
enum Report {
    static let onset = "onset"
    static let detail = "detail"
    static let sentAt = "sentAt"
    /// The latest lines of the Watch diary, shown on the iPhone.
    static let diary = "diary"
    /// iPhone to Watch: when the iPhone asked the Watch to wake up.
    static let poke = "poke"
}
