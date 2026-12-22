import Foundation
import XCTest
import Hummingbird
import HTTPTypes
@testable import Root

/// The parent's ssh-identities proxy route: it must ask the helper at `/v1/ssh-identities`, hand the helper's JSON to the
/// panel unchanged, and never turn a non-answer into a body that could carry key material.
final class SshIdentityRoutesTests: XCTestCase {
    private let sample = #"{"identities":[{"comment":"k.massidik@gmail.com","type":"ssh-ed25519"},{"comment":"clawd-vm@tencent -> office-mac","type":"ssh-ed25519"}],"count":2,"path":"/Users/x/.ssh/authorized_keys"}"#
    private let blob = "AAAAC3NzaC1lZDI1NTE5AAAAIExampleBlobMaterialNotForThePanel"

    func testTheHelperIsAskedAtTheFixedPath() {
        XCTAssertEqual(SshIdentityRoutes.helperPath, "/v1/ssh-identities")
    }

    func testTheHelperJsonGoesOutUnchanged() async throws {
        let data = Data(sample.utf8)
        let response = try SshIdentityRoutes.passthrough(data)
        XCTAssertEqual(response.status, .ok)
        XCTAssertEqual(response.headers[.contentType], "application/json")
        let collected = try await Self.readBody(of: response)
        let body = String(buffer: collected)
        XCTAssertEqual(body, sample)
        XCTAssertFalse(body.contains(blob), "the answer must never gain key material")
    }

    /// Writes the response's body into one buffer, the way the server would.
    private static func readBody(of response: Response) async throws -> ByteBuffer {
        final class Collector: ResponseBodyWriter {
            var buffer = ByteBuffer()
            func write(_ buffer: ByteBuffer) async throws { self.buffer.writeImmutableBuffer(buffer) }
            func write(contentsOf buffers: some Sequence<ByteBuffer>) async throws { buffers.forEach { self.buffer.writeImmutableBuffer($0) } }
            func finish(_: HTTPFields?) async throws {}
        }
        let collector = Collector()
        try await response.body.write(collector)
        return collector.buffer
    }

    func testAnAnswerThatIsNotJsonIsNeverPassedOn() {
        let notJson = Data("ssh-ed25519 \(blob) k.massidik@gmail.com".utf8)
        XCTAssertThrowsError(try SshIdentityRoutes.passthrough(notJson))
    }

    func testAnOfflineMachineIsTheMachineUnreachableRefusal() {
        XCTAssertEqual(SshIdentityRoutes.offlineState, "offline")
    }
}
