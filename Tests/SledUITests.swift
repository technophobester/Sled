// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest

final class SledUITests: XCTestCase {
    @MainActor lazy var app = XCUIApplication()
    override func setUp() { super.setUp(); continueAfterFailure = true }

    @MainActor func shot(_ name: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    @MainActor func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    @MainActor func value(_ id: String) -> String { el(id).value as? String ?? "" }

    @MainActor func testWholeInstrument() throws {
        app.launch()
        XCTAssertTrue(el("play").waitForExistence(timeout: 20)); shot("1 start")
        el("track1").tap(); XCTAssertEqual(el("target").label, "Snare", "an ordinary button"); el("track0").tap()
        // steps
        XCTAssertEqual(value("step1"), "off"); el("step1").tap(); XCTAssertEqual(value("step1"), "on")
        el("undo").tap(); XCTAssertEqual(value("step1"), "off", "undo")
        // hold a step, move the pad: only that step changes
        let before = value("pad1")
        el("step4").press(forDuration: 0.6)
        XCTAssertTrue(el("target").label.contains("only step 5"), el("target").label)
        el("pad1").coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.2)).tap()
        let locked = value("pad1"); XCTAssertNotEqual(locked, before); shot("2 step lock")
        el("done").tap(); XCTAssertEqual(value("pad1"), before, "the track itself must not change")
        el("step4").press(forDuration: 0.6); XCTAssertEqual(value("pad1"), locked, "the lock must stay"); el("done").tap()
        // any sound on any track
        let sound = el("sound").label; el("next").tap(); XCTAssertNotEqual(el("sound").label, sound); el("undo").tap()
        // filter
        el("tabFilter").tap(); el("filter1").tap(); el("pad22").coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).tap(); shot("3 filter")
        el("tabTrack").tap(); shot("4 track"); el("tabSound").tap()
        // mute and solo
        el("track8").tap(); el("mute").tap(); XCTAssertTrue(el("track8").label.contains("muted")); el("mute").tap()
        el("track10").tap(); el("solo").tap(); XCTAssertTrue(el("track10").label.contains("solo")); shot("5 solo"); el("solo").tap()
        // play for a while
        el("track9").tap(); el("play").tap(); XCTAssertEqual(el("play").label, "Stop"); sleep(3); shot("6 playing")
        el("track8").tap(); shot("7 bass"); el("play").tap(); XCTAssertEqual(el("play").label, "Play")
    }
}
