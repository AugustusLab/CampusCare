import SwiftUI
import XCTest
@testable import CampusCareApp

final class HistoryTests: XCTestCase {
    @MainActor func testArchiveProtection() throws {
        let date = Date()
        let old = date.addingTimeInterval(-86400*400)
        var entry = WatchEntry(owner:"profile",device:"A",source:"apple",captured:old,zone:"UTC",day:WatchEntry.dayKey(old),modified:old,goals:DailyGoals(),values:["steps":0])
        let key = entry.key
        var ledger = WatchLedger(entries:[key:entry])
        XCTAssertEqual(ledger.retention,30)
        XCTAssertFalse(ledger.needsReminder(at:old.addingTimeInterval(604799)))
        XCTAssertTrue(ledger.needsReminder(at:old.addingTimeInterval(604800)))
        ledger.clean(date,uptime:1)
        XCTAssertEqual(ledger.pending.count,1)
        ledger.acknowledge(key,at:date)
        ledger.acknowledge(key,at:date.addingTimeInterval(100))
        XCTAssertEqual(ledger.entries[key]?.deadline,date.addingTimeInterval(30*86400))
        ledger.setRetention(365); ledger.setRetention(366)
        XCTAssertEqual(ledger.retention,365)
        ledger.setRetention(7)
        let end = date.addingTimeInterval(7*86400)
        ledger.clean(end,uptime:1+604800,sending:[key])
        XCTAssertNotNil(ledger.entries[key])
        ledger.clean(end,uptime:1+604800)
        XCTAssertNil(ledger.entries[key])
        entry.acknowledge(version:1,at:date)
        entry.revise(["steps":42],at:date)
        entry.acknowledge(version:1,at:date)
        XCTAssertFalse(entry.canRemove(at:.distantFuture))
    }
    @MainActor func testMigrationRestoreAndFailures() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { try? FileManager.default.removeItem(at:root); defaults.removePersistentDomain(forName:suite) }
        let vault = LocalVault(root:root)
        let date = Date()
        let key = DailyActivity.key(date)
        let old = Journal(activity:[key:DailyActivity(water:2)])
        defaults.set(try JSONEncoder().encode(old),forKey:"campusJournal.v1")
        let model = HealthDataModel(defaults:defaults,vault:vault)
        XCTAssertEqual(model.water,2)
        let item = WatchEntry(owner:"me",device:"A",source:"apple",captured:date,zone:TimeZone.current.identifier,day:key,modified:date,goals:DailyGoals(),values:["cups":3],cupDelta:1)
        let first = try model.ingest(item,pending:1)
        XCTAssertEqual(try model.ingest(item,pending:1),first)
        XCTAssertEqual(model.water,3)
        try model.manualCopy()
        let copy = try XCTUnwrap(model.copies.first)
        model.adjustWater(by:1)
        XCTAssertEqual(model.water,4)
        try model.restoreCopy(copy)
        XCTAssertEqual(model.water,3)
        let reboot = HealthDataModel(defaults:defaults,vault:vault)
        XCTAssertEqual(reboot.water,3)
        XCTAssertEqual(try reboot.ingest(item,pending:1),first)
        let bytes = try Data(contentsOf:copy)
        XCTAssertThrowsError(try LocalVault.open(bytes.dropLast()))
        let bad = LocalVault(root:copy)
        let broken = HealthDataModel(defaults:defaults,vault:bad)
        XCTAssertTrue(broken.readFailed)
        XCTAssertThrowsError(try broken.ingest(item,pending:1))
        try reboot.eraseLocal()
        XCTAssertThrowsError(try reboot.ingest(item,pending:1))
        XCTAssertEqual(reboot.water,0)
    }
    @MainActor func testHistoryAndMissing() throws {
        let cal = DayWindow.calendar
        let day = cal.date(from:DateComponents(year:2024,month:2,day:29))!
        XCTAssertEqual(DayWindow.grid(day,week:false).compactMap{$0}.count,29)
        XCTAssertEqual(WatchEntry.dayKey(DayWindow.shift(day,1)),"2024-03-01")
        let dec = cal.date(from:DateComponents(year:2024,month:12,day:1))!
        XCTAssertEqual(WatchEntry.dayKey(DayWindow.shift(dec,31)),"2025-01-01")
        let journal = Journal(goals:["2024-12-01":DailyGoals(),"2024-12-15":DailyGoals(steps:10000,milliliters:330)])
        XCTAssertEqual(journal.targets(DayWindow.shift(dec,13)).steps,8000)
        XCTAssertEqual(journal.targets(DayWindow.shift(dec,14)).steps,10000)
        let days = [BookDay(date:day,goals:DailyGoals(),values:["steps":0]),BookDay(date:dec,goals:DailyGoals()),BookDay(date:dec,goals:DailyGoals(),values:["steps":500])]
        XCTAssertEqual(DayStats(days:days).average(.steps),250)
        XCTAssertNil(DayStats(days:days).average(.pulse))
    }
    @MainActor func testCalendarPreviews() throws {
        let day = DayWindow.calendar.startOfDay(for:Date())
        let dates = DayWindow.grid(day,week:false).compactMap{$0}
        let days = dates.enumerated().map { i,d -> BookDay in
            var item = BookDay(date:d,goals:DailyGoals())
            if d <= day && i%8 != 0 { item.values=["steps":Double((i*1161)%10500),"cups":Double(i%10),"pulse":78,"sleep":415,"exercise":Double(i%5)*10] }
            return item
        }
        for width in [158,184] {
            let board = CalendarBoard(wrist:true,selected:.constant(day),week:.constant(false),filter:.constant(nil),days:days,open:{_ in},inspect:{_ in})
                .frame(width:CGFloat(width)).padding(6).background(.black).environment(\.colorScheme,.dark)
                .environment(\.locale,Locale(identifier:"zh_CN"))
            let render = ImageRenderer(content:board)
            render.scale = 3
            let shot = XCTAttachment(image:try XCTUnwrap(render.uiImage))
            shot.name = "WatchCalendar-\(width)"
            shot.lifetime = .keepAlways
            add(shot)
        }
    }
}

