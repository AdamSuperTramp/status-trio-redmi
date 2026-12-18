import XCTest
@testable import StatusTrioCore

final class PanelColumnsTests: XCTestCase {
    func testExistingOrderAndVisibility() {
        let layout = PanelColumns()
        let order: [PopupSection] = [.volume, .network, .brightness, .battery]
        XCTAssertEqual(layout.rows(order), [
            PanelRow(left: .volume), PanelRow(left: .battery, right: .network, percent: 35),
            PanelRow(left: .brightness)
        ])
        XCTAssertEqual(layout.rows(order, visible: [.network]), [PanelRow(left: .network)])
        XCTAssertEqual(layout.rows(order, visible: [.battery]), [PanelRow(left: .battery)])
        XCTAssertTrue(layout.rows(order, visible: []).isEmpty)
        XCTAssertEqual(layout.rows(order, visible: [.battery, .network]).first?.percent, 35)
    }

    func testRejectInvalidPairsAndRoundTripTwoRows() throws {
        for invalid in ["volume:battery:50", "vpn:vpn:50", "network:battery:71",
                        "network:battery:29", "vpn:network:30;battery:vpn:70", "bad"] {
            XCTAssertNil(PanelColumns(invalid))
        }
        let rows = [PanelRow(left: .network, right: .battery, percent: 70),
                    PanelRow(left: .vpn, right: .inputSource, percent: 30)]
        let layout = try XCTUnwrap(PanelColumns(rows: rows))
        XCTAssertEqual(PanelColumns(layout.encoded)?.rows(rows.flatMap(\.sections)), rows)
        XCTAssertEqual(PanelColumns("")?.rows([.network, .battery]),
                       [PanelRow(left: .network), PanelRow(left: .battery)])
    }

    @MainActor
    func testReorderSwapAndSplitPersist() throws {
        let suite = "PanelColumns.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults, systemChargeLimit: { nil })
        let enabled = store.enabledPopupSections
        var rows = store.panelColumns.rows(store.popupSectionOrder)
        rows.removeAll { $0.left == .battery }
        rows.append(PanelRow(left: .network, right: .battery, percent: 65))
        store.setPanelRows(rows)
        let restored = SettingsStore(defaults: defaults, systemChargeLimit: { nil })
        XCTAssertEqual(restored.panelColumns.rows(restored.popupSectionOrder), rows)
        XCTAssertEqual(restored.enabledPopupSections, enabled)
        restored.setPanelRows(restored.popupSectionOrder.map { PanelRow(left: $0) })
        XCTAssertEqual(defaults.string(forKey: "panelColumns"), "")
        XCTAssertEqual(SettingsPreferenceCatalog.snapshot(restored)["panelColumns"], .string(""))
    }
}
