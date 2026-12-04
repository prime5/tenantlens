import XCTest
import ETLCore
import DataGen
import WarehouseSQLite

/// Leak checks. Swift frees a class instance the moment its last strong reference goes away
/// (ARC), and has NO cycle collector -- unlike CPython -- so a retain cycle leaks forever.
/// Pattern: inside a scope, use the object and keep only a `weak` reference outside;
/// after the scope, that weak reference must be nil.
final class LeakTests: XCTestCase {
    private final class Node {
        var partner: Node?
    }

    /// Tests the check itself: a deliberate retain cycle must be detected as alive.
    func testLeakCheckDetectsARetainCycle() {
        weak var weakA: Node?
        weak var weakB: Node?
        do {
            let a = Node()
            let b = Node()
            a.partner = b
            b.partner = a          // strong both ways: a cycle
            weakA = a
            weakB = b
        }
        XCTAssertNotNil(weakA, "the cycle keeps both objects alive after the scope: a leak")
        XCTAssertNotNil(weakB)

        weakA?.partner = nil       // break the cycle so this test does not itself leak
        XCTAssertNil(weakA)
        XCTAssertNil(weakB)
    }

    func testSQLiteWarehouseIsFreedAfterUse() throws {
        weak var weakRef: SQLiteWarehouse?
        // autoreleasepool: Objective-C-era memory management that Foundation still uses
        // internally. Draining it here means a leftover autoreleased object can't make a
        // healthy warehouse look leaked.
        try autoreleasepool {
            let warehouse = try SQLiteWarehouse(schema: OrdersPipeline.factSchema,
                                                primaryKey: OrdersPipeline.primaryKey)
            try OrdersPipeline.make(csv: Generator.orders().csv).run(into: warehouse)
            _ = try warehouse.query(tenant: "T1", groupBy: ["region"], measures: [.sum("revenue")])
            weakRef = warehouse
        }
        XCTAssertNil(weakRef, "SQLiteWarehouse still alive: something holds a strong reference")
    }

    func testSQLiteConnectionIsFreedAfterUse() throws {
        weak var weakRef: SQLiteDB?
        try autoreleasepool {
            let db = try SQLiteDB(path: ":memory:")
            try db.execute("CREATE TABLE t (x INTEGER)")
            try db.query("INSERT INTO t VALUES (?)", [.int(1)])
            weakRef = db
        }
        XCTAssertNil(weakRef, "SQLiteDB still alive: its deinit (sqlite3_close) never ran")
    }

    func testInMemoryWarehouseIsFreedAfterUse() throws {
        weak var weakRef: Warehouse?
        try autoreleasepool {
            let warehouse = Warehouse(primaryKey: OrdersPipeline.primaryKey)
            try OrdersPipeline.make(csv: Generator.orders().csv).run(into: warehouse)
            weakRef = warehouse
        }
        XCTAssertNil(weakRef, "Warehouse still alive: something holds a strong reference")
    }
}
