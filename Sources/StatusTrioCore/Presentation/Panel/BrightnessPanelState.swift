import Foundation

/// One display row in the brightness section.
struct BrightnessRowState: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let isBuiltin: Bool
    /// 0...1, or nil when the value is unknown or unreadable.
    let scalar: Double?
    let canAdjust: Bool
    let backend: BrightnessBackend
    let source: BrightnessControlSource
    let percentageText: String
    let accessibilityLabel: String
    /// A short explanation shown instead of the percentage when unavailable.
    let unavailableText: String?

    var symbolName: String {
        isBuiltin ? "laptopcomputer" : "display"
    }

}

/// The brightness panel section's fully resolved state.
struct BrightnessPanelState: Equatable, Sendable {
    let rows: [BrightnessRowState]
    let transitionGeneration: UInt64

    let showsLamp: Bool

    init(rows: [BrightnessRowState], transitionGeneration: UInt64 = 0, showsLamp: Bool = false) {
        self.showsLamp = showsLamp
        self.rows = rows
        self.transitionGeneration = transitionGeneration
    }

    var isEmpty: Bool { rows.isEmpty && !showsLamp }

    static let placeholder = BrightnessPanelState(rows: [])
}
