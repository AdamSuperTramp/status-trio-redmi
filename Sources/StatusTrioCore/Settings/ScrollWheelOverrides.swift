import Foundation

enum ScrollWheelOverrideKind: String, Codable, CaseIterable, Identifiable {
    case output, brightness, input
    var id: String { rawValue }
}

struct ScrollWheelOverride: Codable, Equatable, Identifiable {
    var id = UUID()
    var kind: ScrollWheelOverrideKind?
    var deviceID: String?
    var deviceName: String?
    var percent: Double = 10
}

extension SettingsStore {
    func setBrightnessWheelStep(_ percent: Double, displayID: String, name: String) {
        guard !displayID.isEmpty, Self.popupScrollWheelStepPercentRange.contains(percent) else { return }
        if let index = scrollWheelOverrides.firstIndex(where: {
            $0.kind == .brightness && $0.deviceID == displayID
        }) {
            scrollWheelOverrides[index].percent = percent
        } else {
            scrollWheelOverrides.append(ScrollWheelOverride(
                kind: .brightness, deviceID: displayID, deviceName: name, percent: percent
            ))
        }
    }
}
