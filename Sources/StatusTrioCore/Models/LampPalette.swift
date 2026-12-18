import Foundation

/// IDs 0...4 retain the native order. IDs 5...16 map to fixed firmware values 1...12.
struct LampPalette: Codable, Equatable {
    static let key = "redmiLamp.palette.v1"
    static let defaults = [0, 1, 2, 3, 4, 12, 13, 16]
    static let modes = [0, 2, 1, 3]
    var modeOrder = modes
    var enabledModes = Set(modes)
    var order = defaults + (5...16).filter { !defaults.contains($0) }
    var enabled = Set(defaults)
    var aliases = [Int: String]()
    var columns = 8
    var independent = true
    var colors: [Int] { order.filter { enabled.contains($0) } }
    var visibleModes: [Int] { modeOrder.filter { enabledModes.contains($0) } }

    static func decode(_ data: Data) -> Self {
        guard let value = try? JSONDecoder().decode(Self.self, from: data),
              value.order.sorted() == Array(0...16), value.modeOrder.sorted() == Array(0...3),
              !value.enabled.isEmpty, value.enabled.isSubset(of: value.order),
              !value.enabledModes.isEmpty, value.enabledModes.isSubset(of: modes),
              (4...10).contains(value.columns),
              value.aliases.allSatisfy({ (0...16).contains($0.key) && (1...24).contains($0.value.count) })
        else { return Self() }
        return value
    }

    mutating func resetColors() {
        order = Self().order
        enabled = Set(Self.defaults)
        aliases = [:]
        columns = 8
    }

    func name(_ id: Int, chinese: Bool) -> String {
        if let alias = aliases[id] { return alias }
        let names = chinese
            ? ["冰蓝","流金","天青","草地","日落","蓝","浅蓝","青","绿","黄绿","金黄","橙","纯红","品红","深紫","紫","蓝紫"]
            : ["Ice","Gold","Cyan","Grass","Sunset","Blue","Sky blue","Aqua","Green","Lime","Golden yellow","Orange","Red","Magenta","Deep purple","Purple","Blue violet"]
        return names[id]
    }

    static func modeNames(chinese: Bool) -> [String] {
        chinese ? ["照明","同色","纯色","七彩","已关闭"] : ["Light","Sync","Solid","Rainbow","Off"]
    }
}
