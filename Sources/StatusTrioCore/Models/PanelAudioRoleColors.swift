import Foundation

/// The three functional roles whose colour identifies what a control does.
/// A role is not a device: the same headphones can use the Bluetooth, output
/// and input roles in different sections of the status panel.
enum PanelAudioRole: String, CaseIterable, Hashable, Sendable {
    case bluetooth
    case output
    case input
}

/// A role's colour choice. `.roleDefault` resolves to the appearance-aware
/// default role colour; a custom colour is one opaque sRGB value for both
/// appearances.
enum PanelAudioRoleColorSelection: Equatable, Hashable, Sendable {
    case roleDefault
    case custom(IconRGBA)

    static let `default` = Self.roleDefault

    var customColor: IconRGBA? {
        guard case let .custom(color) = self else { return nil }
        return color.normalized()
    }

    static func opaqueCustom(_ color: IconRGBA) -> Self {
        let normalized = color.normalized()
        return .custom(IconRGBA(
            red: normalized.red,
            green: normalized.green,
            blue: normalized.blue,
            alpha: 1
        ))
    }
}

extension PanelAudioRoleColorSelection {
    var storageValue: String {
        switch self {
        case .roleDefault:
            return "default"
        case let .custom(color):
            let normalized = color.normalized()
            return "custom:\(normalized.red),\(normalized.green),\(normalized.blue),1"
        }
    }

    static func parse(storageValue: String) -> Self? {
        if storageValue == "default" {
            return .roleDefault
        }
        guard storageValue.hasPrefix("custom:") else { return nil }
        let parts = storageValue.dropFirst("custom:".count)
            .split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 4,
              let red = Double(parts[0]),
              let green = Double(parts[1]),
              let blue = Double(parts[2]),
              let alpha = Double(parts[3]),
              [red, green, blue].allSatisfy({ $0.isFinite && (0...1).contains($0) }),
              alpha == 1 else {
            return nil
        }
        return .custom(IconRGBA(red: red, green: green, blue: blue, alpha: 1))
    }

    init(storageValue: String) {
        self = Self.parse(storageValue: storageValue) ?? .default
    }
}

/// Machine-local panel colours for the Bluetooth, audio output and audio input
/// roles. All three choices travel together in settings export/import.
struct PanelAudioRoleColors: Equatable, Hashable, Sendable {
    var bluetooth: PanelAudioRoleColorSelection = .default
    var output: PanelAudioRoleColorSelection = .default
    var input: PanelAudioRoleColorSelection = .default

    static let `default` = Self()

    init(
        bluetooth: PanelAudioRoleColorSelection = .default,
        output: PanelAudioRoleColorSelection = .default,
        input: PanelAudioRoleColorSelection = .default
    ) {
        self.bluetooth = bluetooth
        self.output = output
        self.input = input
    }

    init(storageValues: [String: String]) {
        bluetooth = storageValues[PanelAudioRole.bluetooth.rawValue]
            .flatMap(PanelAudioRoleColorSelection.parse(storageValue:)) ?? .default
        output = storageValues[PanelAudioRole.output.rawValue]
            .flatMap(PanelAudioRoleColorSelection.parse(storageValue:)) ?? .default
        input = storageValues[PanelAudioRole.input.rawValue]
            .flatMap(PanelAudioRoleColorSelection.parse(storageValue:)) ?? .default
    }

    var storageValues: [String: String] {
        Dictionary(uniqueKeysWithValues: PanelAudioRole.allCases.map {
            ($0.rawValue, self[$0].storageValue)
        })
    }

    var hasCustomColor: Bool {
        PanelAudioRole.allCases.contains { self[$0].customColor != nil }
    }

    subscript(role: PanelAudioRole) -> PanelAudioRoleColorSelection {
        get {
            switch role {
            case .bluetooth: bluetooth
            case .output: output
            case .input: input
            }
        }
        set {
            switch role {
            case .bluetooth: bluetooth = newValue
            case .output: output = newValue
            case .input: input = newValue
            }
        }
    }

    mutating func reset(_ role: PanelAudioRole) {
        self[role] = .default
    }

    mutating func resetAll() {
        bluetooth = .default
        output = .default
        input = .default
    }
}
