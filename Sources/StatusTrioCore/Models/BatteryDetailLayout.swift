import Foundation

struct BatteryDetailLayout: Equatable, Sendable {
    enum Field: String, CaseIterable, Sendable {
        case source, remaining, power, capacity, temperature, cycles, condition, voltage, current, sampled, uptime, adapter, port

        var key: LocalizationKey {
            switch self {
            case .source: .batteryDetailSource
            case .remaining: .batteryDetailsRemaining
            case .power: .batteryDetailsPower
            case .capacity: .batteryDetailsMaxCapacity
            case .temperature: .batteryDetailsTemperature
            case .cycles: .batteryDetailsCycles
            case .condition: .batteryDetailsBatteryCondition
            case .voltage: .batteryDetailsVoltage
            case .current: .batteryDetailsCurrent
            case .sampled: .batteryDetailsSampled
            case .uptime: .batteryDetailsUptime
            case .adapter: .batteryDetailsAdapter
            case .port: .batteryDetailsInputPort
            }
        }

        func matches(_ id: String) -> Bool {
            if self == .power {
                return [LocalizationKey.batteryDetailsDischarging, .batteryDetailsCharging,
                        .batteryDetailsSystemPower, .batteryDetailsWatt].contains { $0.rawValue == id }
            }
            return key.rawValue == id
        }
    }

    var order = Field.allCases
    var visible: Set<Field> = [.source, .remaining, .power, .capacity, .temperature, .cycles]
    var showsSwitch = true
    init() {}

    // A signed list preserves hidden fields' positions across export and restore.
    var encoded: String {
        ([showsSwitch ? "on" : "off"] + order.map { (visible.contains($0) ? "+" : "-") + $0.rawValue })
            .joined(separator: ",")
    }

    init?(_ encoded: String) {
        let parts = encoded.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.first == "on" || parts.first == "off" else { return nil }
        showsSwitch = parts.first == "on"
        order = []
        visible = []
        for item in parts.dropFirst() {
            guard item.first == "+" || item.first == "-",
                  let field = Field(rawValue: String(item.dropFirst())), !order.contains(field) else { return nil }
            order.append(field)
            if item.first == "+" { visible.insert(field) }
        }
        guard order.count == Field.allCases.count else { return nil }
    }
}
