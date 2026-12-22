import Foundation
import Hummingbird
import RootCore
import RootStore

/// The host's stored SSH keys, as the panel's machine page reads them: names and key types only, never the key material.
/// The helper parses `~/.ssh/authorized_keys`; this route asks it and passes its JSON through unchanged, so the parent
/// can never add key material to what the panel sees.
struct SshIdentityRoutes {
    let services: Services
    let guards: Guards

    static let readsPerMinute = 60
    static let helperTimeoutSeconds: TimeInterval = 10
    static let helperPath = "/v1/ssh-identities"
    /// The most the helper's answer may carry: names and types are small, so anything bigger is not an answer worth reading.
    static let maxReplyBytes = 256 * 1024
    /// The same word every machine proxy route compares a machine's state against before it asks the helper.
    static let offlineState = "offline"

    func register(on group: RouterGroup<RootContext>) {
        group.get("/api/machines/{id}/ssh-identities", use: list)
    }

    private func list(_ request: Request, context: RootContext) async throws -> Response {
        _ = try guards.operatorRead(request)
        try guards.limit("machine-ssh-identities", per: context, max: Self.readsPerMinute, seconds: 60)
        let id = try context.machineId()
        do {
            let summary = try services.machines.get(id: id, now: services.clock.now)
            guard summary.state != Self.offlineState else { throw Self.unreachable }
            return try Self.passthrough(try await ask(id))
        } catch MachineError.notFound {
            throw ApiFailure.notFound
        }
    }

    /// One call to the helper. A machine that does not answer, or whose answer is not the route's 200, is "did not answer".
    private func ask(_ id: String) async throws -> Data {
        let client = AgentClient(machines: services.machines, secrets: services.secrets, tunnels: services.tunnelPorts)
        guard let reply = try? await client.call(machine: id, method: "GET", path: Self.helperPath,
                                                 timeout: Self.helperTimeoutSeconds, maxBytes: Self.maxReplyBytes),
              reply.status == 200 else { throw Self.unreachable }
        return reply.data
    }

    private static let unreachable = ApiFailure(status: .badGateway, code: "machine_unreachable", message: "the machine could not be reached")

    /// The helper's JSON, out as it came in: never re-encoded, so nothing is ever added to it. Not JSON is not an answer.
    static func passthrough(_ data: Data) throws -> Response {
        guard (try? JSONSerialization.jsonObject(with: data)) != nil else { throw unreachable }
        var headers = HTTPFields()
        headers[.contentType] = "application/json"
        return Response(status: .ok, headers: headers, body: .init(byteBuffer: ByteBuffer(data: data)))
    }
}
