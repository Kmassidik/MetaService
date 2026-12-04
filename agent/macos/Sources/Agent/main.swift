import Foundation
import Hummingbird
import HummingbirdWebSocket
import AgentCore
import MSCore

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data("metaservice-agent: \(text)\n".utf8))
    exit(1)
}

/// A token file: it must exist, hold something, and be readable by its owner only.
func readToken(_ path: String) throws -> String {
    guard let raw = try? String(contentsOfFile: path, encoding: .utf8), !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw ConfigError(description: "no token in \(path); run `metaservice-agent enroll` first")
    }
    let mode = ((try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions]) as? NSNumber)?.intValue ?? 0o777
    guard mode & 0o077 == 0 else { throw ConfigError(description: "\(path) must be mode 600 (owner only)") }
    return raw.trimmingCharacters(in: .whitespacesAndNewlines)
}

func makeEngine(_ config: AgentConfig, records: RecordStore? = nil) throws -> Engine {
    guard config.engineName == "apple" else { return SimulatedEngine() }
    guard let path = ProcessContainerCLI.locate(config.containerPath) else {
        return UnavailableEngine(name: AppleContainerEngine.engineName, problem: HostProblem(code: "container_tool_missing", message: "Apple's container tool is not installed on this Mac, so it can't create VMs yet.",
                                                      fix: "Press Fix on this machine's card and type the Mac's password once: MetaService installs the tool and restarts its helper."))
    }
    try FileManager.default.createDirectory(atPath: config.stateDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    return AppleContainerEngine(cli: ProcessContainerCLI(path: path), records: records ?? RecordStore(path: config.stateDirectory + "/workloads.json"),
                                backupDirectory: config.backupDirectory ?? config.stateDirectory + "/backups", defaultImage: config.defaultImage,
                                readySeconds: config.readySeconds, settleSeconds: config.settleSeconds)
}

/// The command ledger lives in a file (mode 600) next to the token, so a repeated command id still means "already done" after a restart.
func makeLedger(_ config: AgentConfig) -> CommandLedger {
    let path = config.stateDirectory + "/commands.json"
    let restored = (FileManager.default.contents(atPath: path).flatMap { try? JSONDecoder().decode([Command].self, from: $0) }) ?? []
    return CommandLedger(restored: restored, persist: { commands in
        guard let data = try? JSONEncoder().encode(commands) else { return }
        FileManager.default.createFile(atPath: path + ".tmp", contents: data, attributes: [.posixPermissions: 0o600])
        _ = try? FileManager.default.replaceItemAt(URL(fileURLWithPath: path), withItemAt: URL(fileURLWithPath: path + ".tmp"))
    })
}

func rootAddress(_ config: AgentConfig) -> URL? {
    guard let data = FileManager.default.contents(atPath: config.settingsFile), let object = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return nil }
    return object["root"].flatMap { try? RootLink.validated($0) }
}

func makeSupervisor(_ config: AgentConfig) -> ChatSupervisor? {
    guard let python = config.pythonPath ?? ["/usr/bin/python3", "/opt/homebrew/bin/python3", "/usr/local/bin/python3"].first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return nil }
    return ChatSupervisor(python: python, logPath: config.stateDirectory + "/chat.log")
}

