import SwiftUI
import UIKit
import XCTest

final class AppearanceModeTests: XCTestCase {
    func testOffersSystemLightAndDarkInThatOrder() {
        XCTAssertEqual(AppearanceMode.allCases, [.system, .light, .dark])
        XCTAssertEqual(AppearanceMode.allCases.map(\.label), ["System", "Light", "Dark"])
    }

    func testSystemIsTheDefault() {
        XCTAssertEqual(AppearanceMode.defaultMode, .system)
    }

    func testMapsToAnInterfaceStyle() {
        XCTAssertEqual(AppearanceMode.system.interfaceStyle, .unspecified)
        XCTAssertEqual(AppearanceMode.light.interfaceStyle, .light)
        XCTAssertEqual(AppearanceMode.dark.interfaceStyle, .dark)
    }

    func testMapsToAColorScheme() {
        XCTAssertNil(AppearanceMode.system.colorScheme)
        XCTAssertEqual(AppearanceMode.light.colorScheme, .light)
        XCTAssertEqual(AppearanceMode.dark.colorScheme, .dark)
    }

    func testStoredValuesRoundTrip() {
        for mode in AppearanceMode.allCases {
            XCTAssertEqual(AppearanceMode(rawValue: mode.rawValue), mode)
        }
    }

    func testAnUnknownStoredValueFallsBackToSystem() {
        XCTAssertEqual(AppearanceMode(stored: "sepia"), .system)
        XCTAssertEqual(AppearanceMode(stored: nil), .system)
        XCTAssertEqual(AppearanceMode(stored: "dark"), .dark)
    }

    func testEachChoiceHasItsOwnIcon() {
        let icons = AppearanceMode.allCases.map(\.systemImage)
        XCTAssertEqual(Set(icons).count, icons.count)
    }
}
