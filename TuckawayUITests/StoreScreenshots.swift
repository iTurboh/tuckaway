import XCTest

final class StoreScreenshots: XCTestCase {
    func testPictures() {
        let app = XCUIApplication()
        app.launchEnvironment = ["TUCKAWAY_IN_MEMORY": "1", "TUCKAWAY_DEMO": "1", "TUCKAWAY_PRO": "1"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Coming up"].waitForExistence(timeout: 30))
        snap("1-home")
        app.tabBars.buttons["Items"].tap()
        let item = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Wireless headphones'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 15))
        snap("2-items")
        item.tap()
        XCTAssertTrue(app.staticTexts["Return window"].waitForExistence(timeout: 15))
        snap("3-deadlines")
        app.tabBars.buttons["Subscriptions"].tap()
        XCTAssertTrue(app.staticTexts["Free trials"].waitForExistence(timeout: 15))
        snap("4-subscriptions")
        app.tabBars.buttons["Business"].tap()
        XCTAssertTrue(app.staticTexts["By category"].waitForExistence(timeout: 15))
        app.buttons["Year"].firstMatch.tap()
        snap("5-business")
        let mileage = app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Mileage'")).firstMatch
        for _ in 0..<3 where !mileage.isHittable || mileage.frame.maxY > app.tabBars.firstMatch.frame.minY - 20 { app.swipeUp() }
        mileage.tap()
        XCTAssertTrue(app.navigationBars["Mileage"].waitForExistence(timeout: 15))
        snap("6-mileage")
    }

    private func snap(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SHOTS"] else { return }
        Thread.sleep(forTimeInterval: 3)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }
}
