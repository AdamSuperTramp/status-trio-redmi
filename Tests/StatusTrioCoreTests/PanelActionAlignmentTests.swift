import AppKit
import SwiftUI
import XCTest
@testable import StatusTrioCore

@MainActor
final class PanelActionAlignmentTests: XCTestCase {
    func testVolumeControlsCenterMuteAndReadoutWithTheSliderRow() throws {
        let state = try makeVolumeState()
        let probe = try render(
            VolumeControlsView(
                state: state,
                actions: StatusPanelActions(),
                scrollTargets: PopoverScrollTargets(),
                onOpenSoundSettings: {}
            )
        )
        let slider = try XCTUnwrap(probe.subviewFrame(where: { $0 is NSSlider }))
        let center = try XCTUnwrap(probe.subviewCenterY(where: { $0 is NSSlider }))
        let mute = try XCTUnwrap(probe.glyphCenterY(from: 14, to: 38))
        let percent = try XCTUnwrap(probe.glyphCenterY(from: slider.maxX + 5, to: 316))
        XCTAssertEqual(mute, center, accuracy: 1.5)
        XCTAssertEqual(percent, center, accuracy: 1.5)
        XCTAssertGreaterThan(slider.maxX, 264)
    }

    func testVolumeRowShowsEmptyHintInsteadOfSliderWhenNoOutputDevice() throws {
        let probe = try render(
            VolumeControlsView(
                state: try makeEmptyVolumeState(),
                actions: StatusPanelActions(),
                scrollTargets: PopoverScrollTargets(),
                onOpenSoundSettings: {}
            )
        )
        XCTAssertNil(
            probe.subviewCenterY(where: { $0 is NSSlider }),
            "a missing output device must not render a dead volume slider (#378)"
        )
    }

    func testAudioInputRowShowsEmptyHintInsteadOfSliderWhenNoInputDevice() throws {
        let probe = try render(
            AudioInputControlsView(
                state: try makeAudioInputState(hasDevice: false),
                actions: StatusPanelActions(),
                scrollTargets: PopoverScrollTargets(),
                onOpenSoundSettings: {}
            )
        )
        XCTAssertNil(
            probe.subviewCenterY(where: { $0 is NSSlider }),
            "a missing input device must not render a dead input slider (#378)"
        )
    }

    func testBrightnessHasSeparateHeaderAndInlineReadout() throws {
        let state = BrightnessPanelState(rows: [
            BrightnessRowState(
                id: "display",
                name: "Studio Display",
                isBuiltin: false,
                scalar: 0.5,
                canAdjust: true,
                backend: .directDDC,
                source: .directDDC,
                percentageText: "50%",
                accessibilityLabel: "Studio Display brightness",
                unavailableText: nil
            )
        ])
        let probe = try render(
            BrightnessControlsView(
                state: state,
                actions: StatusPanelActions(),
                scrollTargets: PopoverScrollTargets()
            )
        )
        let slider = try XCTUnwrap(probe.subviewFrame(where: { $0 is NSSlider }))
        XCTAssertEqual(slider.maxX, 330 - 14 - PanelLayout.gap - PanelLayout.valueWidth, accuracy: 1)
        XCTAssertEqual(slider.height, PanelLevelSliderMetrics.compactSlotHeight, accuracy: 1)
        let right = CGRect(x: 285, y: 14, width: 31, height: 15)
        XCTAssertNil(probe.glyphCenterY(in: right), "The brightness header has no trailing button")
        XCTAssertNotNil(probe.glyphCenterY(in: right.offsetBy(dx: 0, dy: 22)))
    }

    func testAudioInputControlsCenterMuteAndReadoutWithTheSliderRow() throws {
        let state = try makeAudioInputState(hasDevice: true)
        let probe = try render(
            AudioInputControlsView(
                state: state,
                actions: StatusPanelActions(),
                scrollTargets: PopoverScrollTargets(),
                onOpenSoundSettings: {}
            )
        )
        let actions = probe.trailingGlyphRects(count: 2, minimumX: 280, maxX: 340)
        XCTAssertEqual(actions.count, 1, "the input row must keep only its percentage readout")
        guard let readout = actions.first else { return }

        // Measure the row center from the embedded slider control, not from the
        // bitmap ink: with the thumb hidden until hover the slider's ink no
        // longer anchors the vertical bounds.
        let slider = try XCTUnwrap(probe.subviewFrame(where: { $0 is NSSlider }))
        let rowCenter = try XCTUnwrap(probe.subviewCenterY(where: { $0 is NSSlider }))
        let readoutCenter = try XCTUnwrap(probe.glyphCenterY(in: readout))
        // Limit the mute probe to the slider row: the device list below shares
        // the same leading icon column.
        let muteCenter = try XCTUnwrap(probe.glyphCenterY(
            in: CGRect(x: 14, y: rowCenter - 12, width: 24, height: 24)
        ))
        XCTAssertEqual(muteCenter, rowCenter, accuracy: 1.5)
        XCTAssertEqual(readoutCenter, rowCenter, accuracy: 1.5)
        XCTAssertGreaterThan(slider.maxX, 264)
    }

