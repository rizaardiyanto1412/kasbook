import XCTest

/// Repeats everyday actions (switch tabs, change month, open an account, open a transaction, scroll)
/// so a profiler attached to the app can show where the time goes. Not a pass/fail check.
/// Runs only when PERF_WALK=1, against TEST_SERVER / TEST_TOKEN.
final class PerfWalkTests: XCTestCase {
    func testWalk() throws {
        let env = ProcessInfo.processInfo.environment
        guard env["PERF_WALK"] == "1", let server = env["TEST_SERVER"], let token = env["TEST_TOKEN"] else { throw XCTSkip("PERF_WALK not set") }
        let app = XCUIApplication()
        app.launchArguments = ["-serverURL", server, "-apiToken", token, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["tab.stats"].waitForExistence(timeout: 15))
        sleep(6) // time for the profiler to attach and the first sync to finish

        for _ in 0..<3 {
            app.buttons["tab.stats"].tap()
            app.buttons["tab.accounts"].tap()
            app.staticTexts["Cash"].firstMatch.tap()
            app.swipeUp()
            app.buttons["tab.accounts"].tap() // back to the list
            app.buttons["tab.more"].tap()
            app.buttons["tab.trans"].tap()
            app.swipeUp()
            app.swipeDown()
            app.staticTexts.matching(NSPredicate(format: "label == 'Lunch' OR label == 'Coffee'")).firstMatch.tap()
            if app.buttons["Close"].waitForExistence(timeout: 2) { app.buttons["Close"].tap() } else { app.swipeDown() }
            sleep(1)
        }
    }
}
