import SwiftUI
import HealthKit
import Foundation
import XCTest
import Testing
@testable import CampusCareApp

struct CampusCareAppTests {
    @MainActor @Test func targetsAndZeppReplay() throws {
        let suite = "CampusCareTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = HealthDataModel(defaults: defaults)
        let target = DailyGoals(steps: 10000, cups: 10, milliliters: 200, sleepMinutes: 450, exerciseMinutes: 45)
        #expect(model.setGoals(target))
        #expect(!model.setGoals(DailyGoals(cups: 0)))
        #expect(model.goals(on: model.week[5]) == DailyGoals())
        #expect(DailyGoals.unpack(try JSONEncoder().encode(target)) == target)
        let date = Date()
        let now = Int(date.timeIntervalSince1970)
        let time = (0..<4).map { UInt8(truncatingIfNeeded: now >> (8 * $0)) }
        let cup: [UInt8] = [3] + time + Array(1...15)
        #expect(ZeppPacket.accept(cup, into: model))
        model.adjustWater(by: 1)
        #expect(ZeppPacket.accept(cup, into: model))
        #expect(model.water == 2)
        var removal = cup
        removal[0] = 4
        removal[19] = 21
        #expect(ZeppPacket.accept(removal, into: model))
        #expect(ZeppPacket.accept(removal, into: model))
        #expect(model.water == 1)
        #expect(!ZeppPacket.accept([4], into: model))
        let vital: [UInt8] = [5] + time + [16,39,0,0,72,98,194,1,35,55,1,255,255,255,255]
        model.receiveSteps([model.today: 5200])
        #expect(ZeppPacket.accept(vital, into: model))
        #expect(model.steps == 10000)
        model.receiveSteps([model.today: 10200])
        #expect(model.steps == 10000) // A phone total must not replace watch data.
        let sample = try #require(model.activity[DailyActivity.key(date)]?.zepp)
        #expect(sample.pulse == 72 && sample.sleep == 450 && sample.distance == nil)
        let stale = SensorDay(captured: date.addingTimeInterval(-1), steps: 300)
        #expect(model.recordSensors(stale, fromZepp: true))
        let restored = HealthDataModel(defaults: defaults)
        #expect(restored.goals == target)
        #expect(restored.activity[DailyActivity.key(date)]?.zepp == sample)
        #expect(restored.water == 1)
        let packet = Array(ZeppPacket.reply(code: 123456, model: restored, date: date))
        #expect(packet.count == 20)
        #expect(Array(packet[7...]) == [1,0,16,39,10,200,0,194,1,9,16,39,0])
    }

    @MainActor @Test func mergeByIntervalAndUndo() throws {
        let suite = "SourceTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = HealthDataModel(defaults: defaults)
        let day = model.week[4]
        func time(_ minutes: Int) -> Date { day.addingTimeInterval(Double(minutes)*60) }
        let a = [SensorDay(captured: time(60), steps: 100, pulse: 69),
                 SensorDay(captured: time(120), steps: 400, pulse: 85),
                 SensorDay(captured: time(240), steps: 600, pulse: 79)]
        model.importWatch([DailyActivity.key(day):a])
        for (minute,total) in [(210,850),(119,100),(175,550)] {
            model.recordSensors(SensorDay(captured: time(minute),steps:total,pulse:73), fromZepp:true)
        }
        #expect(model.plan.both)
        #expect(model.select(.apple,start: day))
        #expect(model.stepCount(on: day) == 600)
        #expect(model.select(.zepp,start:time(120),end:time(180)))
        // Apple 100 before, Zepp 550 - 100 during, Apple 600 - 400 after.
        #expect(model.stepCount(on: day) == 750)
        #expect(model.summary(on: day).sample?.pulse == 79)
        #expect(model.plan.source(at: time(180),fallback:.zepp) == .apple)
        let restored = HealthDataModel(defaults: defaults)
        #expect(restored.stepCount(on: day) == 750)
        restored.updatePlan { $0.rules.removeLast() }
        #expect(restored.stepCount(on: day) == 600)
        #expect(restored.select(.zepp, start:time(120)))
        #expect(restored.stepCount(on: day) == 850)
        #expect(restored.activity[DailyActivity.key(day)]?.watchPoints == a)
        #expect(!restored.select(.apple,start:time(120),end:time(120)))
        let next = model.week[5]
        restored.importWatch([DailyActivity.key(next):[SensorDay(captured: next, steps: 1200)]])
        #expect(restored.stepCount(on:next) == nil)
        #expect(restored.summary(on:next).incomplete)
        restored.recordSensors(SensorDay(captured:next,steps:0), fromZepp:true)
        #expect(restored.stepCount(on:next) == 0)
    }

