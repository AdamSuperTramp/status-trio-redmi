import XCTest
@testable import StatusTrioCore

/// Guards the shipped translations. Every `*.lproj/Localizable.strings` must
/// declare exactly the same keys as the English base file and keep the same
/// format placeholders, so a half-translated language cannot ship silently.
final class LocalizationParityTests: XCTestCase {
    private struct Entry: Equatable {
        let key: String
        let value: String
        let line: Int
    }

    private enum LocalizationError: Error, CustomStringConvertible {
        case unreadable(URL)
        case unparsableLine(language: String, line: Int, text: String)
        case duplicatedKey(language: String, key: String)

        var description: String {
            switch self {
            case .unreadable(let url):
                "cannot read \(url.path)"
            case .unparsableLine(let language, let line, let text):
                "\(language).lproj line \(line) is not a key/value pair: \(text)"
            case .duplicatedKey(let language, let key):
                "\(language).lproj declares \(key) more than once"
            }
        }
    }

    private static var pairPattern: Regex<(Substring, Substring, Substring)> {
        /^"((?:[^"\\]|\\.)+)"\s*=\s*"((?:[^"\\]|\\.)*)";\s*$/
    }

    private static var placeholderPattern: Regex<Substring> {
        /%[@dfs]|%%/
    }

    // MARK: - Tests

    func testPreviewDataEditActionIsModeNeutralInEveryLanguage() throws {
        let expectedByLanguage = [
            "en": "Edit Preview Data…",
            "zh-Hans": "编辑预览数据…",
        ]
        XCTAssertEqual(Set(expectedByLanguage.keys), Set(AppLanguage.allCases.map(\.rawValue)))
        for language in AppLanguage.allCases {
            let values = Dictionary(uniqueKeysWithValues: try entries(for: language).map { ($0.key, $0.value) })
            XCTAssertEqual(values[LocalizationKey.iconPreviewEditData.rawValue], expectedByLanguage[language.rawValue],
                           "The panel launcher must describe preview data without implying a switch to simulated mode.")
        }
    }

    func testEveryLanguageDeclaresExactlyTheEnglishKeys() throws {
        let baseKeys = try entries(for: .english).map(\.key)
        XCTAssertFalse(baseKeys.isEmpty, "en.lproj must define the base key list")
        let baseSet = Set(baseKeys)

        for language in AppLanguage.allCases where language != .english {
            let keys = try entries(for: language).map(\.key)
            let missing = baseSet.subtracting(keys)
            let extra = Set(keys).subtracting(baseSet)
            XCTAssertTrue(
                missing.isEmpty,
                "\(language.rawValue).lproj is missing \(missing.sorted())"
            )
            XCTAssertTrue(
                extra.isEmpty,
                "\(language.rawValue).lproj declares unknown keys \(extra.sorted())"
            )
            XCTAssertEqual(
                keys.count,
                baseKeys.count,
                "\(language.rawValue).lproj declares \(keys.count) keys, expected \(baseKeys.count)"
            )
        }
    }

    func testEveryLanguageKeepsTheEnglishFormatPlaceholders() throws {
        let base = try entries(for: .english)

        for language in AppLanguage.allCases where language != .english {
            let translated = Dictionary(
                try entries(for: language).map { ($0.key, $0.value) },
                uniquingKeysWith: { first, _ in first }
            )

            for entry in base {
                guard let value = translated[entry.key] else { continue }
                XCTAssertEqual(
                    placeholders(in: value),
                    placeholders(in: entry.value),
                    "\(language.rawValue).lproj changes the placeholders of \(entry.key)"
                )
            }
        }
    }

    func testPersonalHotspotSectionIsLocalizedInEveryLanguage() throws {
        let key = LocalizationKey.wifiPersonalHotspot.rawValue
        for language in AppLanguage.allCases {
            let values = Dictionary(uniqueKeysWithValues: try entries(for: language).map { ($0.key, $0.value) })
            XCTAssertFalse(
                (values[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "\(language.rawValue).lproj must translate \(key)"
            )
        }
    }

    func testAudioInputTranslationsAreNotEmpty() throws {
        let keys = LocalizationKey.allCases.map(\.rawValue).filter {
            $0.hasPrefix("audioInput.") || $0 == "settings.popup.order.audioInput"
        }
        XCTAssertFalse(keys.isEmpty)
        XCTAssertEqual(keys.count, 30, "Expected the audio-input order key and all 29 audioInput keys")
        for language in AppLanguage.allCases {
            let values = Dictionary(uniqueKeysWithValues: try entries(for: language).map { ($0.key, $0.value) })
            for key in keys {
                XCTAssertFalse(
                    (values[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "\(language.rawValue).lproj: \(key) is empty"
                )
            }
        }
    }

    func testBrightnessCompatibilityCopyIsTranslatedInEveryLanguage() throws {
        let keys = [
            "settings.tab.brightness",
            "settings.brightness.group.title",
            "settings.brightness.description",
            "settings.brightness.empty",
            "settings.brightness.builtIn",
            "settings.brightness.internalBackend.description",
            "settings.brightness.externalBackend.description",
            "settings.brightness.backend.betterDisplayNeeded",
            "settings.brightness.compatibility.title",
            "settings.brightness.compatibility.description",
            "settings.brightness.compatibility.link"
        ]
        XCTAssertEqual(keys.count, 11)

        for language in AppLanguage.allCases {
            let values = Dictionary(
                uniqueKeysWithValues: try entries(for: language).map { ($0.key, $0.value) }
            )
            for key in keys {
                XCTAssertFalse(
                    (values[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "\(language.rawValue).lproj: \(key) is missing or empty"
                )
            }
        }
    }

    /// DDC brightness and volume through BetterDisplay are free features, so the
    /// copy must say the free version is enough. Otherwise users read the
    /// BetterDisplay pointer as "buy Pro".
    func testBetterDisplayCopySaysTheFreeVersionIsEnough() throws {
        let expectations: [(AppLanguage, String)] = [
            (.english, "free"),
            (.simplifiedChinese, "免费"),
        ]
        for (language, marker) in expectations {
            let values = Dictionary(
                uniqueKeysWithValues: try entries(for: language).map { ($0.key, $0.value) }
            )
            for key in [
                "settings.brightness.compatibility.description",
                "settings.audio.externalVolume.footnote"
            ] {
                let value = (values[key] ?? "").lowercased()
                XCTAssertTrue(
                    value.contains(marker.lowercased()),
                    "\(language.rawValue).lproj: \(key) must mention that the free version is enough"
                )
            }
        }
    }

    func testIconDesignerControlTranslationsArePresentInEveryLanguage() throws {
        let keys = LocalizationKey.allCases.map(\.rawValue).filter { $0.hasPrefix("iconDesigner.control.") }
        XCTAssertGreaterThanOrEqual(keys.count, 30, "Designer control labels must be explicitly catalogued")
        for language in AppLanguage.allCases {
            let values = Dictionary(uniqueKeysWithValues: try entries(for: language).map { ($0.key, $0.value) })
            for key in keys {
                XCTAssertFalse(
                    (values[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "\(language.rawValue).lproj: \(key) is missing or empty"
                )
            }
        }
    }

    func testDeviceSettingsDesignerEntriesAndMacBatteryClarificationAreLocalized() throws {
        let keys = [
            LocalizationKey.settingsBatteryMacBehavior.rawValue,
            LocalizationKey.settingsBatteryMacBehaviorDescription.rawValue,
            LocalizationKey.settingsBatteryDesignerEntry.rawValue,
            LocalizationKey.settingsNetworkDesignerEntry.rawValue,
            LocalizationKey.settingsBluetoothDesignerEntry.rawValue,
            LocalizationKey.settingsAudioDesignerEntry.rawValue
        ]

        for language in AppLanguage.allCases {
            let values = Dictionary(uniqueKeysWithValues: try entries(for: language).map { ($0.key, $0.value) })
            for key in keys {
                let value = try XCTUnwrap(values[key], "\(language.rawValue).lproj is missing \(key)")
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                XCTAssertNotEqual(value, key)
            }
        }
    }

    func testEveryLocalizedValueDiffersFromItsKeyPlaceholder() throws {
        for language in AppLanguage.allCases {
            for entry in try entries(for: language) {
                XCTAssertNotEqual(
                    entry.value,
                    entry.key,
                    "\(language.rawValue).lproj leaves \(entry.key) as a raw key at line \(entry.line)"
                )
            }
        }
    }

    /// The 2026-10-16 input-source / global-network strings are separate
    /// controls with distinct meaning. A generator bug once wrote the help
    /// sentence into all three keys; pin the exact control labels for en and
    /// zh-Hans, and require distinct, non-empty values for the rest.
    func testInputSourceAndGlobalNetworkStringsKeepTheirControlMeaning() throws {
        let expected: [String: (toggle: String, available: String, shortLabel: String, liveNotice: String)] = [
            "en": (
                toggle: "Prioritize the network icon when the network is down",
                available: "Input source available",
                shortLabel: "Sample short label",
                liveNotice: "Live input source comes from macOS; simulated values never change the real input source."
            ),
            "zh-Hans": (
                toggle: "网络异常时优先显示网络图标",
                available: "输入法可用",
                shortLabel: "样例短标签",
                liveNotice: "实时输入法来自 macOS；模拟值不会更改真实输入法。"
            ),
        ]
        let keys = [
            "iconDesigner.control.networkProblemsOverride",
            "iconPreviewData.inputSource.available",
            "iconPreviewData.inputSource.shortLabel",
            "iconPreviewData.inputSource.liveNotice",
        ]

        for language in AppLanguage.allCases {
            let values = Dictionary(uniqueKeysWithValues: try entries(for: language).map { ($0.key, $0.value) })
            for key in keys {
                let value = try XCTUnwrap(values[key], "\(language.rawValue).lproj is missing \(key)")
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let copy = expected[language.rawValue] {
                XCTAssertEqual(values["iconDesigner.control.networkProblemsOverride"], copy.toggle,
                               "\(language.rawValue) toggle label")
                XCTAssertEqual(values["iconPreviewData.inputSource.available"], copy.available,
                               "\(language.rawValue) availability label")
                XCTAssertEqual(values["iconPreviewData.inputSource.shortLabel"], copy.shortLabel,
                               "\(language.rawValue) short-label caption")
                XCTAssertEqual(values["iconPreviewData.inputSource.liveNotice"], copy.liveNotice,
                               "\(language.rawValue) live notice")
            } else {
                XCTAssertNotEqual(
                    values["iconPreviewData.inputSource.available"],
                    values["iconPreviewData.inputSource.liveNotice"],
                    "\(language.rawValue) must not reuse the live-notice sentence as the availability label"
                )
                XCTAssertNotEqual(
                    values["iconDesigner.control.networkProblemsOverride"],
                    values["iconDesigner.control.networkProblemsOverride.help"],
                    "\(language.rawValue) must not reuse the help sentence as the toggle label"
                )
            }
        }
    }

    // MARK: - Parsing

    private func entries(for language: AppLanguage) throws -> [Entry] {
        let url = Self.resourcesDirectory
            .appendingPathComponent("\(language.rawValue).lproj")
            .appendingPathComponent("Localizable.strings")

        guard let contents = try? String(contentsOf: url, encoding: .utf8) else {
            throw LocalizationError.unreadable(url)
        }

        var result: [Entry] = []
        var seen = Set<String>()

        for (index, rawLine) in contents.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("/*") || line.hasPrefix("*") || line.hasPrefix("//") {
                continue
            }

            guard let match = line.wholeMatch(of: Self.pairPattern) else {
                throw LocalizationError.unparsableLine(
                    language: language.rawValue,
                    line: index + 1,
                    text: line
                )
            }

            let key = String(match.output.1)
            guard seen.insert(key).inserted else {
                throw LocalizationError.duplicatedKey(language: language.rawValue, key: key)
            }

            result.append(Entry(key: key, value: String(match.output.2), line: index + 1))
        }

        return result
    }

    private func placeholders(in value: String) -> [String] {
        value.matches(of: Self.placeholderPattern).map { String(value[$0.range]) }.sorted()
    }

    private static var resourcesDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/StatusTrioCore/Resources")
    }
}
