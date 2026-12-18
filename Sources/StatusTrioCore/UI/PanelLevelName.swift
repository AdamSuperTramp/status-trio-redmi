import SwiftUI

/// Local display-only labels. Neither device matching nor settings transfer uses these keys.
enum PanelLevelName: Equatable {
    case builtin, monitor, lamp, external(String, String)

    static func display(id: String, builtin: Bool, name: String) -> Self {
        if builtin { return .builtin }
        return id == RedmiVolumeReader.uid ? .monitor : .external(id, name)
    }

    var key: String {
        let suffix: String
        switch self {
        case .builtin: suffix = "builtin"
        case .monitor: suffix = "monitor"
        case .lamp: suffix = "lamp"
        case let .external(id, _): suffix = "external." + Data(id.utf8).base64EncodedString()
        }
        return "panel.levelLabel." + suffix
    }

    func resolved(_ input: String, chinese: Bool) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        switch self {
        case .builtin: return "MacAir"
        case .monitor: return chinese ? "Mi屏" : "Mi"
        case .lamp: return chinese ? "氛围灯" : "Lamp"
        case let .external(_, name): return name
        }
    }
}

struct PanelLevelLabel: View {
    @EnvironmentObject private var localization: Localization
    @AppStorage private var alias: String
    let device: PanelLevelName
    let detail: String

    init(_ device: PanelLevelName, detail: String) {
        self.device = device
        self.detail = detail
        _alias = AppStorage(wrappedValue: "", device.key)
    }

    var body: some View {
        let title = device.resolved(alias, chinese: localization.resolvedLanguage == .simplifiedChinese)
        Text(title)
            .panelText(.name)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: PanelLayout.nameWidth, alignment: .leading)
            .help(title == detail ? title : title + " · " + detail)
    }
}

struct PanelLevelNameSetting: View {
    @EnvironmentObject private var localization: Localization
    @AppStorage private var alias: String
    let device: PanelLevelName

    init(_ device: PanelLevelName) {
        self.device = device
        _alias = AppStorage(wrappedValue: "", device.key)
    }

    var body: some View {
        let chinese = localization.resolvedLanguage == .simplifiedChinese
        let title = chinese ? "面板简称" : "Panel label"
        SettingsRow("textformat", tint: .orange, title: title) {
            TextField(device.resolved("", chinese: chinese), text: $alias)
                .font(PanelText.name.font())
                .frame(width: 140)
                .accessibilityLabel(title)
                .help(chinese ? "留空恢复默认名称" : "Clear to restore the default label")
        }
    }
}
