import Foundation

/// How tall one quick-action tile is, independent of how many share a row.
///
/// The panel width is fixed, so the columns alone decide the tile width; this
/// setting decides the height for every column count.
enum QuickActionTileHeight: String, CaseIterable, Identifiable, Sendable {
    case compact
    case standard
    case loose

    var id: Self { self }

    /// The tile height in points, the same at two, three, four or five columns.
    var points: CGFloat {
        switch self {
        case .compact: 50
        case .standard: 56
        case .loose: 66
        }
    }

    /// The shortest preset uses the compact glyph and type metrics; five
    /// columns need them too because the tile gets narrow.
    var usesCompactMetrics: Bool { self == .compact }

    var titleKey: LocalizationKey {
        switch self {
        case .compact: .settingsQuickActionsHeightCompact
        case .standard: .settingsQuickActionsHeightStandard
        case .loose: .settingsQuickActionsHeightLoose
        }
    }
}
