import Foundation

/// The folder the app shares with its widgets and its share sheet.
enum AppGroup {
    static let url: URL? = (Bundle.main.object(forInfoDictionaryKey: "HuusholdAppGroup") as? String)
        .flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
}
