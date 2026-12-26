import Foundation
import Security

/// Passwords typed in Settings. Everything else there is in UserDefaults, which other apps and
/// backups can read.
enum Keychain {
    private static let service = "com.khulegu.swifttorrent"

    private static func query(_ item: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: item]
    }

    #if DEBUG
    /// QBT_MEMORY_KEYCHAIN=1 keeps passwords in memory, so that tests leave the real keychain alone.
    private static let usesMemory = ProcessInfo.processInfo.environment["QBT_MEMORY_KEYCHAIN"] != nil
    private static var memory: [String: String] = [:]
    #endif

    static func password(_ item: String) -> String? {
        #if DEBUG
        if usesMemory { return memory[item] }
        #endif
        var query = query(item)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// An empty password removes the item.
    static func setPassword(_ password: String, for item: String) {
        #if DEBUG
        if usesMemory { memory[item] = password.isEmpty ? nil : password; return }
        #endif
        SecItemDelete(query(item) as CFDictionary)
        guard !password.isEmpty else { return }
        var new = query(item)
        new[kSecValueData] = Data(password.utf8)
        SecItemAdd(new as CFDictionary, nil)
    }
}