extension HistoryTests {
    @MainActor func testPhonePacketCommitAndEditReceipt() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let model = HealthDataModel(defaults:defaults)
        let device = UUID()
        let seconds = Int(Date().timeIntervalSince1970)-60
        let captured = Date(timeIntervalSince1970:Double(seconds))
        let offset = TimeZone.current.secondsFromGMT(for:captured)/60+1440
        var header: [UInt8] = [10,4,6,9,2,6,1,5,0,1,0]
        header += ZeppPacket.little(offset,2)
        header += [1,0,10,0,0,0,5]
        let data: [UInt8] = [5] + ZeppPacket.little(seconds,4) + [16,39,0,0,72,98,194,1,35,55,1,255,255,255,255]
        let extra: [UInt8] = [17,20,0,6,90,0,122,13,30,0,82,10,0,42,0,0,0]
        let first = try ZeppPacket.persist(header:header,payload:data,extras:extra,device:device,model:model)
        XCTAssertEqual(first.count,15)
        XCTAssertEqual(first.first,11)
        XCTAssertEqual(try ZeppPacket.persist(header:header,payload:data,extras:extra,device:device,model:model),first)
        XCTAssertEqual(model.archive.receipts.count,1)
        let day = DayWindow.calendar.startOfDay(for:captured)
        XCTAssertEqual(model.book([day])[0].values["exercise"],20)
        XCTAssertEqual(model.book([day])[0].values["standHours"],6)
        XCTAssertTrue(model.saveEdit(date:day,cups:4,sleep:410,note:"本机"))
        let edit = try XCTUnwrap(model.revision(for:"zepp"))
        XCTAssertEqual(edit.frame.count,19)
        XCTAssertTrue(model.saveEdit(date:day,cups:5,sleep:420,note:"本机"))
        XCTAssertFalse(model.confirmEdit(edit.token,source:"zepp"))
        let latest = try XCTUnwrap(model.revision(for:"zepp"))
        XCTAssertTrue(model.confirmEdit(latest.token,source:"zepp"))
        XCTAssertNil(model.revision(for:"zepp"))
        XCTAssertEqual(model.cups(on:day),5)
    }
    @MainActor func testWriteFailsAfterValidOpen() throws {
        let suite = UUID().uuidString
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite); try? FileManager.default.removeItem(at:root) }
        let vault = LocalVault(root:root)
        let model = HealthDataModel(defaults:defaults,vault:vault)
        XCTAssertFalse(model.readFailed)
        try FileManager.default.moveItem(at:vault.database,to:root.appendingPathComponent("prior"))
        try FileManager.default.createDirectory(at:vault.database,withIntermediateDirectories:false)
        let now = Date()
        let row = WatchEntry(owner:"local",device:"test",source:"apple",captured:now,zone:TimeZone.current.identifier,
                             day:WatchEntry.dayKey(now),modified:now,goals:DailyGoals(),values:["cups":1],cupDelta:1)
        XCTAssertThrowsError(try model.ingest(row,pending:1))
        XCTAssertEqual(model.water,0)
        XCTAssertTrue(model.archive.receipts.isEmpty)
        XCTAssertNotNil(model.storageError)
    }
}