    @MainActor @Test func inactivityNeedsNewAlternative() {
        let now = Date()
        var plan = WatchPlan()
        plan.rules = [SourceRule(source:.apple,start:.distantPast,end:nil)]
        plan.note(.apple,at:now.addingTimeInterval(-90000))
        #expect(!plan.needsSwitch(at:now))
        plan.zeppConnected = true
        plan.requireRecentAlternative = false
        #expect(plan.needsSwitch(at:now))
        plan.requireRecentAlternative = true
        #expect(!plan.needsSwitch(at:now))
        plan.note(.zepp,at:now.addingTimeInterval(-60))
        #expect(plan.needsSwitch(at:now))
        plan.snoozedUntil = now.addingTimeInterval(120)
        #expect(!plan.needsSwitch(at:now))
        plan.snoozedUntil = nil
        plan.note(.apple,at:now)
        #expect(!plan.needsSwitch(at:now))
    }

    @MainActor @Test func sleepIntervalsClipAndMerge() {
        let start = Date(timeIntervalSince1970: 100000)
        let window = DateInterval(start: start, duration: 100)
        let samples = [
            DateInterval(start: start.addingTimeInterval(-20), duration: 40),
            DateInterval(start: start.addingTimeInterval(10), duration: 40),
            DateInterval(start: start.addingTimeInterval(80), duration: 50)
        ]
        #expect(HealthReading.coveredTime(samples.reversed(), in: window) == 70)
        #expect(HealthReading.coveredTime([], in: window) == 0)
        #expect(HealthMeasure.readTypes.count == HealthMeasure.all.filter { $0.type != nil }.count + 2)
        for metric in HealthMeasure.all {
            if let type = metric.type {
                #expect(type.is(compatibleWith: metric.scale), "Incorrect scale for \(metric.id)")
            }
        }
        #expect(Set(HealthMeasure.all.map(\.id)).count == HealthMeasure.all.count)
    }

