import CryptoKit
import Foundation

/// Stable per-install credentials the relay uses to authenticate this
/// device (see `relay/CONTRACT.md` → Auth). Generated once and kept in
/// the Keychain; only a SHA-256 of the secret ever reaches the server.
///
/// The secret is stored in the Generic Password class under its own
/// service name, so account removal never touches it.
nonisolated struct RelayInstallIdentity:
    Equatable,
    Sendable
{
    let installID: UUID
    /// 32 random bytes, base64url, no padding.
    let secret: String

    var authorizationHeader: String {
        "Bearer \(secret)"
    }
}

extension RelayInstallIdentity {
    /// Loads the stored identity or creates (and stores) a new one.
    /// Fails only when the Keychain is unreadable; callers treat that
    /// as "no relay this session" and retry later.
    static func loadOrCreate(
        service: String = "com.low-skilled-developers.git-mobile.relay"
    ) throws -> RelayInstallIdentity {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "install-identity",
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnData as String: kCFBooleanTrue as Any,
            kSecUseDataProtectionKeychain as String: kCFBooleanTrue as Any,
        ]

        var result: CFTypeRef?
        let loadStatus = SecItemCopyMatching(query as CFDictionary, &result)
        if loadStatus == errSecSuccess, let data = result as? Data {
            return try decode(data)
        }
        guard loadStatus == errSecItemNotFound else {
            throw RelayKeychainError(status: loadStatus)
        }

        let identity = RelayInstallIdentity(
            installID: UUID(),
            secret: Self.randomSecret()
        )
        let storage: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "install-identity",
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecUseDataProtectionKeychain as String: kCFBooleanTrue as Any,
            kSecValueData as String: try encode(identity),
        ]
        let saveStatus = SecItemAdd(storage as CFDictionary, nil)
        guard saveStatus == errSecSuccess else {
            throw RelayKeychainError(status: saveStatus)
        }
        return identity
    }

    /// Removes the identity (used when the user turns the relay off or
    /// wants a fresh install id). Missing item is fine.
    static func delete(
        service: String = "com.low-skilled-developers.git-mobile.relay"
    ) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "install-identity",
            kSecUseDataProtectionKeychain as String: kCFBooleanTrue as Any,
        ]
        SecItemDelete(query as CFDictionary)
    }

    private static func randomSecret() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func encode(
        _ identity: RelayInstallIdentity
    ) throws -> Data {
        let payload: [String: String] = [
            "installID": identity.installID.uuidString,
            "secret": identity.secret,
        ]
        return try JSONEncoder().encode(payload)
    }

    private static func decode(
        _ data: Data
    ) throws -> RelayInstallIdentity {
        let payload = try JSONDecoder().decode(
            [String: String].self,
            from: data
        )
        guard
            let rawID = payload["installID"],
            let id = UUID(uuidString: rawID),
            let secret = payload["secret"],
            !secret.isEmpty
        else {
            throw RelayKeychainError(status: errSecDecode)
        }
        return RelayInstallIdentity(installID: id, secret: secret)
    }
}

nonisolated struct RelayKeychainError: Error {
    let status: OSStatus
}

/// Secret hash the relay stores — never sent anywhere, only useful in
/// tests that verify the server never sees the raw secret.
extension RelayInstallIdentity {
    var secretSHA256Hex: String {
        SHA256.hash(data: Data(secret.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
