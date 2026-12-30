import Foundation
import XCTest
@testable import StatusTrioCore

final class PocketCardTests: XCTestCase {
    func testParseStatusJSON() throws {
        let json = """
        {"mounted":true,"syncing":true,"dest":"~/Movies/Pocket","pendingCount":3,"pendingBytes":21879984}
        """
        let parsed = try XCTUnwrap(PocketMonitor.parseJSON(json.data(using: .utf8)))
        XCTAssertTrue(parsed.mounted)
        XCTAssertTrue(parsed.syncing)
        XCTAssertEqual(parsed.dest, "~/Movies/Pocket")
        XCTAssertEqual(parsed.pendingCount, 3)
        XCTAssertEqual(parsed.pendingBytes, 21_879_984)
        XCTAssertNil(parsed.error)
    }

    func testFormatBytes() {
        XCTAssertEqual(PocketMonitor.formatBytes(512), "512 B")
        XCTAssertEqual(PocketMonitor.formatBytes(2048), "2 KB")
        XCTAssertEqual(PocketMonitor.formatBytes(21_879_984), "20.9 MB")
        XCTAssertEqual(PocketMonitor.formatBytes(2_147_483_648), "2.00 GB")
    }
}
