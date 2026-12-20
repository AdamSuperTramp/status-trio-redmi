import CoreGraphics
import Foundation

/// Presentation-only overrides read from an external JSON file.
///
/// The compiled strings and metrics stay the source of truth. A value is
/// accepted only when its key is known and its type and range are valid;
/// anything else falls back to the compiled default. There are no timers or
/// file watchers: UI entry points call `loadIfChanged()` before presenting.
final class RuntimeUIOverrides: @unchecked Sendable {
    static let defaultFileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/StatusTrio", isDirectory: true)
        .appendingPathComponent("ui-overrides.json")

    static let shared = RuntimeUIOverrides(fileURL: defaultFileURL)

    /// All layout numbers that an override file may replace, with safe bounds.
    /// New call sites add a key here before reading it.
    static let metricBounds: [String: ClosedRange<CGFloat>] = [
        "panel.paletteHeight": 120...480,
        "panel.paletteWidth": 150...260,
        "panel.screenRadius": 3...10,
        "panel.screenPadding": 3...18,
        "panel.screenTint": 0.05...0.35,
        "panel.screenHover": 0.1...0.5,
        "panel.screenBorder": 0.1...0.9,
        "panel.width": 240...600,
        "panel.side": 0...60,
        "panel.end": 0...60,
        "panel.dividerGap": 0...40,
        "panel.gap": 0...40,
        "panel.nameWidth": 24...160,
        "panel.valueWidth": 16...120,
        "panelText.nameSize": 8...28,
        "panelText.valueSize": 8...28,
        "panelText.headingSize": 8...28,
        "panelText.noteSize": 8...28,
        "panelAction.hitTarget": 12...64,
        "panelAction.leadingGlyphSlot": 12...64,
        "panelAction.actionSlot": 12...80,
        "panelAction.actionSpacing": 0...24,
        "panelAction.iconInset": 0...30,
        "chargeToFullAction.stackSpacing": 0...24,
        "chargeToFullAction.iconTextSpacing": 0...24,
        "chargeToFullAction.iconSize": 8...28,
        "chargeToFullAction.horizontalPadding": 0...30,
        "chargeToFullAction.buttonHeight": 16...64,
        "chargeToFullAction.cornerRadius": 0...30,
        "bluetooth.iconColumnWidth": 12...64,
        "bluetooth.iconTextSpacing": 0...40,
        "bluetooth.componentBatteryLineSpacing": 0...24,
        "bluetooth.componentRowBottomPadding": 0...30,
        "bluetooth.inlineHeight": 12...100,
        "bluetooth.componentContentHeight": 12...160,
        "bluetooth.mobileObservationLineHeight": 0...60,
        "settings.groupSpacing": 0...80,
        "settings.cardCorner": 0...40,
        "settings.rowPaddingH": 0...60,
        "settings.rowPaddingV": 0...60,
        "settings.iconSize": 12...64,
        "settings.iconCorner": 0...24,
        "settings.dividerInset": 0...200,
        "settings.pageMargin": 0...120,
        "settings.pageTopMargin": 0...120,
        "settings.selectionRingInset": 0...30,
        "settings.appIconPictureOptionPreviewWidth": 20...200,
        "settings.appIconPictureOptionPreviewHeight": 20...200,
        "settings.appIconPictureOptionSpacing": 0...30,
        "settings.menuPickerWidth": 60...400,
        "settings.compactMenuPickerWidth": 40...300,
        "settings.visualChoiceCardWidth": 40...300,
        "settings.visualChoiceCardHeight": 24...200,
        "settings.visualChoiceSpacing": 0...40,
        "settingsSidebar.topInset": 0...120,
        "settingsSidebar.horizontalPadding": 0...40,
        "settingsSidebar.rowHorizontalPadding": 0...30,
        "settingsSidebar.subtopicRowHorizontalPadding": 0...30,
        "settingsSidebar.categoryRowHeight": 16...64,
        "settingsSidebar.subtopicRowHeight": 16...64,
        "settingsSidebar.categoryGroupSpacing": 0...24,
        "settingsSidebar.pinnedGroupVerticalPadding": 0...30,
        "settingsSidebar.groupSeparatorInset": 0...80,
        "settingsSidebar.tileSize": 12...48,
        "settingsSidebar.iconSlotWidth": 12...48,
        "settingsSidebar.iconPointSize": 8...30,
        "settingsSidebar.iconTextSpacing": 0...30,
        "settingsSidebar.runeFrame": 12...48,
        "settingsSidebar.runeStroke": 0...6,
        "settingsSidebar.categoryFontSize": 8...22,
        "settingsSidebar.subtopicFontSize": 8...22,
        "settingsSidebar.aboutVersionFontSize": 8...22,
        "settingsSidebar.chevronPointSize": 8...22,
        "settingsSidebar.subtopicIndent": 0...80,
        "settingsSidebar.subtopicCornerRadius": 0...20,
        "settingsSidebar.categoryCornerRadius": 0...20,
    ]

