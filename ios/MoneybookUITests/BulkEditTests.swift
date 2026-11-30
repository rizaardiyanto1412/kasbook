import XCTest

/// Long-press a transaction to start selecting, add a second one, then set their category together.
/// Runs against a throwaway server seeded by mac/scripts/seed-dev.sh (it has "Cinema", "Metro" and a "Groceries" category).
/// `TEST_SERVER` / `TEST_TOKEN` come from the environment; screens go to `SHOT_DIR` when set.
final class BulkEditTests: XCTestCase {
    func testLongPressSelectAndSetCategory() throws {
        let env = ProcessInfo.processInfo.environment
        guard let server = env["TEST_SERVER"], let token = env["TEST_TOKEN"] else { throw XCTSkip("TEST_SERVER / TEST_TOKEN not set") }
        let app = XCUIApplication()
        app.launchArguments = ["-serverURL", server, "-apiToken", token, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let cinema = app.staticTexts["Cinema"].firstMatch
        XCTAssertTrue(cinema.waitForExistence(timeout: 10))
        cinema.press(forDuration: 0.8)
        // The tap that ends the long press must not clear the row again.
        XCTAssertTrue(app.staticTexts["1 selected"].waitForExistence(timeout: 3))
        shot("bulk-1-long-press")

        app.staticTexts["Metro"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["2 selected"].waitForExistence(timeout: 3))
        shot("bulk-2-two-selected")

        app.buttons["bulk.category"].tap()
        let groceries = app.buttons["Groceries"].firstMatch
        XCTAssertTrue(groceries.waitForExistence(timeout: 5))
        shot("bulk-3-category-sheet")
        groceries.tap()
        XCTAssertTrue(app.staticTexts["Category: Groceries · 2 changed"].waitForExistence(timeout: 8))
        shot("bulk-4-changed")

        app.buttons["bulk.done"].tap()
        XCTAssertTrue(app.buttons["Add transaction"].waitForExistence(timeout: 3))
    }

    private func shot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SHOT_DIR"] {
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }
}
