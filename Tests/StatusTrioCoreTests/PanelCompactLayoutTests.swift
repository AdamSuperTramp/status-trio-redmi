import SwiftUI
import XCTest
@testable import StatusTrioCore

@MainActor
final class PanelCompactLayoutTests: XCTestCase {
    func testGrowthWhileCappedSurvivesScreenChangeWithoutAnotherViewMeasurement() {
        let metrics = StatusPanelLayoutMetrics()
        var sizes = [CGFloat]()
        metrics.attachWindow { sizes.append($0) }
        metrics.update(maximumPanelHeight: 750)
        metrics.measure(contentHeight: 750)
        metrics.measure(contentHeight: 784)
        metrics.update(maximumPanelHeight: 810)
        metrics.update(maximumPanelHeight: 700)
        metrics.update(maximumPanelHeight: 810)
        metrics.measure(contentHeight: 650)
        XCTAssertEqual(sizes, [750, 784, 700, 784, 650])
    }

    func testLabelsHaveSeparateKeysAndBlankRestoresDefault() {
        let devices: [PanelLevelName] = [.builtin, .monitor, .lamp, .external("A", "Display"), .external("B", "Display")]
        XCTAssertEqual(Set(devices.map(\.key)).count, devices.count)
        XCTAssertEqual(devices.prefix(3).map { $0.resolved("  ", chinese: true) },
                       ["MacAir", "Mi屏", "氛围灯"])
        XCTAssertEqual(PanelLevelName.lamp.resolved("", chinese: false), "Lamp")
        XCTAssertEqual(PanelLevelName.monitor.resolved("  Desk  ", chinese: true), "Desk")
    }

    func testTypeRolesRespectRegularMode() {
        XCTAssertEqual(PanelText.name.font(bold: false, medium: false), Font.system(size: 13, weight: .regular))
        XCTAssertEqual(PanelText.value.font(bold: false), Font.system(size: 11, weight: .regular).monospacedDigit())
        XCTAssertEqual(PanelText.heading.font(), Font.system(size: 12, weight: .semibold))
    }
}
