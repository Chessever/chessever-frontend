import XCTest

/// By hand, with watch/tools/stub_server.py running (`quiet` too): opens games, turns the
/// Crown, taps and swipes as a reader would. Pictures land in /tmp/watch-checks.
final class GameChecks: XCTestCase {
    @MainActor private func start(_ arguments: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-follow", "44599790"] + arguments
            + (arguments.contains("-feed") ? [] : ["-feed", "http://127.0.0.1:8099"])
        app.launch()
        return app
    }

    @MainActor private func picture(_ name: String) {
        let folder = URL(fileURLWithPath: "/tmp/watch-checks")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appending(path: "\(name).png"))
    }

    @MainActor func testGameByHand() {
        let app = start()
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Erdogmus'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        row.tap()
        XCTAssertTrue(app.staticTexts["Niemann"].waitForExistence(timeout: 5))
        sleep(1)
        XCUIDevice.shared.rotateDigitalCrown(delta: -0.6, velocity: 0.5)
        // Only a reviewed move's name starts with a number.
        func reviewing() -> Bool { app.staticTexts.allElementsBoundByIndex.contains { $0.label.first?.isNumber == true } }
        sleep(1)
        picture("review")
        XCTAssertTrue(reviewing(), "an earlier move shows")
        for turn in [-0.4, -0.8, 0.3] { XCUIDevice.shared.rotateDigitalCrown(delta: turn, velocity: 0.5) }
        // The double tap presses this same strip. The Simulator does not
        // deliver that gesture even to a plain button, so tap it here.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.93)).tap()
        XCTAssertTrue(app.staticTexts["Niemann"].waitForExistence(timeout: 5), "back at the newest move")
        app.swipeLeft()
        XCTAssertTrue(app.staticTexts["Suleymanli"].waitForExistence(timeout: 5), "swiping shows the next game")
        sleep(1)
        picture("next")
        XCUIDevice.shared.rotateDigitalCrown(delta: -0.6, velocity: 0.5)
        sleep(1)
        picture("review-next")
        XCTAssertTrue(reviewing(), "the Crown belongs to the game in front")
    }

    @MainActor func testQuietDayAndPhone() {
        var app = start("-feed", "http://127.0.0.1:8098")
        let find = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Find it'")).firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 15))
        picture("quiet")
        find.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Bxd7'")).firstMatch.waitForExistence(timeout: 3))
        picture("quiet-solved")
        app = start("-open", "0")
        XCTAssertTrue(app.staticTexts["Niemann"].waitForExistence(timeout: 15))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).press(forDuration: 1.2)
        let standings = app.buttons["Standings"]
        XCTAssertTrue(standings.waitForExistence(timeout: 4))
        sleep(1)
        picture("more")
        app.buttons["Erdogmus"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["6 / 10"].waitForExistence(timeout: 5))
        sleep(1)
        picture("player")
        app.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(standings.waitForExistence(timeout: 4))
        standings.tap()
        XCTAssertTrue(app.staticTexts["Muradli"].waitForExistence(timeout: 5) || app.buttons.count > 3)
        sleep(1)
        picture("standings")
        app.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(standings.waitForExistence(timeout: 4))
        app.swipeUp()
        let open = app.buttons["Open on iPhone"]
        XCTAssertTrue(open.waitForExistence(timeout: 4))
        open.tap()
        sleep(2)
        picture("more-answer")
    }
}
