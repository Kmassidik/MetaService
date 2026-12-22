#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Foundation

/// Every IPv4 address this machine has on an interface that is up (loopback left out), as text like `192.168.0.40`.
/// Used to recognize "this computer" when a machine is added by one of its own addresses.
public enum LocalAddresses {
    public static func all() -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(list) }
        return sequence(first: first, next: { $0.pointee.ifa_next }).compactMap { address(of: $0.pointee) }
    }

    private static func address(of entry: ifaddrs) -> String? {
        let flags = Int(entry.ifa_flags)
        guard flags & Int(IFF_UP) != 0, flags & Int(IFF_LOOPBACK) == 0, let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { return nil }
        let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
        return String(format: "%d.%d.%d.%d", (ip >> 24) & 255, (ip >> 16) & 255, (ip >> 8) & 255, ip & 255)
    }
}
