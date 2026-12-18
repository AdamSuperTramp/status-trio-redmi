import AppKit
import XCTest
@testable import StatusTrioCore

final class KeyboardCleaningTests: XCTestCase {
    func testPartialEventMaskCannotReportSuccess() {
        XCTAssertTrue(CleaningInput.coversKeyboard(CleaningInput.mask))
        for type in [NSEvent.EventType.keyDown, .keyUp, .flagsChanged, .systemDefined] {
            XCTAssertFalse(CleaningInput.coversKeyboard(CleaningInput.mask & ~(CGEventMask(1) << type.rawValue)))
        }
    }

    func testMediaAndKeyboardEventsOnly() {
        for type in [NSEvent.EventType.keyDown, .keyUp, .flagsChanged, .systemDefined] {
            XCTAssertNotEqual(CleaningInput.mask & (1 << type.rawValue), 0)
        }
        XCTAssertEqual(CleaningInput.mask & (1 << NSEvent.EventType.leftMouseDown.rawValue), 0)
        XCTAssertTrue(CleaningInput.blockSystemEvent(subtype: 8))
        XCTAssertFalse(CleaningInput.blockSystemEvent(subtype: 7))
        XCTAssertFalse(CleaningInput.blockSystemEvent(subtype: nil))
    }

    func testMediaPressRepeatAndRelease() throws {
        for key in [0, 1, 7, 2, 3, 16, 17, 18] {
            for state in [0xA00, 0xA01, 0xB00] {
                let event = try XCTUnwrap(NSEvent.otherEvent(with: .systemDefined, location: .zero,
                    modifierFlags: .init(rawValue: UInt(state)), timestamp: 0, windowNumber: 0,
                    context: nil, subtype: 8, data1: (key << 16) | state, data2: -1)?.cgEvent)
                XCTAssertEqual(event.type.rawValue, CleaningInput.systemDefined)
                XCTAssertTrue(CleaningInput.blockSystemEvent(subtype: NSEvent(cgEvent: event)?.subtype.rawValue))
            }
        }
    }
}