    func testNetworkRowsCenterChevronWithTheSummaryContent() throws {
        for intent in [PanelSummaryIntent.wifiDetails, .wiredDetails] {
            let state = PanelSummaryState(
                title: intent == .wiredDetails ? "USB Ethernet" : "Example Network",
                subtitle: "192.168.1.20 · 5 GHz",
                measurements: nil,
                symbol: .symbol(
                    name: intent == .wiredDetails ? "cable.connector" : "wifi",
                    variableValue: nil,
                    fallback: nil
                ),
                tint: .secondary,
                accessibilityLabel: "Network",
                accessibilityValue: "Connected",
                showsSettings: true,
                intent: intent
            )
            let probe = try render(
                NetworkStatusView(
                    state: state,
                    onOpenWiFiDetails: { _ in },
                    onOpenWiredDetails: {},
                    onRequestNameAccess: {},
                    onOpenWiFiSettings: {},
                    onOpenNetworkSettings: {},
                    onOpenLocationSettings: {}
                )
            )
            let actions = probe.trailingGlyphRects(count: 2, minimumX: 254)
            XCTAssertEqual(actions.count, 1, "\(intent) must render only the chevron")
            guard actions.count == 1 else { continue }

            let contentCenter = try XCTUnwrap(
                probe.glyphCenterY(
                    from: 14 + PanelSummaryActionMetrics.hitTarget + 10,
                    to: actions[0].minX - 10
                )
            )
            for (name, rect) in zip(["chevron"], actions) {
                let center = try XCTUnwrap(probe.glyphCenterY(in: rect))
                XCTAssertEqual(
                    center,
                    contentCenter,
                    accuracy: 0.5,
                    "\(intent) \(name) center \(center) must match \(contentCenter)"
                )
            }
        }
    }

    func testInputSourceRowCentersChevronAndSettingsWithTheSummaryContent() throws {
        let state = InputSourcePanelState(
            title: "输入法",
            currentName: "微信输入法",
            rows: [],
            emptyMessage: nil,
            failureText: nil,
            openSettingsLabel: "打开键盘设置"
        )
        let probe = try render(
            InputSourceStatusView(
                state: state,
                onOpen: {},
                onOpenKeyboardSettings: {}
            )
        )
        let actions = probe.trailingGlyphRects(count: 2, minimumX: 200)
        XCTAssertEqual(actions.count, 2, "input source must render chevron and Settings")
        guard actions.count == 2 else { return }

        let contentCenter = try XCTUnwrap(
            probe.glyphCenterY(
                from: 14 + PanelSummaryActionMetrics.hitTarget + 10,
                to: actions[0].minX - 10
            )
        )
        for (name, rect) in zip(["chevron", "settings"], actions) {
            let center = try XCTUnwrap(probe.glyphCenterY(in: rect))
            XCTAssertEqual(
                center,
                contentCenter,
                accuracy: 0.5,
                "\(name) center \(center) must match the two-line content center \(contentCenter)"
            )
        }
    }

    func testNamedBrightnessSliderReservesOneLabelColumnAfterIcon() throws {
        let volumeProbe = try render(
            VolumeControlsView(
                state: try makeVolumeState(),
                actions: StatusPanelActions(),
                scrollTargets: PopoverScrollTargets(),
                onOpenSoundSettings: {}
            )
        )
        let micProbe = try render(
            AudioInputControlsView(
                state: try makeAudioInputState(hasDevice: true),
                actions: StatusPanelActions(),
                scrollTargets: PopoverScrollTargets(),
                onOpenSoundSettings: {}
            )
        )
        let brightnessProbe = try render(
            BrightnessControlsView(
                state: BrightnessPanelState(rows: [
                    BrightnessRowState(
                        id: "display",
                        name: "Studio Display",
                        isBuiltin: false,
                        scalar: 0.5,
                        canAdjust: true,
                        backend: .directDDC,
                        source: .directDDC,
                        percentageText: "50%",
                        accessibilityLabel: "Studio Display brightness",
                        unavailableText: nil
                    )
                ]),
                actions: StatusPanelActions(),
                scrollTargets: PopoverScrollTargets()
            )
        )

        let xSources: [(String, CGFloat?)] = [
            ("volume", volumeProbe.subviewFrame(where: { $0 is NSSlider })?.minX),
            ("mic", micProbe.subviewFrame(where: { $0 is NSSlider })?.minX),
            ("brightness", brightnessProbe.subviewFrame(where: { $0 is NSSlider })?.minX)
        ]
        let sliders = xSources.compactMap { $0.1 }
        XCTAssertEqual(sliders.count, 3, "all three rows must render an NSSlider")
        guard sliders.count == 3 else { return }
        let reference = try XCTUnwrap(sliders.first)
        for (name, x) in xSources {
            XCTAssertNotNil(x, "\(name) slider must have a measurable leading x")
            if let x {
                XCTAssertEqual(
                    x,
                    reference + (name == "brightness" ? PanelLayout.nameWidth + PanelLayout.gap : 0),
                    accuracy: 0.5,
                    "\(name) slider must respect its label column"
                )
            }
        }
    }

