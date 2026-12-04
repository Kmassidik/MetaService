import Crypto
#if canImport(CommonCrypto)
import CommonCrypto
#endif
import _CryptoExtras
import Foundation
import MSCore

/// The operator password, kept as a salted PBKDF2-HMAC-SHA256 hash (the same scheme the MAAS panel uses). The password itself is never stored.
public enum PasswordHash {
    public static let iterations = 120_000
    public static let saltBytes = 16
    public static let minLength = 8
    /// A panel reachable from the internet has only its password in the way, so it asks for more.
    public static let minLengthPublic = 12
    public static func minimumLength(publicSite: Bool) -> Int { publicSite ? minLengthPublic : minLength }
    public static let maxLength = 200

    /// Same PBKDF2-HMAC-SHA256 on both platforms, so hashes written on one OS verify on the other.
    public static func derive(password: String, salt: Data, iterations: Int) -> Data {
        #if canImport(CommonCrypto)
        let secret = Array(password.utf8), saltList = [UInt8](salt)
        var out = [UInt8](repeating: 0, count: 32)
        _ = secret.withUnsafeBufferPointer { secretPointer in
            saltList.withUnsafeBufferPointer { saltPointer in
                secretPointer.baseAddress!.withMemoryRebound(to: CChar.self, capacity: max(secret.count, 1)) { chars in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), chars, secret.count, saltPointer.baseAddress, saltList.count,
                                         CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations), &out, out.count)
                }
            }
        }
        return Data(out)
        #else
        let passwordBytes = Array(password.utf8)
        let saltList = Array(salt)
        let key = try! KDF.Insecure.PBKDF2.deriveKey(from: passwordBytes, salt: saltList,
                                                     using: .sha256,
                                                     outputByteCount: 32,
                                                     unsafeUncheckedRounds: iterations)
        return Data(key.withUnsafeBytes { Data($0) })
        #endif
    }

    public static func randomSalt() -> Data {
        Data((0..<saltBytes).map { _ in UInt8.random(in: 0...255) })
    }

    /// True when the password produces the stored hash. The comparison does not stop at the first different byte.
    public static func matches(password: String, salt: Data, iterations: Int, expected: Data) -> Bool {
        let got = derive(password: password, salt: salt, iterations: iterations)
        guard got.count == expected.count else { return false }
        return zip(got, expected).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }
}
