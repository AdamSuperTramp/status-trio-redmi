import Foundation

struct PanelRow: Identifiable, Equatable, Sendable {
    let left: PopupSection
    var right: PopupSection?
    var percent = 50
    var id: PopupSection { left }
    var sections: [PopupSection] { [left] + (right.map { [$0] } ?? []) }
}

/// Pairs are independent of visibility and the existing flat module order.
struct PanelColumns: Equatable, Sendable {
    static let eligible: [PopupSection] = [.battery, .network, .vpn, .inputSource]
    private(set) var pairs: [PanelRow] = [.init(left: .battery, right: .network, percent: 35)]

    init() {}

    init?(rows: [PanelRow]) {
        pairs = []
        for row in rows {
            guard let right = row.right else { continue }
            guard (30...70).contains(row.percent), row.left != right,
                  available.contains(row.left), available.contains(right) else { return nil }
            pairs.append(row)
        }
    }

    init?(_ text: String) {
        var decoded: [PanelRow] = []
        if text.isEmpty { self.init(rows: []); return }
        for entry in text.split(separator: ";", omittingEmptySubsequences: false) {
            let fields = entry.components(separatedBy: ":")
            guard fields.count == 3, let left = PopupSection(rawValue: fields[0]),
                  let right = PopupSection(rawValue: fields[1]), let percent = Int(fields[2]) else { return nil }
            decoded.append(PanelRow(left: left, right: right, percent: percent))
        }
        self.init(rows: decoded)
    }

    var encoded: String {
        pairs.compactMap { pair in
            pair.right.map { "\(pair.left.rawValue):\($0.rawValue):\(pair.percent)" }
        }.joined(separator: ";")
    }

    var available: [PopupSection] {
        Self.eligible.filter { section in !pairs.contains { $0.sections.contains(section) } }
    }

    func rows(_ order: [PopupSection], visible: Set<PopupSection>? = nil) -> [PanelRow] {
        var used = Set<PopupSection>()
        return order.compactMap { section in
            guard !used.contains(section) else { return nil }
            let row = pairs.first { $0.sections.contains(section) } ?? PanelRow(left: section)
            used.formUnion(row.sections)
            let shown = row.sections.filter { order.contains($0) && (visible?.contains($0) ?? true) }
            guard let first = shown.first else { return nil }
            return shown.count == 2 ? row : PanelRow(left: first)
        }
    }
}
