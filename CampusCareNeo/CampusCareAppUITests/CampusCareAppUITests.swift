//
//  CampusCareAppUITests.swift
//  CampusCareAppUITests
//
//

import XCTest

final class CampusCareAppUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testTabNavigationAndMissingKeyDraft() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hasLaunchedBefore", "YES"]
        app.launch()
        let tabs = app.tabBars.buttons
        for tab in ["Check-in", "Analysis", "Profile", "Home", "AI"] {
            tabs[tab].tap()
            XCTAssertTrue(tabs[tab].isSelected)
        }
        tabs["Home"].tap()
        app.buttons["homeGoals"].tap()
        XCTAssertTrue(app.buttons["saveGoals"].waitForExistence(timeout: 4))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "DailyGoals"
        shot.lifetime = .keepAlways
        add(shot)
        let plus = app.buttons["stepGoal-Increment"]
        let minus = app.buttons["stepGoal-Decrement"]
        let increasing = plus.isEnabled
        let original = try XCTUnwrap(plus.value as? String)
        (increasing ? plus : minus).tap()
        let updated = try XCTUnwrap(plus.value as? String)
        XCTAssertNotEqual(original, updated)
        app.buttons["saveGoals"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "of " + updated)).firstMatch.waitForExistence(timeout: 4))
        app.buttons["homeGoals"].tap()
        (increasing ? minus : plus).tap()
        XCTAssertEqual(plus.value as? String, original)
        app.buttons["saveGoals"].tap()
        let health = app.buttons["openHealthData"]
        if !health.isHittable { app.swipeUp() }
        health.tap()
        XCTAssertTrue(app.buttons["refreshHealth"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        app.swipeDown()
        app.buttons["openDailyCheckin"].tap()
        XCTAssertTrue(tabs["Check-in"].isSelected)
        let water = app.staticTexts["draftWaterCount"]
        let initial = try XCTUnwrap(Int(water.label))
        if app.buttons["Add one cup"].isEnabled {
            app.buttons["Add one cup"].tap()
            XCTAssertEqual(water.label, String(initial + 1))
            tabs["AI"].tap()
            tabs["Check-in"].tap()
            XCTAssertEqual(water.label, String(initial + 1))
            app.buttons["Remove one cup"].tap()
            XCTAssertEqual(water.label, String(initial))
        }
        tabs["Analysis"].tap()
        app.buttons["Weekly trend"].tap()
        for metric in ["Steps", "Water", "Score", "Sleep", "Study"] {
            app.buttons[metric].firstMatch.tap()
        }
        tabs["Profile"].tap()
        app.buttons["watchSources"].tap()
        XCTAssertTrue(app.buttons["primary-apple"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["primary-zepp"].exists)
        let sources = XCTAttachment(screenshot: app.screenshot())
        sources.name = "WatchSources"
        sources.lifetime = .keepAlways
        add(sources)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["zeppSync"].tap()
        XCTAssertTrue(app.buttons["startZepp"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        app.swipeDown()
        app.staticTexts["Name"].tap()
        XCTAssertTrue(app.textFields["Enter value"].exists)
        app.buttons["Cancel"].tap()
        tabs["AI"].tap()
        app.buttons["Why am I so tired today?"].tap()
        XCTAssertTrue(app.secureTextFields["API key"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Use key"].isEnabled)
        app.buttons["Cancel"].tap()
        XCTAssertEqual(app.textFields["Ask about your health..."].value as? String, "Why am I so tired today?")
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
