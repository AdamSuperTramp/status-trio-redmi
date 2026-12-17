import SwiftUI
import XCTest
@testable import StatusTrioCore

final class AppLanguageTests: XCTestCase {
    func testSupportsTwoLanguages() {
        XCTAssertEqual(AppLanguage.allCases.count, 2)
    }

    func testResolvesChineseScriptAndRegionVariants() {
        XCTAssertEqual(AppLanguage.resolved(preferredLanguages: ["zh-CN"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.resolved(preferredLanguages: ["zh-Hans-CN"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.resolved(preferredLanguages: ["zh-TW"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.resolved(preferredLanguages: ["zh-Hant-HK"]), .simplifiedChinese)
    }

    func testResolvesBaseLanguageVariants() {
        XCTAssertEqual(AppLanguage.resolved(preferredLanguages: ["en-US"]), .english)
        XCTAssertEqual(AppLanguage.resolved(preferredLanguages: ["ja-JP"]), .english)
        XCTAssertEqual(AppLanguage.resolved(preferredLanguages: ["pt-BR"]), .english)
        XCTAssertEqual(AppLanguage.resolved(preferredLanguages: ["pt"]), .english)
    }

    func testUsesFirstSupportedSystemPreferenceThenEnglishFallback() {
        XCTAssertEqual(
            AppLanguage.resolved(preferredLanguages: ["fr-CA", "de-DE"]),
            .english
        )
        XCTAssertEqual(AppLanguage.resolved(preferredLanguages: ["yue-Hant"]), .english)
    }

}
