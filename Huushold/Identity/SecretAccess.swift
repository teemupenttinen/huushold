import Foundation
import Security

/// When the OpenAI key and the linked account can be read from this iPhone's Keychain. Only while the iPhone is unlocked,
/// unless Huushold is on a watch: what's said there reaches an iPhone that's usually locked. Then it's any time after
/// the first unlock since a restart. Either way they never leave this device.
enum SecretAccess {
    private static let key = "secrets.whileLocked"

    static var whileLocked: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
    static var level: CFString {
        whileLocked ? kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly : kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    }

    /// Move a stored item to the level now in use. A locked iPhone refuses, so the app also does this when it's opened.
    static func protect(_ query: [CFString: Any]) {
        SecItemUpdate(query as CFDictionary, [kSecAttrAccessible: level] as CFDictionary)
    }
}
