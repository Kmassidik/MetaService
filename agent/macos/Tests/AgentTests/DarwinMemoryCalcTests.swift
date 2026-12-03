import XCTest
@testable import AgentCore

/// DarwinMemory must count inactive, speculative and purgeable pages as reclaimable (cached),
/// not as used. Real-world bug (2026-12-03): a 16 GB old Mac Mini with 5.7 GB inactive pages was
/// reported as ~13.5 GB used in the panel while Activity Monitor showed ~7.2 GB.
final class DarwinMemoryCalcTests: XCTestCase {
    private let gb = 1024 * 1024 * 1024

    func testInactiveAndSpeculativeCountAsCachedNotUsed() {
        // Reproduces the old Mini on 2026-12-03 (page 16384 B): free 141577p, inactive 370062p,
        // speculative 24020p, purgeable 20605p, external 0 (inactive already holds the file cache).
        let total: UInt64 = 16 * UInt64(gb)
        let page: UInt64 = 16384
        let reading = MemoryCalc.reading(totalBytes: total, pageCounters: PageCounters(
            free: 141_577, inactive: 370_062, speculative: 24_020, purgeable: 20_605, external: 0), page: page, swapTotal: 2 * UInt64(gb), swapUsed: 327 * 1024 * 1024)
        let expectedUsed: UInt64 = total - (141_577 + 370_062 + 24_020 + 20_605) * page
        XCTAssertEqual(reading.usedBytes, expectedUsed)
        // ~7.0 GB, not ~13.5 GB.
        XCTAssertLessThan(Double(reading.usedBytes) / Double(gb), 8.0)
        XCTAssertEqual(reading.cachedBytes, (370_062 + 24_020 + 20_605) * page)
        XCTAssertEqual(reading.freeBytes, 141_577 * page)
    }

    func testExternalFileCacheIsCachedAndClampsAtZero() {
        // Cache larger than RAM: used must clamp at zero, never underflow.
        let reading = MemoryCalc.reading(totalBytes: 100 * UInt64(gb), pageCounters: PageCounters(
            free: 100, inactive: 1_000, speculative: 0, purgeable: 0, external: 7_000_000), page: 16_384, swapTotal: 0, swapUsed: 0)
        XCTAssertEqual(reading.usedBytes, 0, "used clamps at zero when cache covers everything")
        XCTAssertEqual(reading.cachedBytes + reading.freeBytes, 100 * UInt64(gb))
    }

    func testSumsAddUpToTotal() {
        let total = UInt64(16) * UInt64(gb)
        let reading = MemoryCalc.reading(totalBytes: total, pageCounters: PageCounters(
            free: 1_000, inactive: 2_000, speculative: 500, purgeable: 300, external: 0), page: 16_384, swapTotal: 0, swapUsed: 0)
        XCTAssertEqual(reading.usedBytes + reading.cachedBytes + reading.freeBytes, total)
    }
}
