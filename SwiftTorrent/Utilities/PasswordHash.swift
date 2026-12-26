import CommonCrypto
import Foundation

/// Passwords that are only ever compared, never read back: the interface lock and web access.
/// The same form as qBittorrent's: salt and PBKDF2-SHA512, in base64.
enum PasswordHash {
    static func make(_ password: String) -> String {
        var salt = Data(count: 16)
        _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        return salt.base64EncodedString() + ":" + derive(password, salt).base64EncodedString()
    }

    static func matches(_ password: String, _ stored: String) -> Bool {
        let parts = stored.split(separator: ":").map { Data(base64Encoded: String($0)) }
        guard parts.count == 2, let salt = parts[0], let hash = parts[1] else { return false }
        let candidate = derive(password, salt)
        // Every byte is looked at, so the time taken says nothing about where they differ.
        return candidate.count == hash.count && zip(candidate, hash).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private static func derive(_ password: String, _ salt: Data) -> Data {
        var key = Data(count: 64)
        let bytes = Array(password.utf8CString.dropLast())
        _ = key.withUnsafeMutableBytes { key in
            salt.withUnsafeBytes { salt in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), bytes, bytes.count, salt.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), 100_000, key.bindMemory(to: UInt8.self).baseAddress, 64)
            }
        }
        return key
    }
}