    /// Issue #314: the trailing action cluster has to stay on shared columns
    /// even when one row shows the optional power button and another does not.
    /// Rows are right-anchored, so the gear and the chevron must keep the same
    /// horizontal centre whether or not the power button is present.
    func testWiFiTrailingColumnsStayAlignedWhenPowerButtonIsOptional() throws {
        let withPower = try render(makeNetworkRow(showsPower: true))
        let withoutPower = try render(makeNetworkRow(showsPower: false))

        let powered = withPower.trailingGlyphRects(count: 3, minimumX: 255)
        let unpowered = withoutPower.trailingGlyphRects(count: 2, minimumX: 255)
        XCTAssertEqual(powered.count, 2)
        XCTAssertEqual(unpowered.count, 1)
        guard powered.count == 2, unpowered.count == 1 else { return }
        XCTAssertEqual(
            powered[1].midX, unpowered[0].midX, accuracy: 0.5,
            "the chevron must stay in the same column when the power button is removed"
        )
    }

    private func makeNetworkRow(showsPower: Bool) -> NetworkStatusView {
        NetworkStatusView(
            showsWiFiPowerControl: showsPower,
            wifiPowerIsOn: true,
            wifiPowerCanSet: true,
            wifiPowerRequiresConfirmation: false,
            wifiPowerFailed: false,
            state: PanelSummaryState(
                title: "Example Network",
                subtitle: "192.168.1.20 · 5 GHz",
                measurements: nil,
                symbol: .symbol(name: "wifi", variableValue: nil, fallback: nil),
                tint: .secondary,
                accessibilityLabel: "Network",
                accessibilityValue: "Connected",
                showsSettings: true,
                intent: .wifiDetails
            ),
            onOpenWiFiDetails: { _ in },
            onOpenWiredDetails: {},
            onRequestNameAccess: {},
            onOpenWiFiSettings: {},
            onOpenNetworkSettings: {},
            onOpenLocationSettings: {}
        )
    }

    private func render<V: View>(_ view: V) throws -> SummaryActionAlignmentProbe {
        let suite = "StatusTrioCoreTests.PanelActionAlignment.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removeTestSuite(named: suite) }
        let localization = Localization(defaults: defaults, preferredLanguages: ["en"])

        let hosting = NSHostingView(
            rootView: view
                .padding(14)
                .frame(width: 330)
                .background(Color(white: 0.96))
                .environmentObject(localization)
                .environment(\.colorScheme, .light)
        )
        hosting.appearance = NSAppearance(named: .aqua)
        hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
        hosting.layoutSubtreeIfNeeded()
        hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
        hosting.layoutSubtreeIfNeeded()
        return try XCTUnwrap(SummaryActionAlignmentProbe(hosting))
    }

    private func makeVolumeState() throws -> VolumePanelState {
        let suite = "StatusTrioCoreTests.VolumeActionAlignment.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removeTestSuite(named: suite) }
        let localization = Localization(defaults: defaults, preferredLanguages: ["en"])
        return AudioPanelMapper.volume(
            VolumeStatus(
                scalar: 0.4,
                isMuted: false,
                deviceName: "MacBook Pro Speakers",
                outputDevices: [
                    AudioOutputDevice(
                        id: 1,
                        name: "MacBook Pro Speakers",
                        isCurrent: true
                    )
                ]
            ),
            controllerAvailable: true,
            deviceList: AudioOutputListPreferences(visibleLimit: nil),
            localization: localization
        )
    }

    private func makeEmptyVolumeState() throws -> VolumePanelState {
        let suite = "StatusTrioCoreTests.EmptyVolumeActionAlignment.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removeTestSuite(named: suite) }
        let localization = Localization(defaults: defaults, preferredLanguages: ["en"])
        return AudioPanelMapper.volume(
            VolumeStatus(
                scalar: nil,
                isMuted: false,
                deviceName: nil,
                outputDevices: []
            ),
            controllerAvailable: true,
            deviceList: AudioOutputListPreferences(visibleLimit: nil),
            localization: localization
        )
    }

    private func makeAudioInputState(hasDevice: Bool) throws -> AudioInputPanelState {
        let suite = "StatusTrioCoreTests.AudioInputActionAlignment.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removeTestSuite(named: suite) }
        let localization = Localization(defaults: defaults, preferredLanguages: ["en"])
        let device = AudioInputDevice(id: 11, uid: "layout-mic", name: "Studio Mic")
        // With no input device the reader also reports no name, level or
        // controllable volume; keeping those would describe a live row.
        return AudioPanelMapper.input(
            AudioInputStatus(
                devices: hasDevice ? [device] : [],
                defaultDeviceID: hasDevice ? device.id : nil,
                deviceName: hasDevice ? device.name : nil,
                scalar: hasDevice ? 0.5 : nil,
                canSetVolume: hasDevice,
                muteState: hasDevice ? AudioInputMuteState.unmuted : nil,
                canSetMute: hasDevice,
                isRefreshing: false,
                isBusy: false,
                error: nil
            ),
            localization: localization
        )
    }
}
