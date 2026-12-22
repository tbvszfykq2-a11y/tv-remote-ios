import Foundation
import CryptoKit
import Security

/// Trust-on-first-use pinning for the TV's self-signed certificate.
///
/// The TV ships a self-signed cert that no system root can vouch for, and
/// `NSAllowsArbitraryLoads` alone does not make TLS work for `wss`. We pin the
/// leaf certificate's SHA-256 per host: first connect pins, later connects must
/// match, and a mismatch fails loudly instead of silently trusting whatever is
/// answering on that IP.
enum PinStore {
    private static let prefix = "pin."

    private static func fingerprint(of cert: SecCertificate) -> String {
        let der = SecCertificateCopyData(cert) as Data
        return SHA256Hex.of(der)
    }

    static func isPinned(host: String) -> Bool {
        UserDefaults.standard.string(forKey: prefix + host) != nil
    }

    static func matches(host: String, cert: SecCertificate) -> Bool {
        guard let pin = UserDefaults.standard.string(forKey: prefix + host) else { return true }
        return pin == fingerprint(of: cert)
    }

    static func pin(host: String, cert: SecCertificate) {
        UserDefaults.standard.set(fingerprint(of: cert), forKey: prefix + host)
    }

    static func reset(host: String) {
        UserDefaults.standard.removeObject(forKey: prefix + host)
    }

    /// Short, human-comparable form for the settings screen.
    static func display(host: String) -> String? {
        guard let pin = UserDefaults.standard.string(forKey: prefix + host) else { return nil }
        return String(pin.prefix(16))
    }
}

/// Minimal SHA-256. CryptoKit ships with the OS on iOS 13+, so this is a thin
/// wrapper rather than a hand-rolled digest.
enum SHA256Hex {
    static func of(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Token storage. Secrets belong in the Keychain, not UserDefaults.
enum TokenStore {
    private static let service = "com.hermes.tvremote.tvtoken"

    private static func query(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func token(for host: String) -> String? {
        var q = query(host)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String, for host: String) {
        let data = Data(value.utf8)
        // `token(for:)` would otherwise be shadowed by the `token` parameter.
        if token(for: host) != nil {
            SecItemUpdate(query(host) as CFDictionary,
                          [kSecValueData as String: data] as CFDictionary)
        } else {
            var q = query(host)
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(q as CFDictionary, nil)
        }
    }

    static func clear(for host: String) {
        SecItemDelete(query(host) as CFDictionary)
    }
}
