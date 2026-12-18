import Foundation

extension DisplayBrightness {
    var isPairedRedmi: Bool {
        !isBuiltin && name == "Mi Monitor" && id == RedmiVolumeReader.uid
    }

    @MainActor
    func panelName(_ localization: Localization) -> String {
        if isBuiltin { return "MacBook Air" }
        return isPairedRedmi ? localization.string(.redmiMonitorName) : name
    }
}

/// Projects a `BrightnessStatus` into panel-ready rows.
@MainActor
enum BrightnessPanelMapper {
    static func map(
        _ status: BrightnessStatus,
        localization: Localization,
        hiddenDisplayIDs: Set<String> = [],
        showsLamp: Bool = false
    ) -> BrightnessPanelState {
        let rows = status.displays
            .filter { !hiddenDisplayIDs.contains($0.id) }
            .map { display in
            let name = display.panelName(localization)
            let percentageText = display.scalar.map(percentText) ?? ""
            let unavailableText = display.canAdjust
                ? nil
                : unavailableText(for: display.source, localization: localization)
            let accessibility: String
            if display.canAdjust {
                accessibility = localization.format(
                    .brightnessRowAccessibility,
                    name,
                    percentageText
                )
            } else {
                accessibility = localization.format(
                    .brightnessRowAccessibilityUnavailable,
                    name,
                    unavailableText ?? ""
                )
            }
            return BrightnessRowState(
                id: display.id,
                name: name,
                isBuiltin: display.isBuiltin,
                scalar: display.canAdjust ? display.scalar : nil,
                canAdjust: display.canAdjust,
                backend: display.backend,
                source: display.source,
                percentageText: percentageText,
                accessibilityLabel: accessibility,
                unavailableText: unavailableText
            )
        }
        return BrightnessPanelState(
            rows: rows,
            transitionGeneration: status.transitionGeneration,
            showsLamp: showsLamp && status.displays.contains(where: { $0.isPairedRedmi })
        )
    }

    static func percentText(_ scalar: Double) -> String {
        let clamped = min(1, max(0, scalar))
        return "\(Int((clamped * 100).rounded()))%"
    }

    private static func unavailableText(
        for source: BrightnessControlSource,
        localization: Localization
    ) -> String {
        switch source {
        case .redmiUSB, .directDDC, .displayServices, .betterDisplay:
            // Adjustable sources never reach here; keep a safe fallback.
            return localization.string(.brightnessUnavailable)
        case .unavailable(let reason):
            switch reason {
            case .appAbsent:
                return localization.string(.brightnessAppAbsent)
            case .noBackend:
                return localization.string(.brightnessNoBackend)
            case .writeNotConfirmed, .unresponsive:
                return localization.string(.brightnessUnresponsive)
            case .resolveFailed, .readFailed, .timeout, .unsupportedVCP:
                return localization.string(.brightnessUnavailable)
            }
        }
    }
}