/// When the Agent is told to stop, the chat it runs stops too.
func stopOnSignal(_ supervisor: ChatSupervisor?) {
    for signalNumber in [SIGTERM, SIGINT] {
        signal(signalNumber, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
        source.setEventHandler { Task { await supervisor?.stop(); exit(0) } }
        source.resume()
        signalSources.append(source)
    }
}

nonisolated(unsafe) var signalSources: [DispatchSourceSignal] = []

/// The helper writes its own pid beside the token files, so stop.sh and the update find it when launchd started it and start.sh did not.
func writePidFile(_ config: AgentConfig) throws {
    try FileManager.default.createDirectory(atPath: config.stateDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try "\(getpid())\n".write(toFile: config.stateDirectory + "/agent.pid", atomically: true, encoding: .utf8)
}

func runAgent(_ config: AgentConfig) async throws {
    try writePidFile(config)
    let commandToken = try readToken(config.commandTokenFile)
    let probe = await SystemProbe.measure()
    let budget = SpaceBudget(ramTotalMb: probe.specs.ramTotalMb, diskTotalGb: probe.specs.diskTotalGb, ramAllowanceMb: config.ramAllowanceMb, diskAllowanceGb: config.diskAllowanceGb,
                             reserveRamMb: config.reserveRamMb, reserveDiskGb: config.reserveDiskGb)
    let ledger = makeLedger(config)
    let records = RecordStore(path: config.stateDirectory + "/workloads.json")
    let engine = try makeEngine(config, records: records)
    // A Mac that has just booted has no container service yet; start it now, in the background, so the machine is ready
    // before the first VM is asked for rather than reporting a fault nobody needs to fix.
    if let container = engine as? AppleContainerEngine { Task.detached { await container.prepareSystem() } }
    let root = rootAddress(config)
    let machineToken = root == nil ? nil : try readToken(config.tokenFile)
    let supervisor = ProcessInfo.processInfo.environment["MS_NO_CHAT"] == nil ? makeSupervisor(config) : nil
    let installer = BundleInstaller(config: config, engine: engine, root: root, machineToken: machineToken, supervisor: supervisor)
    await installer.resume()
    stopOnSignal(supervisor)
    let service = AgentService(engine: engine, budget: budget, specs: probe.specs, agentVersion: AgentConfig.version, agentBuild: AgentBuild.ofRunningProgram(), ledger: ledger, installer: installer,
                               readMachine: { SystemProbe.readMachine() })
    let router = Router(context: AgentContext.self)
    router.add(middleware: SecurityHeadersMiddleware())
    router.add(middleware: ErrorMiddleware())
    router.add(middleware: TokenMiddleware(token: commandToken, badLimit: config.badTokenLimit))
    AgentRoutes(service: service).register(on: router)
    let externalServices = ExternalServices(docker: DockerCLI.locate().map { DockerCLI(path: $0) },
                                            apple: ProcessContainerCLI.locate(config.containerPath).map { ProcessContainerCLI(path: $0) }, records: records, ledger: ledger)
    ExternalServicesRoutes(service: externalServices).register(on: router)
    StatsRoutes(sampler: StatsSampler(source: DarwinStatsSource())).register(on: router)
    let storageCounters = StorageCounters()
    let storageScanner = DarwinStorageScanner(root: "/", counters: storageCounters)
    let storageCache = DarwinStorageCache(path: config.stateDirectory + "/storage.json")
    let storage = StorageState(counters: storageCounters, restored: storageCache.load(), persist: { try storageCache.save($0) }) { completion in
        DarwinStorageExecution.start(scanner: storageScanner, completion: completion)
    }
    _ = storage.startIfNeeded()
    StorageRoutes(state: storage).register(on: router)
    LeaveRoutes(stateDirectory: config.stateDirectory).register(on: router)
    SelfUpdateRoutes(update: SelfUpdate(stateDirectory: config.stateDirectory, root: root, machineToken: machineToken, ownPath: Bundle.main.executablePath ?? CommandLine.arguments[0], currentBuild: AgentBuild.ofRunningProgram())).register(on: router)
    ImagesRoutes().register(on: router)
    SecurityRoutes(service: SecurityHost.makeService()).register(on: router)
    SshIdentitiesRoutes(reader: SshIdentitiesReader()).register(on: router)
    let terminal = TerminalRoutes(service: service, consoles: service.consoles, token: commandToken)
    terminal.registerPlain(on: router)
    if let root, let machineToken {
        let heartbeat = Heartbeat(root: root, token: machineToken, service: service, agentPort: config.port, seconds: config.heartbeatSeconds)
        service.onChange = { heartbeat.beatSoon() }
        Task.detached { await heartbeat.run() }
    }
    let socketConfiguration = HTTP1WebSocketUpgradeChannel.Configuration(ws: .init(maxFrameSize: TerminalRoutes.socketFrameBytes))
    let app = Application(router: router, server: .http1WebSocketUpgrade(webSocketRouter: terminal.socketRouter(), configuration: socketConfiguration),
                          configuration: .init(address: .hostname(config.bind, port: config.port)))
    try await app.runService()
}

if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--export-rootfs" {
    do {
        try AppleDiskExporter.export(rootfs: CommandLine.arguments[2], archive: CommandLine.arguments[3])
        exit(0)
    } catch {
        fail("\(error)")
    }
}

if CommandLine.arguments.dropFirst().first == AutostartCommand.verb {
    exit(await AutostartCommand.run(Array(CommandLine.arguments.dropFirst(2))))
}

do {
    let config = try AgentConfig.parse(Array(CommandLine.arguments.dropFirst()))
    switch config.command {
    case .run: try await runAgent(config)
    case .enroll(let root, let name, let tokenFile): try await Enroller.run(root: root, name: name, tokenFile: tokenFile, config: config)
    case .securityDump(let hours): try await SecurityDump.run(hours: hours)
    }
} catch {
    fail("\(error)")
}