    @MainActor @Test func legacyMigrationAndMissingDays() throws {
        let suite = "CampusCareTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = HealthRecord(date: Date(), sleep: 7.25, study: 4.5, water: 3, steps: 0,
                               mood: "Good", stress: 3, score: 62)
        defaults.set(try JSONEncoder().encode([old]), forKey: "healthHistory")
        let model = HealthDataModel(defaults: defaults)
        #expect(model.stepCount(on: model.today) == nil)
        #expect(model.week.count == 7)
        model.adjustWater(by: 1)
        model.receiveSteps([model.today: 0])
        let restored = HealthDataModel(defaults: defaults)
        #expect(restored.todayRecord?.id == old.id)
        #expect(restored.water == 4)
        #expect(restored.stepCount(on: restored.today) == 0)
        #expect(restored.week.compactMap { restored.stepCount(on: $0) } == [0])
        restored.updateFromCheckin(sleep: 7.75, study: 4.5, water: 4, mood: "Great")
        #expect(restored.history.count == 1)
        #expect(restored.todayRecord?.id == old.id)
        #expect(restored.todayRecord?.sleep == 7.75)
    }

    @MainActor @Test func unreadableRecordsArePreserved() throws {
        let suite = "CampusCareTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let broken = Data([0, 1, 2])
        defaults.set(broken, forKey: "healthHistory")
        let model = HealthDataModel(defaults: defaults)
        #expect(model.storageError != nil)
        #expect(!model.receiveCup(id: UUID(), date: Date()))
        model.receiveSteps([Date(): 700])
        #expect(defaults.data(forKey: "healthHistory") == broken)
        #expect(defaults.data(forKey: "campusJournal.v1") == nil)
    }

    @MainActor @Test func watchActivitySurvivesRetriesAndLateDelivery() throws {
        let suite = "CampusCareTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = HealthDataModel(defaults: defaults)
        let today = Date()
        let yesterday = try #require(Calendar.current.date(byAdding: .day, value: -1, to: today))
        let cup = UUID()

        model.receiveCup(id: cup, date: today)
        #expect(model.water == 1)
        #expect(!model.hasRecordedToday)
        model.updateFromCheckin(sleep: 7, study: 2, water: 3, mood: "Good")
        model.receiveCup(id: UUID(), date: today)
        model.receiveSteps([today: 7000, yesterday: 3000])
        model.receiveSteps([:]) // No samples available on a later refresh.
        model.receiveCup(id: UUID(), date: yesterday)

        let restored = HealthDataModel(defaults: defaults)
        restored.receiveCup(id: cup, date: today)
        #expect(restored.water == 4)
        #expect(restored.steps == 7000)
        #expect(restored.todayRecord?.steps == 7000)
        #expect(restored.todayRecord?.water == 4)
        #expect(restored.todayRecord?.sleep == 7)
        #expect(restored.todayRecord?.mood == "Good")
        #expect(restored.activity[DailyActivity.key(yesterday)]?.water == 1)
        #expect(restored.activity[DailyActivity.key(yesterday)]?.steps == 3000)
        restored.resetActivity()
        restored.receiveCup(id: cup, date: today)
        #expect(restored.water == 0)
        #expect(restored.history.isEmpty)
        #expect(restored.calculateCurrentScore() == 0)
    }
}

private final class ChatStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let valid = request.value(forHTTPHeaderField: "Authorization") == "Bearer test-only"
        let reply = HTTPURLResponse(url: request.url!, statusCode: valid ? 200 : 401,
                                    httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"choices":[{"message":{"content":"Test reply"}}]}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class ChatInteractionTests: XCTestCase {
    @MainActor func testCancelDuplicateAndNextReply() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ChatStub.self]
        let service = DeepSeekService(session: URLSession(configuration: config))
        service.configure("test-only")
        service.sendMessage("old") { _ in XCTFail("Cleared reply returned") }
        service.sendMessage("duplicate") { _ in XCTFail("Duplicate request returned") }
        service.clearHistory()
        let done = expectation(description: "New chat gets its reply")
        service.sendMessage("new") { reply in
            XCTAssertEqual(reply, "Test reply")
            done.fulfill()
        }
        await fulfillment(of: [done], timeout: 5)
        XCTAssertFalse(service.isLoading)
        service.configure("invalid-test-key")
        let denied = expectation(description: "Invalid key reported")
        service.sendMessage("again") { reply in
            XCTAssertTrue(reply.contains("Access denied"))
            denied.fulfill()
        }
        await fulfillment(of: [denied], timeout: 5)
    }
}

final class WatchSummaryTests: XCTestCase {
    @MainActor func testCompactSummary() throws {
        for width in [158, 184] {
            let view = WatchSummary(steps: 6284, cups: 5,
                                    pulse: HealthReading(value: 76, date: Date(), source: "模拟数据"),
                                    addCup: {}, open: { _ in })
                .frame(width: CGFloat(width))
                .padding(8)
                .background(.black)
                .environment(\.colorScheme, .dark)
                .environment(\.locale, Locale(identifier: "zh_CN"))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            let image = try XCTUnwrap(renderer.uiImage)
            XCTAssertLessThan(image.size.height, 228)
            let attachment = XCTAttachment(image: image)
            attachment.name = "WatchSummary-\(width)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}
