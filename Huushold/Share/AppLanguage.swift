import Foundation
import WidgetKit

/// Huushold is in Finnish for now, whatever language the iPhone uses. English can be chosen in iOS Settings, under
/// Huushold. This is the same setting, filled in before anything is shown, so the first launch is Finnish too.
enum AppLanguage {
    static let standard = "fi"
    private static let key = "AppleLanguages"
    /// Finnish is filled in only once. After that, no choice of its own means the iPhone's language was picked.
    private static let filled = "language.filled"

    /// The app's language, where its widgets and share sheet can read it. They have settings of their own.
    private static let shared = AppGroup.url?.appending(path: "language")

    /// For the AI's instructions. What people wrote decides first, so an English question still gets an English answer.
    static var reply: String {
        let name = Locale(identifier: "en").localizedString(forLanguageCode: current)
        return "Write to the user in \(name ?? "Finnish"), unless they write in another language."
    }

    /// For short texts the app shows as its own, also when the household's notes are in another language.
    static var own: String {
        "Write in \(Locale(identifier: "en").localizedString(forLanguageCode: current) ?? "Finnish"), also when the notes or the examples here are in another language, but keep names as they are."
    }

    private static var current: String { Bundle.main.preferredLocalizations.first ?? standard }

    /// What the app was last opened in, for its widgets and share sheet.
    static var ofTheApp: String { shared.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? standard }

    /// The texts in the app's language. iOS settles the language of the widgets and the share sheet before any of
    /// their code runs.
    static var texts: Bundle {
        guard isExtension else { return .main }
        return Bundle.main.path(forResource: ofTheApp, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }
    /// For the views and dates outside the app, which otherwise follow the iPhone's language.
    static var locale: Locale {
        isExtension ? Locale(languageCode: .init(ofTheApp), languageRegion: Locale.current.region) : .current
    }
    private static var isExtension: Bool { Bundle.main.bundleURL.pathExtension == "appex" }

    /// Call before anything reads a localized text: the language is fixed at the first one.
    static func prepare() {
        guard !ProcessInfo.processInfo.arguments.contains("-AppleLanguages") else { return }
        let defaults = UserDefaults.standard
        let chosen = Bundle.main.bundleIdentifier.flatMap { defaults.persistentDomain(forName: $0)?[key] as? [String] }
        if chosen == nil, !defaults.bool(forKey: filled) {
            // The iPhone's own languages follow, as when it's chosen in Settings.
            let own = defaults.stringArray(forKey: key) ?? []
            defaults.set([standard] + own.filter { !$0.hasPrefix(standard) }, forKey: key)
        }
        defaults.set(true, forKey: filled)
        guard let shared, ofTheApp != current || !FileManager.default.fileExists(atPath: shared.path()) else { return }
        try? current.write(to: shared, atomically: true, encoding: .utf8)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
