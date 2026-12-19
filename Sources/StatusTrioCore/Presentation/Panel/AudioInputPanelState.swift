import Foundation

/// Opaque selected-device identity used only to detect an input switch.
/// It intentionally excludes UID, name, and presentation metadata.
struct PanelAudioInputIdentity: Equatable, Hashable, Sendable {
    private let value: UInt32

    init(rawValue: UInt32) {
        value = rawValue
    }
}

struct AudioInputListPreferences: Equatable, Sendable {
    let order: [String]
    let hiddenUIDs: Set<String>
    let visibleLimit: Int?
    let aliasesByUID: [String: String]

    init(
        order: [String] = [],
        hiddenUIDs: Set<String> = [],
        visibleLimit: Int? = 5,
        aliasesByUID: [String: String] = [:]
    ) {
        self.order = order
        self.hiddenUIDs = hiddenUIDs
        self.visibleLimit = visibleLimit.map { max(0, $0) }
        self.aliasesByUID = aliasesByUID
    }

    static let `default` = Self()
}

struct AudioInputPanelState: Equatable, Sendable {
    let summary: PanelSummaryState
    let selectedDeviceIdentity: PanelAudioInputIdentity?
    let scalar: Double?
    let percentageText: String
    let muteSymbol: String
    let muteTint: PanelTint
    let muteHelp: String
    let muteState: AudioInputMuteState?
    let canAdjust: Bool
    let canMute: Bool
    /// A blocking command that should disable controls and show progress.
    let isBusy: Bool
    let errorText: String?
    let showsDeviceList: Bool
    /// Complete rows stay resolved in display order. The view owns only whether
    /// its local disclosure is expanded.
    let rows: [PanelAudioDeviceRow]
    let visibleLimit: Int?
    let expandLabel: String
    let collapseLabel: String
    let sliderLabel: String
    let completedScalarRequestID: UUID?
    /// Shown when the locked target is not currently available. The lock stays
    /// remembered, and selecting another input is allowed only as a temporary
    /// system choice until the target returns.
    let inputLockUnavailableText: String?
    var inputLockUnavailableHelp: String? = nil

    /// A readable level or a selected current input keeps the slider usable even
    /// while the device list is still loading.
    var hasUsableInput: Bool {
        scalar != nil || selectedDeviceIdentity != nil
    }

    /// Only a full mute dims the input device badges. Partial mute has no
    /// per-device truth and keeps its existing minus-badge on the control row.
    var dimsDeviceBadges: Bool { muteState == .muted }

    var hasHiddenRows: Bool {
        OutputDeviceListPresentation.canToggleExpansion(for: rows, limit: visibleLimit)
    }

    func visibleRows(expanded: Bool) -> [PanelAudioDeviceRow] {
        OutputDeviceListPresentation.visibleDevices(
            from: rows,
            limit: visibleLimit,
            isExpanded: expanded
        )
    }
}
