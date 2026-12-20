import AppKit
import SwiftUI
import XCTest
@testable import StatusTrioCore

@MainActor
final class ChargeToFullNowLayoutTests: XCTestCase {
    func testAvailableButtonAddsASeparateRowAtTheTopOfBatteryDetails() throws {
        let hidden = try render(.hidden)
        let available = try render(.available)

        XCTAssertEqual(hidden.width, 330, accuracy: 1)
        XCTAssertEqual(available.width, 330, accuracy: 1)
        XCTAssertGreaterThan(available.height, hidden.height + 20)
    }

    func testUnavailableRendersNothingInsteadOfReservingSpace() throws {
        let hidden = try render(.hidden)
        let unavailable = try render(.unavailable)
        XCTAssertEqual(unavailable.height, hidden.height, accuracy: 1)
    }

    func testChargingStatusAndCancelShareTheActionButtonRow() throws {
        let available = try render(.available)
        let charging = try render(.chargingToFull)

        XCTAssertEqual(charging.width, 330, accuracy: 1)
        XCTAssertEqual(charging.height, available.height, accuracy: 1)
    }

    func testEverySupportedLanguageFitsThePanelForAllButtonStates() throws {
        XCTAssertEqual(AppLanguage.allCases.count, 2)

        for language in AppLanguage.allCases {
            for presentation in [
                ChargeToFullNowPresentation.available,
                .applying,
                .chargingToFull,
                .chargingToFullWithoutCancel,
                .failed,
                .unavailable,
                .cancelling,
                .cancelFailed(reason: .rejected)
            ] {
                let size = try render(presentation, language: language)
                XCTAssertEqual(
                    size.width,
                    330,
                    accuracy: 1,
                    "\(language.rawValue) must keep the fixed popover width"
                )
                XCTAssertLessThan(
                    size.height,
                    360,
                    "\(language.rawValue) produced an unexpectedly tall \(presentation) page"
                )
            }
        }
    }

    private func render(
        _ presentation: ChargeToFullNowPresentation,
        language: AppLanguage = .english
    ) throws -> NSSize {
        let suite = "StatusTrioCoreTests.ChargeToFullNowLayout.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removeTestSuite(named: suite) }
        let localization = Localization(
            defaults: defaults,
            preferredLanguages: [language.rawValue]
        )
        let state = PanelDetailState(
            title: localization.string(.settingsTabBattery),
            rows: [],
            isLoading: false,
            errorText: nil,
            explanation: nil
        )
        let view = BatteryDetailsView(
            state: state,
            onBack: {},
            onOpenBatterySettings: {},
            onCopyValue: { _ in },
            onAppear: {},
            percentage: 80,
            chargeToFullNow: presentation,
            onChargeToFullNow: {}
        )
        .padding(14)
        .frame(width: 330)
        .background(Color(white: 0.96))
        .environmentObject(localization)
        .environment(\.layoutDirection, language.layoutDirection)
        .environment(\.colorScheme, .light)

        let hosting = NSHostingView(rootView: view)
        hosting.appearance = NSAppearance(named: .aqua)
        hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
        hosting.layoutSubtreeIfNeeded()
        hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
        hosting.layoutSubtreeIfNeeded()
        return hosting.fittingSize
    }
}
