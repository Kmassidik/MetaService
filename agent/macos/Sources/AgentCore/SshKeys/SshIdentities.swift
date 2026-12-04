import Foundation

/// One authorized public key, stripped to what a human needs: the key type and the comment
/// (usually a name or email). The key blob itself is NEVER kept here — it must not reach any
/// response, log, or the panel.
public struct SshIdentity: Codable, Equatable {
    public let comment: String
    public let type: String

    public init(comment: String, type: String) {
        self.comment = comment
        self.type = type
    }
}

/// What `GET /v1/ssh-identities` answers: the identities of the helper user's
/// `~/.ssh/authorized_keys`, how many there are, and which file they came from.
public struct SshIdentityFile: Codable, Equatable {
    public let identities: [SshIdentity]
    public let count: Int
    public let path: String

    public init(identities: [SshIdentity], path: String) {
        self.identities = identities
        self.count = identities.count
        self.path = path
    }
}

/// Pure parser for an `authorized_keys` text: blank lines and `#` comments are skipped; a key
/// line needs at least three fields (type, blob, and the comment, which itself may contain
/// spaces); the comment is kept trimmed, an empty comment is allowed; malformed lines are
/// skipped silently. The blob is dropped here, so no caller can leak it.
public enum SshIdentityLines {
    public static func parse(_ text: String, path: String) -> SshIdentityFile {
        var identities: [SshIdentity] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            guard let identity = identity(from: trimmed) else { continue }
            identities.append(identity)
        }
        return SshIdentityFile(identities: identities, path: path)
    }

    /// `type blob comment…` — the type is the first field, everything after the blob is the comment.
    private static func identity(from line: String) -> SshIdentity? {
        guard let typeEnd = line.firstIndex(of: " ") else { return nil }
        let type = String(line[line.startIndex..<typeEnd])
        let rest = line[line.index(after: typeEnd)...].drop(while: { $0 == " " })
        guard let blobEnd = rest.firstIndex(of: " ") else {
            return isValidType(type) && !rest.isEmpty ? SshIdentity(comment: "", type: type) : nil
        }
        let blob = rest[rest.startIndex..<blobEnd]
        let comment = String(rest[rest.index(after: blobEnd)...]).trimmingCharacters(in: .whitespaces)
        return isValidType(type) && !blob.isEmpty ? SshIdentity(comment: comment, type: type) : nil
    }

    /// A key type starts with `ssh-`, `ecdsa-`, or `sk-`; enough to tell a real key line from an
    /// options line, without keeping a list that could fall behind OpenSSH.
    private static func isValidType(_ type: String) -> Bool {
        type.hasPrefix("ssh-") || type.hasPrefix("ecdsa-") || type.hasPrefix("sk-")
    }
}

/// Where the helper reads the authorized keys from. A protocol so the route is testable
/// without the file system.
public protocol SshIdentitiesReading: Sendable {
    func read() throws -> SshIdentityFile
}

/// Reads `~/.ssh/authorized_keys` of the user the helper runs as.
public struct SshIdentitiesReader: SshIdentitiesReading {
    private let path: String

    public init(path: String = NSHomeDirectory() + "/.ssh/authorized_keys") {
        self.path = path
    }

    public func read() throws -> SshIdentityFile {
        let text = try String(contentsOfFile: path, encoding: .utf8)
        return SshIdentityLines.parse(text, path: path)
    }
}
