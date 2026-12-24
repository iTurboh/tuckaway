import XCTest

final class TuckawayUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment = ["TUCKAWAY_IN_MEMORY": "1", "TUCKAWAY_SAMPLE": "1"]
        addUIInterruptionMonitor(withDescription: "Notifications") { alert in
            guard alert.buttons["Allow"].exists else { return false }
            alert.buttons["Allow"].tap()
            return true
        }
    }

    override func tearDown() {
        if (testRun?.failureCount ?? 0) > 0 {
            snap("99-failed")
            print("SCREEN", app.debugDescription)
        }
    }

    private func snap(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SHOTS"] else { return }
        Thread.sleep(forTimeInterval: 0.8)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }

    private func allowPrompts() {
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
    }

    /// Reads a drawn receipt with the real text recognition, then checks what was saved.
    func testScanToDeadline() {
        app.launch()
        snap("01-empty")
        app.buttons["Add a receipt"].tap()
        snap("02-add")
        app.buttons["Use sample receipt"].tap()
        XCTAssertTrue(app.staticTexts["Compare with your receipt"].waitForExistence(timeout: 90))
        snap("03-review")
        XCTAssertEqual(app.textFields["Store"].value as? String, "Northside Electronics")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Read from the receipt'")).firstMatch.exists)
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Electronics'")).firstMatch.exists)
        app.swipeUp()
        snap("04-review-items")
        app.buttons["Save"].tap()
        allowPrompts()
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS[c] 'headphones'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("26 days left"), row.label)
        snap("05-items")
        row.tap()
        XCTAssertTrue(app.staticTexts["Return window"].waitForExistence(timeout: 5))
        snap("06-detail")
        app.tabBars.buttons["Deadlines"].tap()
        XCTAssertTrue(app.staticTexts["Next 30 days"].waitForExistence(timeout: 5))
        snap("07-deadlines")
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Return window closes'")).firstMatch.tap()
        let delete = app.buttons["Delete item"]
        for _ in 0..<4 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Deadlines"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Settings"].tap()
        snap("08-settings")
    }

    /// The free version offers Pro instead of exporting.
    func testExportNeedsPro() {
        app.launchEnvironment["TUCKAWAY_FREE"] = "1"
        app.launch()
        app.buttons["Add a receipt"].tap()
        app.buttons["Enter by hand"].tap()
        let name = app.textFields["Product name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Kettle")
        app.buttons["Save"].tap()
        allowPrompts()
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Kettle'")).firstMatch.tap()
        let share = app.buttons["Share proof of purchase"]
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        share.tap()
        XCTAssertTrue(app.staticTexts["Tuckaway Pro"].waitForExistence(timeout: 5))
        snap("09-pro")
    }

    /// The build installed from GitHub exports without a purchase.
    func testExport() {
        app.launchEnvironment["TUCKAWAY_PRO"] = "1"
        app.launch()
        app.buttons["Add a receipt"].tap()
        app.buttons["Use sample receipt"].tap()
        XCTAssertTrue(app.staticTexts["Compare with your receipt"].waitForExistence(timeout: 90))
        app.buttons["Save"].tap()
        allowPrompts()
        app.buttons.containing(NSPredicate(format: "label CONTAINS[c] 'headphones'")).firstMatch.tap()
        let share = app.buttons["Share proof of purchase"]
        if !share.waitForExistence(timeout: 3) { app.swipeUp() }
        share.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 15))
        snap("10-share")
    }
}
