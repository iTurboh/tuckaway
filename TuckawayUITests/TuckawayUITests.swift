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
            snap("99-failed-" + (name.split(separator: " ").last.map { String($0.dropLast()) } ?? ""))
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
        snap("00-home-empty")
        app.tabBars.buttons["Items"].tap()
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
        let delete = app.buttons["Delete item"]
        for _ in 0..<4 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Items"].waitForExistence(timeout: 5))
        XCTAssertFalse(row.exists)
        app.tabBars.buttons["Settings"].tap()
        snap("08-settings")
    }

    /// The same receipt photographed in poor light.
    func testDarkPhoto() {
        app.launch()
        app.tabBars.buttons["Items"].tap()
        app.buttons["Add a receipt"].tap()
        app.buttons["Use dark sample"].tap()
        XCTAssertTrue(app.staticTexts["Compare with your receipt"].waitForExistence(timeout: 90))
        XCTAssertEqual(app.textFields["Store"].value as? String, "Northside Electronics")
        XCTAssertTrue(app.buttons["Return window, 30 days"].exists)
        snap("11-dark-photo")
    }

    /// Reads a drawn Subscriptions page, saves it, cancels one, and checks Home.
    func testSubscriptions() {
        app.launch()
        app.tabBars.buttons["Subscriptions"].tap()
        snap("20-subs-empty")
        app.buttons["Add subscriptions"].tap()
        snap("21-subs-add")
        app.buttons["Use sample screenshot"].tap()
        XCTAssertTrue(app.navigationBars["Found 3"].waitForExistence(timeout: 90))
        snap("22-subs-review")
        app.buttons["Save"].tap()
        allowPrompts()
        // 12.99 + 24.00 / 12 + 4.99
        XCTAssertTrue(app.staticTexts["$19.98"].waitForExistence(timeout: 10))
        snap("23-subs")
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Sketch Daily'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '$155.88' OR value CONTAINS '$155.88'")).firstMatch.waitForExistence(timeout: 5))
        snap("24-subs-detail")
        app.buttons["I cancelled this"].tap()
        app.buttons["Yes, mark as cancelled"].firstMatch.tap()
        XCTAssertTrue(app.buttons["I subscribed again"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["$6.99"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Home"].tap()
        app.buttons["Add receipt"].tap()
        app.buttons["Use sample receipt"].tap()
        XCTAssertTrue(app.staticTexts["Compare with your receipt"].waitForExistence(timeout: 90))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Coming up"].waitForExistence(timeout: 10))
        snap("25-home")
    }

    /// Turns the business side on, saves an expense against a new job, adds equipment and exports.
    func testBusiness() {
        app.launchEnvironment["TUCKAWAY_PRO"] = "1"
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        let toggle = app.switches["Use for business"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        let tab = app.tabBars.buttons["Business"]
        XCTAssertTrue(tab.waitForExistence(timeout: 5))
        tab.tap()
        snap("30-business-empty")
        app.buttons["Add business receipt"].tap()
        app.buttons["Use sample receipt"].tap()
        XCTAssertTrue(app.staticTexts["Compare with your receipt"].waitForExistence(timeout: 90))
        snap("31-business-review")
        let newJob = app.buttons["New job"]
        for _ in 0..<4 where !newJob.isHittable { app.swipeUp() }
        newJob.tap()
        let name = app.alerts.textFields["Job name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Studio setup")
        app.alerts.buttons["Add"].tap()
        snap("32-business-job")
        app.buttons["Save"].tap()
        allowPrompts()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '$285.65'")).firstMatch.waitForExistence(timeout: 10))
        snap("33-business")
        for _ in 0..<3 where !app.buttons["Export for an accountant"].isHittable { app.swipeUp() }
        app.buttons["Export for an accountant"].tap()
        XCTAssertTrue(app.buttons["Create export"].waitForExistence(timeout: 5))
        snap("34-export")
        // Every list on this tab has to open what is tapped in it.
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Jobs and clients'")).firstMatch.tap()
        open("Studio setup", expecting: "To charge the client", kind: app.staticTexts)
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        let all = app.buttons["See all 1"]
        for _ in 0..<3 where !(all.exists && all.isHittable) { app.swipeUp() }
        all.tap()
        open("Northside", expecting: "What it was for", kind: nil)
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Export for an accountant"].tap()
        XCTAssertTrue(app.buttons["Create export"].waitForExistence(timeout: 5))
        app.buttons["Create export"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 40))
        snap("35-export-share")
    }

    /// A personal item becomes an expense, then equipment with a service date.
    func testEquipment() {
        app.launchEnvironment["TUCKAWAY_PRO"] = "1"
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        let toggle = app.switches["Use for business"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        app.tabBars.buttons["Items"].tap()
        app.buttons["Add a receipt"].tap()
        app.buttons["Use sample receipt"].tap()
        XCTAssertTrue(app.staticTexts["Compare with your receipt"].waitForExistence(timeout: 90))
        app.buttons["Save"].tap()
        allowPrompts()
        app.buttons.containing(NSPredicate(format: "label CONTAINS[c] 'headphones'")).firstMatch.tap()
        let convert = app.buttons["Use as a business expense"]
        for _ in 0..<4 where !convert.isHittable { app.swipeUp() }
        convert.tap()
        XCTAssertTrue(app.navigationBars["Edit expense"].waitForExistence(timeout: 5))
        snap("40-make-expense")
        app.buttons["Save"].tap()
        let list = app.switches["On equipment list"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        for _ in 0..<3 where !list.isHittable { app.swipeUp() }
        list.switches.firstMatch.exists ? list.switches.firstMatch.tap() : list.tap()
        let log = app.buttons["Log a service"]
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        let interval = app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Service'")).firstMatch
        interval.tap()
        app.buttons["Every 6 months"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Next service'")).firstMatch.waitForExistence(timeout: 5))
        // A row under the tab bar still counts as tappable, so scroll it clear.
        for _ in 0..<3 where log.frame.maxY > app.tabBars.firstMatch.frame.minY - 20 { app.swipeUp() }
        log.tap()
        let done = app.textFields["What was done"].exists ? app.textFields["What was done"] : app.textViews["What was done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        done.typeText("New pads")
        app.navigationBars["Log a service"].buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'New pads' OR value CONTAINS 'New pads'")).firstMatch.waitForExistence(timeout: 5))
        snap("41-equipment-item")
        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(app.staticTexts["Coming up"].waitForExistence(timeout: 5))
        snap("42-home-business")
        app.tabBars.buttons["Business"].tap()
        let equipment = app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Equipment list'")).firstMatch
        for _ in 0..<3 where !equipment.isHittable { app.swipeUp() }
        equipment.tap()
        XCTAssertTrue(app.staticTexts["In use"].waitForExistence(timeout: 5))
        snap("43-equipment")
        open("headphones", expecting: "On equipment list", kind: app.switches)
    }

    /// A vehicle with a service, then a business trip.
    func testDriving() {
        app.launchEnvironment["TUCKAWAY_PRO"] = "1"
        app.launch()
        app.buttons["Vehicles"].firstMatch.tap()
        app.buttons["Add a vehicle"].tap()
        type("Blue van", into: "Name, such as Blue Civic")
        app.buttons["Save"].tap()
        allowPrompts()
        open("Blue van", expecting: "All time", kind: app.staticTexts)
        app.buttons["Add to history"].tap()
        XCTAssertTrue(app.navigationBars["Add to history"].waitForExistence(timeout: 5))
        type("New oil", into: "Notes")
        app.navigationBars["Add to history"].buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'New oil'")).firstMatch.waitForExistence(timeout: 15))
        snap("60-vehicle")
        app.tabBars.buttons["Settings"].tap()
        let toggle = app.switches["Use for business"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        app.tabBars.buttons["Business"].tap()
        app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Mileage'")).firstMatch.tap()
        app.buttons["New trip"].tap()
        type("Ms Lane's studio", into: "To")
        type("Site visit", into: "Purpose, such as client meeting")
        type("12.5", into: "0")
        app.switches["Round trip"].firstMatch.switches.firstMatch.tap()
        snap("61-trip")
        app.navigationBars["New trip"].buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '25 mi'")).firstMatch.waitForExistence(timeout: 5)
            || app.buttons.containing(NSPredicate(format: "label CONTAINS '25 mi'")).firstMatch.exists)
        snap("62-mileage")
    }

    /// A recalled product is noticed, then a claim is drafted for it.
    func testRecallAndClaim() {
        app.launchEnvironment["TUCKAWAY_PRO"] = "1"
        app.launch()
        app.tabBars.buttons["Items"].tap()
        app.buttons["Add a receipt"].tap()
        app.buttons["Enter by hand"].tap()
        type("Brewline kettle", into: "Product name")
        app.buttons["Save"].tap()
        allowPrompts()
        app.tabBars.buttons["Home"].tap()
        app.buttons["Recalls"].firstMatch.tap()
        let toggle = app.switches["Check for recalls"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        XCTAssertTrue(app.buttons["Read the notice"].waitForExistence(timeout: 30))
        snap("63-recalls")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS '1 recall notice'")).firstMatch.waitForExistence(timeout: 5))
        snap("64-home")
        app.tabBars.buttons["Items"].tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Brewline kettle'")).firstMatch.tap()
        let claim = app.buttons["Make a claim or return"]
        XCTAssertTrue(claim.waitForExistence(timeout: 5))
        for _ in 0..<3 where claim.frame.maxY > app.tabBars.firstMatch.frame.minY - 20 { app.swipeUp() }
        claim.tap()
        type("It leaks.", into: "What's wrong, and when it started")
        snap("65-claim")
        app.buttons["Share"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 20))
    }

    /// Taps a row in a list and checks that its page is really on top. Without a kind, any expense page will do.
    private func open(_ row: String, expecting label: String, kind: XCUIElementQuery?) {
        let target = app.buttons.containing(NSPredicate(format: "label CONTAINS[c] %@", row)).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "No row \(row)")
        target.tap()
        if let kind {
            XCTAssertTrue(kind.containing(NSPredicate(format: "label CONTAINS %@", label)).firstMatch.waitForExistence(timeout: 8), "\(row) didn't open")
        } else {
            XCTAssertTrue(app.navigationBars["Expense"].waitForExistence(timeout: 8), "\(row) didn't open")
        }
    }

    private func type(_ text: String, into label: String) {
        let match = NSPredicate(format: "placeholderValue == %@ OR label == %@", label, label)
        let field = app.textFields.matching(match).firstMatch
        let box = app.textViews.matching(match).firstMatch
        let target = field.waitForExistence(timeout: 4) ? field : box
        XCTAssertTrue(target.waitForExistence(timeout: 4), "No field \(label)")
        // On a slow machine the first tap can land while the keyboard is still moving.
        for _ in 0..<4 {
            target.tap()
            Thread.sleep(forTimeInterval: 1)
            if target.value(forKey: "hasKeyboardFocus") as? Bool == true { break }
        }
        target.typeText(text)
    }

    func testBackup() {
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        let backUp = app.buttons["Back up now"]
        XCTAssertTrue(app.staticTexts["Reminders"].waitForExistence(timeout: 5))
        for _ in 0..<4 where !(backUp.exists && backUp.isHittable) { app.swipeUp() }
        snap("50-backup")
        backUp.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 20))
    }

    /// The free version offers Pro instead of exporting.
    func testExportNeedsPro() {
        app.launchEnvironment["TUCKAWAY_FREE"] = "1"
        app.launch()
        app.tabBars.buttons["Items"].tap()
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
        app.tabBars.buttons["Items"].tap()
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
