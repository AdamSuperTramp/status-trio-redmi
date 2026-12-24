import Combine
import CoreGraphics
import SwiftUI
import Foundation

/// The height budget the status panel currently has on the screen it hangs
/// from (issue #237).
///
/// The panel window owns the placement maths; the SwiftUI content needs the
/// same number so its outer scroll view can cap itself and scroll instead of
/// letting the window grow past the screen. `@Published` makes the content
/// re-lay-out after a screen change, a Dock show/hide, or a menu bar geometry
/// change re-computes the cap.
@MainActor
final class StatusPanelLayoutMetrics: ObservableObject {
    private let visibilityChanges = CurrentValueSubject<Bool, Never>(false)
    // Keep one publisher identity across body evaluations. A new subscription
    // would synchronously replay the current demand into every retained row.
    private(set) lazy var visibilityPublisher = visibilityChanges.eraseToAnyPublisher()

    /// The retained hosting tree does not disappear when NSPanel closes.
    /// Deliver demand changes synchronously, independently of SwiftUI layout.
    func setPresented(_ presented: Bool) {
        guard visibilityChanges.value != presented else { return }
        visibilityChanges.send(presented)
    }
    /// The tallest the panel content may become, in points. `nil` before the
    /// first placement, which leaves the content unconstrained.
    @Published private(set) var maximumPanelHeight: CGFloat?
    // Keep the uncapped measurement across screen changes, even if the row
    // count changed while the panel was already scrolling.
    private var naturalHeight: CGFloat?
    var contentHeight: CGFloat? {
        naturalHeight.map { min($0, maximumPanelHeight ?? .infinity) }
    }
    @Published private(set) var fillsWindow = false
    private var contentMeasurementID: UUID?
    private var onContentHeightChange: ((CGFloat) -> Void)?

    func measure(contentHeight: CGFloat, from measurementID: UUID? = nil) {
        guard measurementID == contentMeasurementID else { return }
        guard contentHeight > 0, contentHeight.isFinite, naturalHeight != contentHeight else { return }
        let previous = self.contentHeight
        naturalHeight = contentHeight
        notifyIfChanged(previous)
    }

    private func notifyIfChanged(_ previous: CGFloat?) {
        guard let height = contentHeight, height != previous else { return }
        onContentHeightChange?(height)
    }

    /// Only a real panel supplies a finite viewport. Standalone Settings and
    /// preview hosts still ask for an ideal size with an unbounded proposal.
    func attachWindow(
        measurementID: UUID? = nil,
        onContentHeightChange: @escaping (CGFloat) -> Void
    ) {
        naturalHeight = nil
        contentMeasurementID = measurementID
        self.onContentHeightChange = onContentHeightChange
        fillsWindow = true
    }

    func update(maximumPanelHeight: CGFloat?) {
        guard self.maximumPanelHeight != maximumPanelHeight else { return }
        let previous = contentHeight
        self.maximumPanelHeight = maximumPanelHeight
        notifyIfChanged(previous)
    }
}

private struct StatusPanelVisibilityKey: EnvironmentKey {
    static var defaultValue: AnyPublisher<Bool, Never> { Empty().eraseToAnyPublisher() }
}

extension EnvironmentValues {
    var statusPanelVisibility: AnyPublisher<Bool, Never> {
        get { self[StatusPanelVisibilityKey.self] }
        set { self[StatusPanelVisibilityKey.self] = newValue }
    }
}

private struct StatusPanelAnimatesDisclosuresKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var statusPanelAnimatesDisclosures: Bool {
        get { self[StatusPanelAnimatesDisclosuresKey.self] }
        set { self[StatusPanelAnimatesDisclosuresKey.self] = newValue }
    }
}
