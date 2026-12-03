import Foundation

/// CPU time counters of one logical core. `busy` is everything except idle.
public struct CoreTicks: Equatable {
    public let busy: UInt64
    public let total: UInt64
    public init(busy: UInt64, total: UInt64) { self.busy = busy; self.total = total }
}

public struct MemoryReading: Equatable {
    public let totalBytes, usedBytes, cachedBytes, freeBytes, swapTotalBytes, swapUsedBytes: UInt64
    public init(totalBytes: UInt64, usedBytes: UInt64, cachedBytes: UInt64, freeBytes: UInt64, swapTotalBytes: UInt64, swapUsedBytes: UInt64) {
        self.totalBytes = totalBytes; self.usedBytes = usedBytes; self.cachedBytes = cachedBytes; self.freeBytes = freeBytes
        self.swapTotalBytes = swapTotalBytes; self.swapUsedBytes = swapUsedBytes
    }
}

/// Kernel page counters of one Darwin memory reading (page counts, not bytes).
public struct PageCounters: Equatable {
    public let free, inactive, speculative, purgeable, external: UInt64
    public init(free: UInt64, inactive: UInt64, speculative: UInt64, purgeable: UInt64, external: UInt64) {
        self.free = free; self.inactive = inactive; self.speculative = speculative
        self.purgeable = purgeable; self.external = external
    }
}

public enum MemoryCalc {
    /// Used = what the system cannot give back on demand. Inactive, speculative, purgeable and
    /// external (file cache) pages are all reclaimable, so they are cached, not used. This matches
    /// Activity Monitor's "Memory Used" much closer than total - free - external alone, which
    /// counted 5.7 GB of inactive pages as used on a real 16 GB machine (bug found 2026-12-03).
    public static func reading(totalBytes: UInt64, pageCounters: PageCounters, page: UInt64, swapTotal: UInt64, swapUsed: UInt64) -> MemoryReading {
        let reclaimable = (pageCounters.inactive + pageCounters.speculative + pageCounters.purgeable + pageCounters.external) * page
        let freeBytes = min(totalBytes, pageCounters.free * page)
        let cachedBytes = min(totalBytes - freeBytes, reclaimable)
        return MemoryReading(totalBytes: totalBytes, usedBytes: totalBytes - freeBytes - cachedBytes,
                             cachedBytes: cachedBytes, freeBytes: freeBytes, swapTotalBytes: swapTotal, swapUsedBytes: swapUsed)
    }
}

public struct DiskReading: Equatable {
    public let mount, name, fs: String
    public let totalBytes, freeBytes: UInt64
    public init(mount: String, name: String, fs: String, totalBytes: UInt64, freeBytes: UInt64) {
        self.mount = mount; self.name = name; self.fs = fs; self.totalBytes = totalBytes; self.freeBytes = freeBytes
    }
}

/// One program as the system lists it. Deliberately no command line, arguments, environment or open files: the only text is the program name and the user.
public struct RawProcess: Equatable {
    public let pid: Int
    public let name, user: String
    public let cpuNanoseconds, memoryBytes: UInt64
    public let threads: Int?
    public init(pid: Int, name: String, user: String, cpuNanoseconds: UInt64, memoryBytes: UInt64, threads: Int? = nil) {
        self.pid = pid; self.name = name; self.user = user; self.cpuNanoseconds = cpuNanoseconds; self.memoryBytes = memoryBytes; self.threads = threads
    }
}

/// Raw counters at one moment. Percentages come from two of these.
public struct StatsSnapshot {
    public let takenAt: Date
    public let uptimeSeconds: Int
    public let cores: [CoreTicks]
    public let load: [Double?]
    public let memory: MemoryReading
    public let disks: [DiskReading]
    public let receivedTotalBytes, sentTotalBytes: UInt64
    /// nil: the programs were not scanned this time (the caller did not want the list).
    public let processes: [RawProcess]?
    public let extras: StatsExtras
    public init(takenAt: Date, uptimeSeconds: Int, cores: [CoreTicks], load: [Double?], memory: MemoryReading, disks: [DiskReading],
                receivedTotalBytes: UInt64, sentTotalBytes: UInt64, processes: [RawProcess]?, extras: StatsExtras = StatsExtras()) {
        self.takenAt = takenAt; self.uptimeSeconds = uptimeSeconds; self.cores = cores; self.load = load; self.memory = memory; self.disks = disks
        self.receivedTotalBytes = receivedTotalBytes; self.sentTotalBytes = sentTotalBytes; self.processes = processes; self.extras = extras
    }
}

extension StatsSnapshot {
    /// The same moment with no program list.
    public func withoutProcesses() -> StatsSnapshot {
        StatsSnapshot(takenAt: takenAt, uptimeSeconds: uptimeSeconds, cores: cores, load: load, memory: memory, disks: disks,
                      receivedTotalBytes: receivedTotalBytes, sentTotalBytes: sentTotalBytes, processes: nil, extras: extras)
    }
}

/// Where the numbers come from. The real one reads the system; tests give a fake.
public protocol StatsSource: AnyObject {
    /// `includeProcesses` false: do not scan the programs (the expensive part) and leave `processes` nil.
    func read(includeProcesses: Bool) throws -> StatsSnapshot
}
