import Foundation

/// IPv4 text helpers shared by everything that checks an address before it is used.
public enum IPv4 {
    public static func isValid(_ text: String) -> Bool { address(text) != nil }

    /// The only places the Root may send commands: this machine itself, or a private network address.
    public static func isLoopbackOrPrivate(_ text: String) -> Bool {
        guard let value = address(text) else { return false }
        let first = value >> 24, second = (value >> 16) & 0xFF
        return first == 127 || first == 10 || (first == 172 && (16...31).contains(second)) || (first == 192 && second == 168)
    }

    public static func isLoopback(_ text: String) -> Bool { (address(text) ?? 0) >> 24 == 127 }

    /// The four octets of the text as one number, or nil when the text is not four octets from 0 to 255.
    public static func address(_ text: String) -> UInt32? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard part.count <= 3, part.allSatisfy(\.isNumber), let octet = UInt32(part), octet <= 255 else { return nil }
            value = value << 8 | octet
        }
        return value
    }
}
