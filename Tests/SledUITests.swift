// SPDX-License-Identifier: GPL-3.0-or-later
import XCTest

final class SledUITests: XCTestCase {
    @MainActor lazy var app = XCUIApplication()
    override func setUp() { super.setUp(); continueAfterFailure = true }

    @MainActor func shot(_ name: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    @MainActor func el(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
    @MainActor func value(_ id: String) -> String { el(id).value as? String ?? "" }

    @MainActor func testWholeInstrument() throws {
        app.launchArguments = ["-fresh"]; app.launch()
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

    /// Private file, drum map, chords and saving, using a made-up test file.
    @MainActor func testIdeasAndSaving() throws {
        app.launchArguments = ["-fresh"]; app.launch()
        XCTAssertTrue(el("play").waitForExistence(timeout: 30))
        el("tabIdeas").tap(); XCTAssertTrue(el("loadPack").exists, "asks for the file when there is none"); shot("8 no file")
        app.terminate(); app.launchArguments = ["-fresh", "-testPack"]; app.launch()
        XCTAssertTrue(el("play").waitForExistence(timeout: 30)); el("tabIdeas").tap()
        // a hand-placed hit survives the map, everything else follows it
        el("step1").tap()
        el("grooveMap").coordinate(withNormalizedOffset: CGVector(dx: 0.77, dy: 0.32)).tap()
        XCTAssertEqual(value("grooveMap"), "Test break")
        XCTAssertEqual(value("step1"), "on", "my own hit stays"); XCTAssertEqual(value("step10"), "on"); XCTAssertEqual(value("step4"), "off"); shot("9 drum map")
        el("undo").tap(); XCTAssertEqual(value("step4"), "on", "undo the map")
        el("grooveMap").coordinate(withNormalizedOffset: CGVector(dx: 0.77, dy: 0.32)).tap()
        // chords
        el("track10").tap(); el("nextChords").tap(); let one = value("chordMap"); XCTAssertEqual(one.split(separator: " ").count, 4, one)
        el("chordMap").coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap(); let two = value("chordMap")
        XCTAssertNotEqual(two.split(separator: " ")[0], one.split(separator: " ")[0]); XCTAssertEqual(two.split(separator: " ")[3], one.split(separator: " ")[3]); shot("10 chords")
        el("pickChords").tap(); XCTAssertTrue(el("chart1").waitForExistence(timeout: 10)); shot("11 chord list"); el("chart1").tap()
        let kept = value("chordMap"); XCTAssertNotEqual(kept, two)
        // bass follows the chord, and a step can move along its scale
        el("track8").tap(); el("step2").press(forDuration: 0.6); el("tabTrack").tap(); let note = value("degree"); XCTAssertFalse(note.isEmpty)
        let d = el("degree"); d.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).press(forDuration: 0.1, thenDragTo: d.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)))
        let moved = value("degree"); XCTAssertNotEqual(moved, note); XCTAssertGreaterThan(el("play").frame.minY, 55, "nothing is pushed off the top"); shot("12 bass note"); el("done").tap()
        // name it, start a new one, come back
        el("songs").tap(); let f = el("songName"); XCTAssertTrue(f.waitForExistence(timeout: 10)); f.tap(); f.typeText("My test"); el("saveSong").tap(); shot("13 songs"); el("newSong").tap()
        XCTAssertTrue(el("play").waitForExistence(timeout: 10)); el("track10").tap(); el("tabIdeas").tap(); XCTAssertEqual(value("chordMap"), "", "a new song has no chords")
        el("songs").tap(); XCTAssertTrue(el("song-My test").waitForExistence(timeout: 10)); el("song-My test").tap(); XCTAssertEqual(value("chordMap"), kept, "open brings the chords back")
        // closing the app loses nothing
        el("play").tap(); sleep(2); shot("14 playing chords"); el("play").tap(); sleep(1)
        app.terminate(); app.launchArguments = []; app.launch(); XCTAssertTrue(el("play").waitForExistence(timeout: 30))
        el("tabIdeas").tap(); XCTAssertEqual(value("step1"), "on"); XCTAssertEqual(value("step10"), "on"); XCTAssertEqual(value("step4"), "off")
        el("track10").tap(); XCTAssertEqual(value("chordMap"), kept, "still there after closing the app")
        el("track8").tap(); el("step2").press(forDuration: 0.6); el("tabTrack").tap(); XCTAssertEqual(value("degree"), moved); shot("15 after reopening")
    }
}
