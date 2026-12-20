import XCTest
@testable import StatusTrioCore

@MainActor
final class ChargeToFullNowSettingsTests: XCTestCase {
    private func makeSuite() -> (name: String, defaults: UserDefaults) {
        let name = "StatusTrioCoreTests.ChargeToFullNowSettings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (name, defaults)
    }

    private func clear(_ suite: (name: String, defaults: UserDefaults)) {
        suite.defaults.removePersistentDomain(forName: suite.name)
    }

    func testButtonAndCancelDefaultOnAndPersist() {
        let suite = makeSuite()
        defer { clear(suite) }

        let first = SettingsStore(defaults: suite.defaults, systemChargeLimit: { 80 })
        XCTAssertTrue(first.showsChargeToFullNowButton)
        XCTAssertTrue(first.enablesChargeToFullCancel)
        XCTAssertEqual(first.chargeToFullRestoreLimit, 80, accuracy: 0.001)

        first.showsChargeToFullNowButton = false
        first.enablesChargeToFullCancel = false

        let reopened = SettingsStore(defaults: suite.defaults, systemChargeLimit: { 80 })
        XCTAssertFalse(reopened.showsChargeToFullNowButton)
        XCTAssertFalse(reopened.enablesChargeToFullCancel)
    }

    func testRestoreLimitDefaultsToSystemLimitOrNinetyFive() {
        let suite = makeSuite()
        defer { clear(suite) }
        let fromSystem = SettingsStore(defaults: suite.defaults, systemChargeLimit: { 90 })
        XCTAssertEqual(fromSystem.chargeToFullRestoreLimit, 90, accuracy: 0.001)

        let second = makeSuite()
        defer { clear(second) }
        let fallback = SettingsStore(defaults: second.defaults, systemChargeLimit: { nil })
        XCTAssertEqual(fallback.chargeToFullRestoreLimit, 95, accuracy: 0.001)
    }

    func testStoredRestoreLimitWinsAndOutOfRangeValuesMigrateToSystemLimit() {
        let suite = makeSuite()
        defer { clear(suite) }
        suite.defaults.set(85, forKey: SettingsStore.chargeToFullRestoreLimitDefaultsKey)
        let store = SettingsStore(defaults: suite.defaults, systemChargeLimit: { 80 })
        XCTAssertEqual(store.chargeToFullRestoreLimit, 85, accuracy: 0.001)

        let legacy = makeSuite()
        defer { clear(legacy) }
        legacy.defaults.set(100, forKey: SettingsStore.chargeToFullRestoreLimitDefaultsKey)
        let migrated = SettingsStore(defaults: legacy.defaults, systemChargeLimit: { 80 })
        XCTAssertEqual(migrated.chargeToFullRestoreLimit, 80, accuracy: 0.001)
    }

    func testRestoreLimitIsClampedSnappedAndPersisted() {
        let suite = makeSuite()
        defer { clear(suite) }
        let store = SettingsStore(defaults: suite.defaults, systemChargeLimit: { 80 })

        store.chargeToFullRestoreLimit = 140
        XCTAssertEqual(store.chargeToFullRestoreLimit, 95, accuracy: 0.001)
        store.chargeToFullRestoreLimit = 10
        XCTAssertEqual(store.chargeToFullRestoreLimit, 80, accuracy: 0.001)
        store.chargeToFullRestoreLimit = 87
        XCTAssertEqual(store.chargeToFullRestoreLimit, 85, accuracy: 0.001)
        XCTAssertEqual(
            suite.defaults.double(forKey: SettingsStore.chargeToFullRestoreLimitDefaultsKey),
            85,
            accuracy: 0.001
        )
    }

    func testApplySystemRestoreLimitFillsTheSliderOnce() throws {
        let suite = makeSuite()
        defer { clear(suite) }
        let policy = ChargeCtrlPolicyPlaceholder(limit: 85, reason: "manualChargeLimit")
        let policies = try NSKeyedArchiver.archivedData(
            withRootObject: [policy],
            requiringSecureCoding: false
        )
        let data = try PropertyListSerialization.data(
            fromPropertyList: ["bootSessionUUID": UUID().uuidString, "policies": policies],
            format: .binary,
            options: 0
        )
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("plist")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let store = SettingsStore(defaults: suite.defaults, systemChargeLimit: { 80 })
        store.chargeLimitURLForTesting = url
        store.applySystemChargeToFullRestoreLimit()
        XCTAssertEqual(store.chargeToFullRestoreLimit, 85, accuracy: 0.001)

        store.chargeToFullRestoreLimit = 95
        XCTAssertEqual(store.chargeToFullRestoreLimit, 95, accuracy: 0.001)
    }
}
