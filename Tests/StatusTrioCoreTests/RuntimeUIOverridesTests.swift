import XCTest
@testable import StatusTrioCore

@MainActor
final class RuntimeUIOverridesTests: XCTestCase {
    private func temporaryFile(_ contents: String?) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("StatusTrioOverrides.\(UUID().uuidString).json")
        if let contents {
            try contents.write(to: url, atomically: true, encoding: .utf8)
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func makeLocalization(_ overrides: RuntimeUIOverrides) -> Localization {
        let name = "StatusTrioCoreTests.RuntimeUIOverrides.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return Localization(
            defaults: defaults,
            preferredLanguages: ["zh-Hans"],
            runtimeOverrides: overrides
        )
    }

    func testStringsAndMetricsApplyThenReloadWhenFileChanges() throws {
        let initial = """
        {"version":1,"strings":{"zh-Hans":{"battery.state.trickleCharging":"测试涓流"}},"metrics":{"panel.width":360}}
        """
        let url = try temporaryFile(initial)
        let overrides = RuntimeUIOverrides(fileURL: url)
        XCTAssertTrue(overrides.loadIfChanged())
        XCTAssertFalse(overrides.loadIfChanged())

        let localization = makeLocalization(overrides)
        let builtin = makeLocalization(RuntimeUIOverrides(fileURL: try temporaryFile(nil)))
        XCTAssertEqual(localization.string(.batteryStateTrickleCharging), "测试涓流")
        XCTAssertEqual(
            localization.string(.batteryStateTrickleCharging, language: .english),
            builtin.string(.batteryStateTrickleCharging, language: .english)
        )
        XCTAssertEqual(overrides.metric("panel.width", fallback: 330), 360)

        let updated = """
        {"version":1,"strings":{"zh-Hans":{"battery.state.trickleCharging":"再次更新的文案"}},"metrics":{"panel.width":344}}
        """
        try updated.write(to: url, atomically: true, encoding: .utf8)
        XCTAssertTrue(overrides.loadIfChanged())
        XCTAssertEqual(localization.string(.batteryStateTrickleCharging), "再次更新的文案")
        XCTAssertEqual(overrides.metric("panel.width", fallback: 330), 344)
    }

    func testInvalidPlaceholderRangeUnknownKeyAndLanguageAreIgnored() throws {
        let contents = """
        {"version":1,"strings":{"zh-Hans":{"settings.audio.aliasSystemName":"没有占位符","unknown.key":"x"},"ja":{"battery.state.trickleCharging":"x"}},"metrics":{"panel.width":99999,"unknown":3,"panel.side":20}}
        """
        let overrides = RuntimeUIOverrides(fileURL: try temporaryFile(contents))
        XCTAssertTrue(overrides.loadIfChanged())

        let localization = makeLocalization(overrides)
        let baseline = makeLocalization(RuntimeUIOverrides(fileURL: try temporaryFile(nil)))
        XCTAssertEqual(
            localization.string(.settingsAudioAliasSystemName),
            baseline.string(.settingsAudioAliasSystemName)
        )
        XCTAssertEqual(
            localization.string(.batteryStateTrickleCharging),
            baseline.string(.batteryStateTrickleCharging)
        )
        XCTAssertEqual(overrides.metric("panel.width", fallback: 330), 330)
        XCTAssertEqual(overrides.metric("panel.side", fallback: 14), 20)
    }

    func testMalformedOrMissingFileFallsBackToBuiltins() throws {
        let url = try temporaryFile("{\"version\":1,\"strings\":")
        let overrides = RuntimeUIOverrides(fileURL: url)
        XCTAssertTrue(overrides.loadIfChanged())
        let localization = makeLocalization(overrides)
        let baseline = makeLocalization(RuntimeUIOverrides(fileURL: try temporaryFile(nil)))
        XCTAssertEqual(
            localization.string(.batteryStateTrickleCharging),
            baseline.string(.batteryStateTrickleCharging)
        )
        XCTAssertEqual(overrides.metric("panel.width", fallback: 330), 330)

        let valid = try temporaryFile(#"{"version":1,"metrics":{"panel.width":350}}"#)
        let fromDisk = RuntimeUIOverrides(fileURL: valid)
        XCTAssertTrue(fromDisk.loadIfChanged())
        XCTAssertEqual(fromDisk.metric("panel.width", fallback: 330), 350)
        try FileManager.default.removeItem(at: valid)
        XCTAssertTrue(fromDisk.loadIfChanged())
        XCTAssertEqual(fromDisk.metric("panel.width", fallback: 330), 330)
    }

    func testUnsupportedVersionFallsBackToBuiltins() throws {
        let overrides = RuntimeUIOverrides(
            fileURL: try temporaryFile(#"{"version":2,"metrics":{"panel.width":350}}"#)
        )
        XCTAssertTrue(overrides.loadIfChanged())
        XCTAssertEqual(overrides.metric("panel.width", fallback: 330), 330)
        let localization = makeLocalization(overrides)
        let baseline = makeLocalization(RuntimeUIOverrides(fileURL: try temporaryFile(nil)))
        XCTAssertEqual(
            localization.string(.batteryStateTrickleCharging),
            baseline.string(.batteryStateTrickleCharging)
        )
    }
}
