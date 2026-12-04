import XCTest
@testable import AgentCore

final class SshIdentitiesTests: XCTestCase {
    private let blob = "AAAAC3NzaC1lZDI1NTE5AAAAIEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE01"

    func testNormalKeyWithEmailComment() throws {
        let file = SshIdentityLines.parse("ssh-ed25519 \(blob) k.massidik@gmail.com\n", path: "/Users/x/.ssh/authorized_keys")
        XCTAssertEqual(file.identities, [SshIdentity(comment: "k.massidik@gmail.com", type: "ssh-ed25519")])
        XCTAssertEqual(file.count, 1)
        XCTAssertEqual(file.path, "/Users/x/.ssh/authorized_keys")
    }

    func testKeyWithoutCommentHasEmptyComment() {
        let file = SshIdentityLines.parse("ssh-rsa \(blob)\n", path: "/h")
        XCTAssertEqual(file.identities, [SshIdentity(comment: "", type: "ssh-rsa")])
    }

    func testCommentWithSpacesIsKeptWholeAndTrimmed() {
        let file = SshIdentityLines.parse("ssh-ed25519 \(blob)   clawd-vm@tencent -> office-mac  \n", path: "/h")
        XCTAssertEqual(file.identities.first?.comment, "clawd-vm@tencent -> office-mac")
    }

    func testCommentAndBlankLinesAreSkipped() {
        let text = "# a saved key\n\n   \nssh-ed25519 \(blob) a@b\n"
        XCTAssertEqual(SshIdentityLines.parse(text, path: "/h").count, 1)
    }

    func testMalformedLinesAreSkippedSilently() {
        let text = "ssh-ed25519\nnot-a-key at all\nssh-ed25519 \(blob) ok@b\n"
        let file = SshIdentityLines.parse(text, path: "/h")
        XCTAssertEqual(file.identities, [SshIdentity(comment: "ok@b", type: "ssh-ed25519")])
        XCTAssertEqual(file.count, 1)
    }

    /// The whole point: the key material must never leave the helper.
    func testBlobNeverAppearsInOutput() throws {
        let text = "# \(blob)\nssh-ed25519 \(blob) k.massidik@gmail.com\n"
        let file = SshIdentityLines.parse(text, path: "/h")
        let encoded = try JSONEncoder().encode(file)
        XCTAssertNil(String(decoding: encoded, as: UTF8.self).range(of: blob))
        XCTAssertFalse(String(describing: file).contains(blob))
    }

    func testEmptyFileGivesEmptyList() {
        XCTAssertEqual(SshIdentityLines.parse("", path: "/h").count, 0)
    }
}