    struct Signature: Equatable {
        let exists: Bool
        let modified: Date?
        let size: Int
    }

    private let fileURL: URL
    private let lock = NSLock()
    private var stringValues: [String: [String: String]] = [:]
    private var metricValues: [String: CGFloat] = [:]
    private var lastSignature: Signature?
    private var didLoad = false
    private(set) var lastError: String?

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    func string(key: String, language: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return stringValues[language]?[key]
    }

    func metric(_ key: String, fallback: CGFloat) -> CGFloat {
        lock.lock()
        defer { lock.unlock() }
        return metricValues[key] ?? fallback
    }

    /// Reads the file only when its modification date or size changed since the
    /// previous call. Returns true when the in-memory override set was replaced.
    @discardableResult
    func loadIfChanged() -> Bool {
        let signature = currentSignature()
        lock.lock()
        if didLoad, lastSignature == signature {
            lock.unlock()
            return false
        }
        lock.unlock()

        var strings: [String: [String: String]] = [:]
        var metrics: [String: CGFloat] = [:]
        var error: String?
        if signature.exists {
            do {
                let data = try Data(contentsOf: fileURL)
                let root = try JSONSerialization.jsonObject(with: data)
                guard let document = root as? [String: Any] else {
                    throw OverrideError.invalidDocument
                }
                if let version = document["version"] {
                    guard let number = version as? NSNumber, number.intValue == 1 else {
                        throw OverrideError.unsupportedVersion
                    }
                }
                if let raw = document["strings"] {
                    strings = Self.validStrings(raw)
                }
                if let raw = document["metrics"] {
                    metrics = Self.validMetrics(raw)
                }
            } catch {
                strings = [:]
                metrics = [:]
                self.lastError = "\(error)"
            }
        }

        lock.lock()
        stringValues = strings
        metricValues = metrics
        lastSignature = signature
        didLoad = true
        if error == nil { lastError = nil }
        lock.unlock()
        return true
    }

    private func currentSignature() -> Signature {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path) else {
            return Signature(exists: false, modified: nil, size: 0)
        }
        return Signature(
            exists: true,
            modified: attributes[.modificationDate] as? Date,
            size: (attributes[.size] as? NSNumber)?.intValue ?? 0
        )
    }

    private enum OverrideError: Error {
        case invalidDocument
        case unsupportedVersion
    }

    private static func validStrings(_ raw: Any) -> [String: [String: String]] {
        guard let languages = raw as? [String: Any] else { return [:] }
        var result: [String: [String: String]] = [:]
        for (languageCode, value) in languages {
            guard let language = AppLanguage(rawValue: languageCode),
                  let entries = value as? [String: Any] else { continue }
            var accepted: [String: String] = [:]
            for (key, value) in entries {
                guard LocalizationKey(rawValue: key) != nil,
                      let text = value as? String,
                      let template = baseString(key: key, language: language),
                      placeholders(in: text) == placeholders(in: template) else { continue }
                accepted[key] = text
            }
            result[languageCode] = accepted
        }
        return result
    }

    private static func validMetrics(_ raw: Any) -> [String: CGFloat] {
        guard let entries = raw as? [String: Any] else { return [:] }
        var result: [String: CGFloat] = [:]
        for (key, value) in entries {
            guard let bounds = metricBounds[key],
                  let number = value as? NSNumber,
                  number.doubleValue.isFinite else { continue }
            let metric = CGFloat(number.doubleValue)
            guard bounds.contains(metric) else { continue }
            result[key] = metric
        }
        return result
    }

    private static func baseString(key: String, language: AppLanguage) -> String? {
        func lookup(_ language: AppLanguage) -> String? {
            let candidates = [language.rawValue, language.rawValue.lowercased()]
            for candidate in candidates {
                guard let path = Bundle.trioResources.path(forResource: candidate, ofType: "lproj"),
                      let bundle = Bundle(path: path) else { continue }
                let value = bundle.localizedString(forKey: key, value: nil, table: nil)
                if !value.isEmpty, value != key { return value }
            }
            return nil
        }
        if let value = lookup(language) { return value }
        return language == .english ? nil : lookup(.english)
    }

    private static func placeholders(in value: String) -> [String] {
        let pattern = #"%(?:\d+\$)?[-+0#']*(?:\d+|\*)?(?:\.(?:\d+|\*))?(?:hh|h|ll|l|q|L|z|t|j)?[@dDxXuUoOfFeEgGaAcCsSp%]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return regex.matches(in: value, range: range).compactMap { match in
            Range(match.range, in: value).map { String(value[$0]) }
        }
    }
}
