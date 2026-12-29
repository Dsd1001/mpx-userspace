import Foundation
import Security

// The tunnel holds the key, so it is kept in the login Keychain and never in
// the preferences.
enum TunnelStore {
    private static let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "io.github.dsd1001.mpx-userspace",
        kSecAttrAccount as String: "tunnel",
    ]
    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            throw ProfileError("钥匙串：" + (SecCopyErrorMessageString(status, nil) as String? ?? "错误 \(status)"))
        }
    }
    static func load() throws -> TunnelConfig.Tunnel? {
        var query = item, found: CFTypeRef?
        query[kSecReturnData as String] = true
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return (found as? Data).flatMap { try? JSONDecoder().decode(TunnelConfig.Tunnel.self, from: $0) }
    }
    static func save(_ tunnel: TunnelConfig.Tunnel) throws {
        let value = [kSecValueData as String: try JSONEncoder().encode(tunnel)]
        let status = SecItemUpdate(item as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound { return try check(SecItemAdd(item.merging(value) { $1 } as CFDictionary, nil)) }
        try check(status)
    }
    static func delete() throws {
        let status = SecItemDelete(item as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }
}
