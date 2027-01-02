import Foundation

/// Written in the logs: the same problem can depend on the model and on the version.
enum Device {
    static let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"

    /// The code Apple gives to the model, such as "iPhone17,1" or "Watch7,5".
    static let model: String = {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }()
}
