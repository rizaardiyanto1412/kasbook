import XCTest

/// Walks a new person through the welcome page, sign-up and the setup steps against a local server
/// started with ALLOW_SIGNUP=true. `TEST_SERVER` comes from the environment. Each screen is attached
/// to the test result and, when `SHOT_DIR` is set, also written there as a PNG.
final class OnboardingFlowTests: XCTestCase {
    func testWelcomeSignUpAndSetup() throws {
        let env = ProcessInfo.processInfo.environment
        guard let server = env["TEST_SERVER"] else { throw XCTSkip("TEST_SERVER not set") }
        let app = XCUIApplication()
        app.launchArguments = ["-serverURL", server, "-AppleLanguages", "(en)", "-AppleLocale", "en_ID"]
        app.launch()

        let create = app.buttons["Create an account"]
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        sleep(2)
        shot("1-welcome")
        sleep(2)
        shot("1b-welcome-later")
        create.tap()

        let email = app.textFields.element(boundBy: 0)
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        shot("2a-create-account-empty")
        email.tap()
        email.typeText("new.user.\(Int(Date().timeIntervalSince1970))@example.com")
        let password = app.secureTextFields.element(boundBy: 0)
        password.tap()
        password.typeText("password123")
        let confirm = app.secureTextFields.element(boundBy: 1)
        confirm.tap()
        confirm.typeText("password123")
        shot("2-create-account")
        app.buttons["Create account"].tap()

        XCTAssertTrue(app.staticTexts["Choose your currency"].waitForExistence(timeout: 15))
        sleep(1)
        shot("3-currency")
        app.buttons["onboarding.next"].tap()

        XCTAssertTrue(app.staticTexts["Starting balances"].waitForExistence(timeout: 10))
        let first = app.textFields.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.tap()
        first.typeText("1500000")
        app.staticTexts["Starting balances"].tap()
        sleep(1)
        shot("4-balances")
        app.buttons["onboarding.next"].tap()

        XCTAssertTrue(app.staticTexts["You're all set"].waitForExistence(timeout: 10))
        shot("5-done")
        app.buttons["onboarding.next"].tap()

        XCTAssertTrue(app.buttons["Add transaction"].waitForExistence(timeout: 10))
        sleep(1)
        shot("6-home")
    }

    /// A first launch with no settings uses the Kasbook server and keeps the server field out of sight.
    /// It only reads the server's sign-up status; it creates nothing.
    func testDefaultServerFieldIsHidden() throws {
        guard ProcessInfo.processInfo.environment["CHECK_DEFAULT_SERVER"] == "1" else { throw XCTSkip("CHECK_DEFAULT_SERVER not set") }
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_ID"]
        app.launch()
        let create = app.buttons["Create an account"]
        XCTAssertTrue(create.waitForExistence(timeout: 15))
        create.tap()
        XCTAssertTrue(app.buttons["Create account"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields.count, 1, "Only the email field; no server field")
        XCTAssertFalse(app.buttons["Use API token instead"].exists)
        XCTAssertTrue(app.buttons["Use your own server"].exists)
        shot("7-default-create-account")
    }

    /// App Store screenshots: the welcome page, then the main screens of the review account
    /// (`STORE_TOKEN` is its API token). Run on an iPhone 17 Pro Max simulator for 1320×2868.
    func testStoreScreenshots() throws {
        let env = ProcessInfo.processInfo.environment
        guard let token = env["STORE_TOKEN"], !token.isEmpty else { throw XCTSkip("STORE_TOKEN not set") }
        let locale = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]

        let welcome = XCUIApplication()
        welcome.launchArguments = locale
        welcome.launch()
        XCTAssertTrue(welcome.buttons["Create an account"].waitForExistence(timeout: 15))
        sleep(5)
        shot("01-welcome")
        welcome.terminate()

        let app = XCUIApplication()
        let server = env["STORE_SERVER"].flatMap { $0.isEmpty ? nil : $0 } ?? "https://kasbook.rizaardiyanto.com"
        app.launchArguments = locale + ["-serverURL", server, "-apiToken", token]
        app.launch()
        XCTAssertTrue(app.buttons["Add transaction"].waitForExistence(timeout: 15))
        // Wait for the first sync: the review account always has a salary row.
        XCTAssertTrue(app.staticTexts["$ 4,200.00"].waitForExistence(timeout: 30))
        sleep(2)
        shot("02-daily")
        app.buttons["Calendar"].tap()
        sleep(1)
        shot("03-calendar")
        app.buttons["Stats"].firstMatch.tap()
        sleep(2)
        shot("04-stats")
        app.buttons["Budget"].firstMatch.tap()
        sleep(1)
        shot("05-budget")
        app.buttons["Accounts"].firstMatch.tap()
        sleep(1)
        shot("06-accounts")
        app.buttons.matching(NSPredicate(format: "label MATCHES %@", "\\d\\d/\\d\\d")).firstMatch.tap()
        app.buttons["Daily"].tap()
        app.buttons["Add transaction"].tap()
        sleep(2)
        shot("07-entry")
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
