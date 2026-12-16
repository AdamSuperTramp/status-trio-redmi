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
