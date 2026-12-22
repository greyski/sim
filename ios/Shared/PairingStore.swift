import Foundation
import os
import Security
import SIMCore

/// The pairing, kept in the Keychain in a group the notification extension
/// shares, so it can open the pushes the Mac sealed.
enum PairingStore {
    /// The app's own keychain group, where the pairing has always been kept.
    /// Nil in builds signed without a team, which use their default group.
    private static var group: String? {
        guard let prefix = Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String,
              !prefix.isEmpty, !prefix.hasPrefix("$") else { return nil }
        return prefix + "io.github.greyski.sim.phone"
    }

    private static var query: [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "io.github.greyski.sim.phone",
            kSecAttrAccount as String: "pairing",
        ]
        if let group { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    static func load() -> Pairing? {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return try? JSONDecoder().decode(Pairing.self, from: d)
    }

    static func save(_ p: Pairing) {
        guard let d = try? JSONEncoder().encode(p) else { return }
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = d
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(q as CFDictionary, nil)
        if status != errSecSuccess {
            Logger().error("pairing not saved: \(status)")
        }
    }

    static func clear() {
        SecItemDelete(query as CFDictionary)
    }
}
