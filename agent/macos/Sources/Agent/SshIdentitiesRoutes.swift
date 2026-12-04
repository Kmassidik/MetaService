import Foundation
import Hummingbird
import HTTPTypes
import AgentCore

/// `GET /v1/ssh-identities`: the names (comments) and types of the helper user's authorized
/// keys, for the panel's machine page. Read only; the key material never leaves this file.
struct SshIdentitiesRoutes {
    let reader: SshIdentitiesReading

    func register(on router: Router<AgentContext>) {
        router.get("/v1/ssh-identities") { _, _ in try Json.response(try reader.read()) }
    }
}
