import Foundation
@testable import StatusTrioCore

@main struct VerifyBrightness {
    @MainActor static func main() async {
        let monitor = BrightnessMonitor()
        var state = BrightnessStatus.placeholder
        let reader = Task { @MainActor in
            for await update in monitor.updates { state = update }
        }
        defer { reader.cancel(); monitor.stop() }
        monitor.start()
        monitor.setDetailsVisible(true)
        monitor.refresh()
        try? await Task.sleep(for: .seconds(3))
        let loc = Localization(defaults: .standard, preferredLanguages: ["zh-Hans"])
        let rows = BrightnessPanelMapper.map(state, localization: loc).rows
        for row in rows { print(row.name, row.percentageText, row.canAdjust, row.source) }
        guard let air = rows.first(where: { $0.isBuiltin && $0.canAdjust }),
              let mi = rows.first(where: { $0.source == .redmiUSB && $0.canAdjust }),
              let a = air.scalar, let m = mi.scalar, m >= 0.01 else { fatalError("missing slider") }
        guard ProcessInfo.processInfo.environment["REDMI_VERIFY_BRIGHTNESS"] == "1" else { return }
        func value(_ id: String) -> Double {
            state.displays.first { $0.id == id }?.scalar ?? -1
        }
        let nextA = a > 0.5 ? a - 0.04 : a + 0.04
        monitor.setBrightness(nextA, forDisplayID: air.id)
        try? await Task.sleep(for: .milliseconds(500))
        let observedA = value(air.id)
        let native = DisplayServicesBrightnessController(displayID: LiveDisplayCatalog().currentDisplays().first { $0.id == air.id }!.displayID) { _ in }
        native.start()
        native.setBrightness(a)
        try? await Task.sleep(for: .milliseconds(800))
        native.stop()
        let restoredA = value(air.id)
        print("Air slider / native change", a, observedA, restoredA)
        let nextM = m > 0.5 ? m - 0.01 : m + 0.01
        monitor.setBrightness(nextM, forDisplayID: mi.id)
        try? await Task.sleep(for: .seconds(3))
        let observedM = value(mi.id)
        let restored = await RedmiBrightness.perform(Int((m * 100).rounded()))
        DistributedNotificationCenter.default().postNotificationName(RedmiBrightness.changed,
            object: "org.hammerspoon.Hammerspoon", userInfo: nil, deliverImmediately: true)
        try? await Task.sleep(for: .seconds(3))
        print("Mi slider / external change / notification", m, observedM, restored ?? -1, value(mi.id))
        precondition(abs(observedA-nextA)<0.02 && abs(restoredA-a)<0.02)
        precondition(abs(observedM-nextM)<0.001 && restored == m && value(mi.id)==m)
    }
}
