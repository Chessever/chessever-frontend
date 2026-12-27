import XCTest

/// By hand, as a reader would, with watch/tools/stub_server.py running on 8099 (live),
/// 8098 (`quiet`), 8097 (`empty port=8097`) and, for a very long round, 8096. Pictures
/// land in /tmp/watch-checks.
final class GameChecks: XCTestCase {
    @MainActor private func start(_ port: Int = 8099, _ arguments: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-follow", "44599790", "-feed", "http://127.0.0.1:\(port)"] + arguments
        app.launch()
        return app
    }

    @MainActor private func picture(_ name: String) {
        sleep(1)
        let folder = URL(fileURLWithPath: "/tmp/watch-checks")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appending(path: "\(name).png"))
    }

    @MainActor private func text(_ app: XCUIApplication, _ part: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    /// Slow drags until something can be touched.
    @MainActor private func reach(_ element: XCUIElement, in app: XCUIApplication, tries: Int = 14) {
        for _ in 0..<tries where !(element.exists && element.isHittable && element.frame.midY < app.frame.height * 0.9 && element.frame.midY > app.frame.height * 0.25) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        }
    }

    @MainActor func testFromTheTournamentToAGame() {
        let app = start()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Gashimov'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        picture("1-tournaments")
        card.tap()
        XCTAssertTrue(text(app, "3 live").waitForExistence(timeout: 8))
        picture("2-tournament")
        let board = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Suleymanli'")).firstMatch
        reach(board, in: app)
        picture("3-boards")
        board.tap()
        let back = app.buttons["Back to boards"], live = text(app, "· Live")
        XCTAssertTrue(back.waitForExistence(timeout: 6))
        picture("4-game")
        XCTAssertTrue(live.waitForExistence(timeout: 6), "at the newest move")
        XCUIDevice.shared.rotateDigitalCrown(delta: -0.4, velocity: 0.5)
        sleep(1)
        XCTAssertFalse(live.exists, "the Crown went back")
        picture("5-game-back")
        app.buttons["Next move"].press(forDuration: 1.2)
        XCTAssertTrue(live.waitForExistence(timeout: 3), "a hold returns to the newest move")
        app.swipeLeft()
        XCTAssertTrue(text(app, "Tabatabaei").waitForExistence(timeout: 5), "swiping shows the next board")
        picture("6-next-game")
        let phone = app.buttons["Open on iPhone"]
        reach(phone, in: app)
        picture("7-below")
        phone.tap()
        let answer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Not reached' OR label BEGINSWITH 'Open on your iPhone'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 10), "the watch says whether the phone took it")
        reach(back, in: app)
        back.tap()
        XCTAssertTrue(text(app, "R2").waitForExistence(timeout: 5), "back in the list")
    }

    @MainActor func testStandingsAndAPlayer() {
        let app = start(8099, "-event", "0")
        let standings = app.buttons["Standings"]
        XCTAssertTrue(text(app, "3 live").waitForExistence(timeout: 15))
        reach(standings, in: app, tries: 20)
        standings.tap()
        XCTAssertTrue(app.staticTexts["Players & scores"].waitForExistence(timeout: 6))
        let player = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Erdogmus'")).firstMatch
        XCTAssertTrue(player.waitForExistence(timeout: 6))
        picture("8-standings")
        player.tap()
        XCTAssertTrue(app.staticTexts["6 / 10"].waitForExistence(timeout: 6))
        picture("9-player")
        let game = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Round 1'")).firstMatch
        XCTAssertTrue(game.waitForExistence(timeout: 6))
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Players & scores"].waitForExistence(timeout: 4))
    }

    @MainActor func testWithoutGamesTournamentsOrNetwork() {
        XCTAssertTrue(text(start(8098), "Next round").waitForExistence(timeout: 12))
        picture("10-no-live-games")
        var app = start(8097)
        XCTAssertTrue(app.staticTexts["No current events."].waitForExistence(timeout: 12))
        picture("11-no-tournaments")
        app = start(8099, "-feed", "http://127.0.0.1:9")
        XCTAssertTrue(text(app, "No connection").waitForExistence(timeout: 12))
        picture("12-no-network")
        app.buttons["My iPhone"].tap()
        XCTAssertTrue(app.staticTexts["Sign in to ChessEver on iPhone."].waitForExistence(timeout: 5))
        picture("13-my-iphone")
    }

    /// The first World Rapid tournament has 113 boards a round.
    @MainActor func testAVeryLongRound() {
        let app = start(8096, "-event", "0")
        XCTAssertTrue(text(app, "of 30 live").waitForExistence(timeout: 20))
        picture("14-long-start")
        let begun = Date.now
        XCUIDevice.shared.rotateDigitalCrown(delta: 12, velocity: 3)
        XCTAssertLessThan(Date.now.timeIntervalSince(begun), 25, "the list keeps up with the Crown")
        picture("15-long-far")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Back to boards"].waitForExistence(timeout: 8))
        picture("16-long-game")
    }
}
