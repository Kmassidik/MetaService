#if canImport(Security)
import Security
#endif
import Foundation

/// Cryptographically secure random bytes, on any platform: Security framework on
/// macOS, the system generator elsewhere. Every token and key starts here.
public enum RandomBytes {
    public static func fill(_ buffer: inout [UInt8]) {
        #if canImport(Security)
        let status = SecRandomCopyBytes(kSecRandomDefault, buffer.count, &buffer)
        precondition(status == errSecSuccess, "the system random source failed")
        #else
        var generator = SystemRandomNumberGenerator()
        for i in buffer.indices {
            buffer[i] = UInt8.random(in: 0...255, using: &generator)
        }
        #endif
    }

    public static func bytes(_ count: Int) -> [UInt8] {
        var buffer = [UInt8](repeating: 0, count: count)
        fill(&buffer)
        return buffer
    }
}
