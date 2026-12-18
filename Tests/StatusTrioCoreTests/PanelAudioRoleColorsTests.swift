import AppKit
import XCTest
@testable import StatusTrioCore

final class PanelAudioRoleColorsTests: XCTestCase {
    func testRoleColorsRoundTripAndResetIndependently() {
        let blue = IconRGBA(red: 0.2, green: 0.45, blue: 0.8, alpha: 1)
        let violet = IconRGBA(red: 0.5, green: 0.3, blue: 0.9, alpha: 1)
        let original = PanelAudioRoleColors(
            bluetooth: .opaqueCustom(blue),
            output: .roleDefault,
            input: .opaqueCustom(violet)
        )

        XCTAssertEqual(PanelAudioRoleColors(storageValues: original.storageValues), original)

        var colors = original
        colors.reset(.input)
        XCTAssertEqual(colors.input, .roleDefault)
        XCTAssertEqual(colors.bluetooth, .opaqueCustom(blue))
        colors.reset(.bluetooth)
        XCTAssertEqual(colors, .default)

        colors = original
        colors.resetAll()
        XCTAssertEqual(colors, .default)
    }

    func testInvalidStoredRoleColorFallsBackOnlyForThatRole() {
        let valid = PanelAudioRoleColorSelection.opaqueCustom(
            IconRGBA(red: 0.2, green: 0.4, blue: 0.8, alpha: 1)
        ).storageValue
        let colors = PanelAudioRoleColors(storageValues: [
            "bluetooth": valid,
            "output": "custom:0.5,0.5",
            "input": "not-a-color"
        ])

        XCTAssertEqual(colors.bluetooth.storageValue, valid)
        XCTAssertEqual(colors.output, .roleDefault)
        XCTAssertEqual(colors.input, .roleDefault)
    }

    func testCustomColorStorageIsAlwaysOpaqueAndRejectsNonOpaqueImport() {
        XCTAssertNil(PanelAudioRoleColorSelection.parse(
            storageValue: "custom:0.2,0.3,0.4,0.5"
        ))

        let translucent = PanelAudioRoleColorSelection.custom(
            IconRGBA(red: 0.2, green: 0.3, blue: 0.4, alpha: 0.5)
        )
        XCTAssertTrue(translucent.storageValue.hasSuffix(",1"))
        XCTAssertEqual(
            PanelAudioRoleColorSelection.parse(storageValue: translucent.storageValue),
            .opaqueCustom(IconRGBA(red: 0.2, green: 0.3, blue: 0.4, alpha: 1))
        )
    }

    func testDefaultRoleColorsAreDistinctAcrossEveryAppearance() {
        for dark in [false, true] {
            for increased in [false, true] {
                let bluetooth = PanelAudioRolePalette.defaultColor(
                    for: .bluetooth, dark: dark, increasedContrast: increased
                )
                let output = PanelAudioRolePalette.defaultColor(
                    for: .output, dark: dark, increasedContrast: increased
                )
                let input = PanelAudioRolePalette.defaultColor(
                    for: .input, dark: dark, increasedContrast: increased
                )
                XCTAssertNotEqual(bluetooth, output)
                XCTAssertNotEqual(bluetooth, input)
                XCTAssertNotEqual(output, input)
                XCTAssertEqual(bluetooth.alpha, 1)
                XCTAssertEqual(output.alpha, 1)
                XCTAssertEqual(input.alpha, 1)
            }
        }
    }

    @MainActor
    func testSettingsStorePersistsRoleColorsAndIgnoresTheRetiredSliderColor() {
        let suite = "PanelAudioRoleColorsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("custom:0.1,0.2,0.3,1", forKey: "panelLevelSliderColor")

        let store = SettingsStore(defaults: defaults, systemChargeLimit: { nil })
        XCTAssertEqual(store.panelAudioRoleColors, .default)

        let custom = PanelAudioRoleColors(
            bluetooth: .roleDefault,
            output: .opaqueCustom(IconRGBA(red: 0.2, green: 0.4, blue: 0.6, alpha: 1)),
            input: .roleDefault
        )
        store.panelAudioRoleColors = custom
        let reloaded = SettingsStore(defaults: defaults, systemChargeLimit: { nil })
        XCTAssertEqual(reloaded.panelAudioRoleColors, custom)
        XCTAssertEqual(
            SettingsPreferenceCatalog.snapshot(reloaded)["panelAudioRoleColors"],
            SettingsPreferenceCatalog.snapshot(store)["panelAudioRoleColors"]
        )
    }

    @MainActor
    func testResolvedCustomColorAndForegroundUseTheSameFill() {
        let color = IconRGBA(red: 0.95, green: 0.95, blue: 0.95, alpha: 1)
        let selection = PanelAudioRoleColorSelection.opaqueCustom(color)
        let resolved = PanelAudioRoleResolverProbe.resolve(
            PanelAudioRoleColors(output: selection),
            dark: true,
            increasedContrast: true
        )

        XCTAssertEqual(resolved.output.fillRGBA.red, color.red, accuracy: 0.0001)
        XCTAssertEqual(resolved.output.fillRGBA.green, color.green, accuracy: 0.0001)
        XCTAssertEqual(resolved.output.fillRGBA.blue, color.blue, accuracy: 0.0001)
        XCTAssertEqual(resolved.output.fillRGBA.alpha, 1)
        XCTAssertEqual(resolved.output.foregroundRGBA.alpha, 1)
        XCTAssertEqual(resolved.output.foregroundRGBA.red, 0)
        XCTAssertEqual(resolved.output.foregroundRGBA.green, 0)
        XCTAssertEqual(resolved.output.foregroundRGBA.blue, 0)
    }
}

/// The view-facing style also reports its exact fill so tests can assert that
/// the badge and slider really resolve one value rather than two similar ones.
private enum PanelAudioRoleResolverProbe {
    struct Style {
        let fillRGBA: IconRGBA
        let foregroundRGBA: IconRGBA
    }

    struct Resolved {
        let output: Style
    }

    @MainActor
    static func resolve(
        _ colors: PanelAudioRoleColors,
        dark: Bool,
        increasedContrast: Bool
    ) -> Resolved {
        let style = PanelAudioRoleResolvedColors.resolve(
            colors,
            dark: dark,
            increasedContrast: increasedContrast
        ).output
        return Resolved(output: Style(
            fillRGBA: IconAppearanceColorConversion.iconRGBA(from: style.fill),
            foregroundRGBA: IconAppearanceColorConversion.iconRGBA(from: style.foreground)
        ))
    }
}
