import XCTest

final class CalendarUITests: XCTestCase {
    @MainActor func testCalendar() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        func shot(_ name:String) {
            let photo = XCTAttachment(screenshot:app.screenshot())
            photo.name = name; photo.lifetime = .keepAlways; add(photo)
        }
        for mode in ["NO","YES"] {
            app.launchArguments = ["-hasLaunchedBefore","YES","-darkModeEnabled",mode]
            app.launch()
            app.tabBars.buttons["Home"].tap()
            app.buttons["calendarHome"].tap()
            XCTAssertTrue(app.buttons["calendarPrev"].waitForExistence(timeout:4))
            shot(mode == "YES" ? "DarkCalendar":"LightCalendar")
            if mode == "YES" { break }
            app.buttons["calendarPrev"].tap()
            let center = app.coordinate(withNormalizedOffset:CGVector(dx:0.28,dy:0.43))
            center.press(forDuration:0.04,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.8,dy:0.43)))
            XCTAssertTrue(app.buttons["calendarNext"].isEnabled)
            app.buttons["calendarNext"].tap()
            app.buttons["heat-steps"].tap()
            shot("Heatmap")
            app.buttons["weekToggle"].tap()
            app.buttons["goToday"].tap()
            let cell = app.descendants(matching:.any).matching(NSPredicate(format:"identifier BEGINSWITH 'date-'")).firstMatch
            XCTAssertTrue(cell.waitForExistence(timeout:4))
            cell.press(forDuration:0.85)
            XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout:3))
            app.alerts.firstMatch.buttons.firstMatch.tap()
            cell.tap()
            XCTAssertTrue(app.buttons["editDay"].waitForExistence(timeout:4))
            shot("DayDetail")
            app.navigationBars.buttons.firstMatch.tap()
            app.tabBars.buttons["Analysis"].tap()
            app.buttons["statistics"].tap()
            XCTAssertTrue(app.buttons["statsRange"].waitForExistence(timeout:4))
            shot("Insights")
            app.tabBars.buttons["Profile"].tap()
            let privacy = app.buttons["privacyCenter"]
            if !privacy.isHittable { app.swipeUp() }
            privacy.tap()
            app.buttons["backupCenter"].tap()
            XCTAssertTrue(app.navigationBars["备份管理"].waitForExistence(timeout:4))
            shot("Backups")
            if !app.buttons["makeCopy"].isHittable { app.swipeUp() }
            XCTAssertTrue(app.buttons["makeCopy"].waitForExistence(timeout:4))
            app.buttons["makeCopy"].tap()
            app.swipeDown()
            XCTAssertTrue(app.staticTexts["已完成本机备份并校验"].waitForExistence(timeout:4))
            app.terminate()
        }
    }
}
