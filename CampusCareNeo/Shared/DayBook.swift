import Foundation
import SwiftUI

enum DayMetric: String, CaseIterable, Identifiable {
    case steps, cups, sleep, exercise, pulse
    var id: String { rawValue }
    var color: Color {
        switch self { case .steps: .orange; case .cups: .blue; case .sleep: .purple; case .exercise: .green; case .pulse: .red }
    }
    var name: String {
        switch self { case .steps: "步数"; case .cups: "饮水"; case .sleep: "睡眠"; case .exercise: "运动"; case .pulse: "心率" }
    }
    var unit: String {
        switch self { case .steps: "步"; case .cups: "杯"; case .sleep,.exercise: "分"; case .pulse: "次/分" }
    }
    var icon: String {
        switch self { case .steps:"figure.walk"; case .cups:"drop.fill"; case .sleep:"moon.fill"; case .exercise:"figure.run"; case .pulse:"heart.fill" }
    }
    func goal(_ goals: DailyGoals) -> Int? {
        switch self { case .steps: goals.steps; case .cups: goals.cups; case .sleep: goals.sleepMinutes; case .exercise: goals.exerciseMinutes; case .pulse:nil }
    }
}

struct BookDay: Identifiable {
    var date: Date
    var id: Date { date }
    var goals: DailyGoals
    var values: [String:Double] = [:]
    var records: [WatchEntry] = []
    var pulse: [Date:Double] = [:]
    var pulseTotal = 0.0
    var pulseCount = 0
    var stages: [SleepSpan] = []
    var origin = ""
    var time: Date?
    var score: Int?
    var study: Double?
    var mood: String?
    var note = ""
    var editStatus = ""
    var empty: Bool { values.isEmpty && records.isEmpty && score == nil && note.isEmpty }
    var pending: Int { records.filter { $0.received == nil }.count }
    var sync: String {
        if pending > 0 { return "待同步 \(pending) 条" }
        if !records.isEmpty { return "已同步 \(records.count) 条" }
        return empty ? "无健康数据" : "本机记录"
    }
    var backup: String {
        var result = sync
        if let deadline = records.compactMap(\.deadline).min() {
            let days = Int(ceil(deadline.timeIntervalSinceNow/86400))
            result += days > 0 ? " · 最早 \(days) 天后到期" : " · 含已到期备份"
        }
        if pending > 0 { result += " · 未同步记录不清理" }
        if !editStatus.isEmpty { result += "\n" + editStatus }
        return result
    }
    func fraction(_ m: DayMetric) -> Double? {
        guard let n = values[m.id], let target = m.goal(goals) else { return nil }
        return n / Double(target)
    }
    var volume: Double? { values["cups"].map { $0*Double(goals.milliliters) } }
    var complete: Bool { DayMetric.allCases.dropLast().allSatisfy { (fraction($0) ?? 0) >= 1 } }
    var filled: Int { DayMetric.allCases.filter { values[$0.id] != nil }.count }
    func description(_ m: DayMetric) -> String {
        guard let v = values[m.id] else { return "—" }
        let text = Int(v.rounded()).formatted()
        if let goal = m.goal(goals) { return "\(text) / \(goal.formatted()) \(m.unit)" }
        return text + " " + m.unit
    }
    static func wrist(_ day: Date, entries: [WatchEntry]) -> Self {
        let sorted = entries.sorted { $0.captured < $1.captured }
        var item = Self(date:day,goals:sorted.last?.goals ?? DailyGoals(),records:sorted,origin:"Apple Watch",time:sorted.last?.captured)
        for row in sorted {
            item.values.merge(row.values) { _,b in b }
            if let value = row.values["pulse"] { item.pulse[row.captured] = value }
        }
        return item
    }
}

struct DayWindow {
    static var calendar: Calendar { Calendar(identifier:.gregorian) }
    static func shift(_ date: Date,_ amount: Int,_ unit: Calendar.Component = .day) -> Date {
        calendar.date(byAdding:unit,value:amount,to:date) ?? date
    }
    static func days(from first: Date, to last: Date) -> [Date] {
        var current = calendar.startOfDay(for:first)
        var result = [Date]()
        while current <= last {
            result.append(current)
            guard let next = calendar.date(byAdding:.day,value:1,to:current), next > current else { break }
            current = next
        }
        return result
    }
    static func grid(_ date: Date, week: Bool) -> [Date?] {
        let cal = calendar
        let first = cal.dateInterval(of:.month,for:date)!.start
        let offset = (cal.component(.weekday,from:first)+5)%7
        if week {
            let start = -(cal.component(.weekday,from:date)+5)%7
            return (0..<7).map { shift(date,$0+start) }
        }
        return Array(repeating:nil,count:offset) + (0..<cal.range(of:.day,in:.month,for:first)!.count).map { shift(first,$0) }
    }
}
