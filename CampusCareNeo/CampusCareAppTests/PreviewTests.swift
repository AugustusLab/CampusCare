import SwiftUI
import XCTest
@testable import CampusCareApp

// All fixtures are scoped to a temporary test suite. This file is excluded from both applications.
final class PreviewTests: XCTestCase {
    @MainActor func testIllustratedHistory() async throws {
        let suite = "CampusPreview." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let model = HealthDataModel(defaults:defaults)
        var draft = Journal()
        var archive = PhoneArchive()
        let anchor = DayWindow.shift(model.today,-1,.month)
        let end = DayWindow.calendar.dateInterval(of:.month,for:anchor)!.end
        let selected = DayWindow.shift(end,-3)
        for i in 1...90 where i%13 != 0 {
            let date = DayWindow.shift(end,-i)
            let key = DailyActivity.key(date)
            let steps = 4350+(i*1827)%8000
            let cups = 3+(i*7)%9
            let minutes = 360+i*53%180
            var activity = DailyActivity(water:cups)
            let points = (0..<8).map { n -> SensorDay in
                let time = DayWindow.shift(date,n*2+7,.hour)
                let pulse = 60+(i*8+n*11)%36
                return SensorDay(captured:time,steps:steps*(n+1)/8,pulse:pulse,oxygen:98,sleep:minutes,
                                 calories:240,distance:5200,exercise:((i*9)%45+8)*(n+1)/8)
            }
            activity.watchPoints = points
            draft.activity[key] = activity
            let stamp = points.last!.captured
            let event = WatchEntry(owner:"preview",device:"test",source:"apple",captured:stamp,zone:TimeZone.current.identifier,
                                   day:key,modified:stamp,received:stamp,goals:DailyGoals(),values:["steps":Double(steps)])
            archive.receipts[event.key] = event
            draft.history.append(HealthRecord(date:date,sleep:Double(minutes)/60,study:3,water:cups,steps:steps,mood:"Good",stress:3,score:80))
        }
        draft.archive = archive
        XCTAssertTrue(model.commit(draft))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap{$0 as? UIWindowScene}.first)
        let window = UIWindow(windowScene:scene)
        defer { window.isHidden = true }
        for (name,body,style) in [
            ("SampleMonth",AnyView(HealthCalendar(model:model,date:selected)),UIUserInterfaceStyle.light),
            ("SampleHeat",AnyView(HealthCalendar(model:model,date:selected,metric:.steps)),.dark),
            ("SampleTrend",AnyView(StatisticsView(model:model,anchor:selected)),.light),
            ("SampleDay",AnyView(DayPage(model:model,date:selected)),.dark)
        ] {
            let controller = UIHostingController(rootView:NavigationStack { body }.tint(.pink).environment(\.locale,Locale(identifier:"zh_CN")))
            window.overrideUserInterfaceStyle = style
            window.rootViewController = controller
            window.isHidden = false
            controller.view.layoutIfNeeded()
            try await Task.sleep(for:.milliseconds(550))
            let image = UIGraphicsImageRenderer(bounds:window.bounds).image { _ in
                window.drawHierarchy(in:window.bounds,afterScreenUpdates:true)
            }
            XCTAssertGreaterThan(image.size.width,320)
            let shot = XCTAttachment(image:image)
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
    }
}
