import XCTest
@testable import StatusTrioCore

final class AudioDeviceAliasTests: XCTestCase {
    func testNormalizedTrimsWhitespaceAndRejectsBlankNames() {
        XCTAssertEqual(AudioDeviceAlias.normalized("  耳机 \n"), "耳机")
        XCTAssertNil(AudioDeviceAlias.normalized(""))
        XCTAssertNil(AudioDeviceAlias.normalized(" \n\t "))
    }

    func testAliasLookupNeedsANonEmptyUIDAndDropsBlankValues() {
        let aliases = ["speaker": "  Desk speakers  ", "blank": "   "]

        XCTAssertEqual(AudioDeviceAlias.alias(for: "speaker", in: aliases), "Desk speakers")
        XCTAssertNil(AudioDeviceAlias.alias(for: "blank", in: aliases))
        XCTAssertNil(AudioDeviceAlias.alias(for: nil, in: aliases))
        XCTAssertNil(AudioDeviceAlias.alias(for: "  ", in: aliases))
        XCTAssertNil(AudioDeviceAlias.alias(for: "missing", in: aliases))
    }

    func testDisplayNameFallsBackFromAliasToSystemNameThenUnknownName() {
        let aliases = ["uid": "Desk speakers"]

        XCTAssertEqual(
            AudioDeviceAlias.displayName(
                systemName: "Studio Speaker",
                uid: "uid",
                aliases: aliases,
                unknownName: "Unknown output device"
            ),
            "Desk speakers"
        )
        XCTAssertEqual(
            AudioDeviceAlias.displayName(
                systemName: "  Studio Speaker  ",
                uid: "other",
                aliases: aliases,
                unknownName: "Unknown output device"
            ),
            "Studio Speaker"
        )
        XCTAssertEqual(
            AudioDeviceAlias.displayName(
                systemName: "  ",
                uid: "other",
                aliases: aliases,
                unknownName: "Unknown output device"
            ),
            "Unknown output device"
        )
    }

    func testSanitizedTrimsKeysAndValuesAndDropsEmptyEntries() {
        let sanitized = AudioDeviceAlias.sanitized([
            " speaker ": "  Desk speakers  ",
            "": "orphan",
            "blank": " \n ",
            "mic": "Mic"
        ])

        XCTAssertEqual(sanitized, ["speaker": "Desk speakers", "mic": "Mic"])
    }
}
