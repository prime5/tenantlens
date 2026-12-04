import XCTest
import ETLCore
import DataGen

/// Phase 4.5 benchmarks: peak memory and wall time of the ETL on a large input.
/// Opt-in, because they are slow and only meaningful in an optimised build:
///   TENANTLENS_PERF=1 swift test -c release --filter PerformanceTests
final class PipelinePerformanceTests: XCTestCase {
    private static let ordersPerTenant = 100_000
    /// Generated once (a lazy static), outside every measured block, so generation is not measured.
    private static let generated = Generator.orders(GenConfig(ordersPerTenant: ordersPerTenant))

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TENANTLENS_PERF"] == "1",
                          "set TENANTLENS_PERF=1 to run benchmarks")
    }

    private var options: XCTMeasureOptions {
        let o = XCTMeasureOptions()
        o.iterationCount = 3
        return o
    }

    /// Context for reading the memory numbers: how big the input is, and how big a Character is.
    func testPrintInputSize() {
        let csv = Self.generated.csv
        // Python delta: len(s) is O(1). Swift's `count` walks the string, because a Character is a
        // grapheme cluster ("\r\n" or an emoji with modifiers is ONE Character).
        print("""
            [perf] input: \(csv.utf8.count) bytes UTF-8, \(csv.count) Characters, \
            \(Self.generated.truth.totalDataLines) data lines; \
            MemoryLayout<Character>.size = \(MemoryLayout<Character>.size) bytes
            """)
    }

    /// Isolates the CSV parser: suspected to inflate the input ~16x via Array(text).
    func testCSVExtractMemoryAndTime() {
        let csv = Self.generated.csv
        let expectedLines = Self.generated.truth.totalDataLines
        measure(metrics: [XCTMemoryMetric(), XCTClockMetric()], options: options) {
            let rows = try? CSVExtractor(text: csv).extract()
            XCTAssertEqual(rows?.count, expectedLines)
        }
    }

    /// The whole ETL into the in-memory warehouse: parser + per-row Dictionary + per-call Calendar.
    func testFullPipelineMemoryAndTime() {
        let csv = Self.generated.csv
        let expectedLoaded = Self.generated.truth.cleanOrders
        measure(metrics: [XCTMemoryMetric(), XCTClockMetric()], options: options) {
            let warehouse = Warehouse(primaryKey: OrdersPipeline.primaryKey)
            let report = try? OrdersPipeline.make(csv: csv).run(into: warehouse)
            XCTAssertEqual(report?.loaded, expectedLoaded)
        }
    }
}
