// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest

final class SledUITests: XCTestCase {
    /// Opens the app, presses Play, and checks the audio callback really fires kicks in time.
    @MainActor func testPlays() throws {
        let app = XCUIApplication()
        app.launch()
        app.buttons["play"].tap()
        XCTAssertTrue(app.staticTexts["Playing"].waitForExistence(timeout: 10))
        func hits() -> Int { Int(app.staticTexts["hits"].label) ?? -1 }
        let a = hits(), t = Date()
        Thread.sleep(forTimeInterval: 6)
        let b = hits(), beats = Date().timeIntervalSince(t) * 2
        XCTAssertEqual(Double(b - a), beats, accuracy: 3)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "playing"; shot.lifetime = .keepAlways
        add(shot)
    }
}
