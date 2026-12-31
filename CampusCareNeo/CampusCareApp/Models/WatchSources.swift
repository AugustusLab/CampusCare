import Foundation

enum WatchSource: String, Codable, Identifiable, CaseIterable {
    case apple, zepp
    var id: String { rawValue }
    var title: String { self == .apple ? "Apple Watch" : "华米手表" }
    var other: Self { self == .apple ? .zepp : .apple }
}

struct SourceRule: Identifiable, Codable, Equatable {
    var id = UUID()
    let source: WatchSource
    let start: Date
    let end: Date?
    func contains(_ date: Date) -> Bool { date >= start && date < (end ?? .distantFuture) }
}

struct WatchPlan: Codable, Equatable {
    var rules: [SourceRule] = []
    var lastApple: Date?
    var lastZepp: Date?
    var initial: WatchSource?
    var appleConnected = false
    var zeppConnected = false
    var snoozedUntil: Date?
    var reminderHours = 24
    var requireRecentAlternative: Bool?
    var changedAt: Date?
    var both: Bool { (appleConnected || lastApple != nil) && (zeppConnected || lastZepp != nil) }
    var primary: WatchSource? { rules.last(where: { $0.end == nil })?.source }
    func last(_ source: WatchSource) -> Date? { source == .apple ? lastApple : lastZepp }

    mutating func note(_ source: WatchSource, at time: Date) {
        if initial == nil { initial = source }
        if source == .apple { lastApple = max(time, lastApple ?? .distantPast) }
        else { lastZepp = max(time, lastZepp ?? .distantPast) }
    }

    func needsSwitch(at now: Date) -> Bool {
        guard let main = primary, reminderHours > 0, (snoozedUntil ?? .distantPast) <= now else { return false }
        let limit = now.addingTimeInterval(-Double(reminderHours) * 3600)
        let latest = max(last(main) ?? .distantPast, changedAt ?? .distantPast)
        guard latest <= limit else { return false }
        if requireRecentAlternative == false { return both }
        guard let other = last(main.other) else { return false }
        return other > limit && other > latest
    }

    // Explicit time-range corrections take priority over changes of the primary watch.
    func source(at date: Date, fallback: WatchSource) -> WatchSource {
        rules.last(where: { $0.end != nil && $0.contains(date) })?.source
            ?? rules.last(where: { $0.end == nil && $0.contains(date) })?.source ?? fallback
    }

    func intervals(_ day: Date, fallback: WatchSource) -> [(Date, Date, WatchSource)] {
        let window = Calendar.current.dateInterval(of: .day, for: day)!
        let edges = Set(rules.flatMap { [$0.start, $0.end ?? .distantFuture] }
            .filter { $0 > window.start && $0 < window.end } + [window.start, window.end]).sorted()
        var result: [(Date,Date,WatchSource)] = []
        for (a,b) in zip(edges,edges.dropFirst()) {
            let selected = source(at: a, fallback: fallback)
            if result.last?.2 == selected { result[result.count-1].1 = b }
            else { result.append((a,b,selected)) }
        }
        return result
    }
}

struct WatchSummaryDay {
    var sample: SensorDay?
    var incomplete = false
    var label = ""
}

extension DailyActivity {
    func points(_ source: WatchSource) -> [SensorDay] {
        if source == .apple { return watchPoints?.isEmpty == false ? watchPoints! : wristSnapshots ?? [] }
        return zeppPoints ?? zepp.map { [$0] } ?? []
    }

    func selection(on date: Date, plan: WatchPlan) -> WatchSummaryDay {
        let applePoints = points(.apple)
        let zeppSamples = points(.zepp)
        let fallback: WatchSource = applePoints.isEmpty ? .zepp : zeppSamples.isEmpty ? .apple : plan.initial ?? .apple
        let parts = plan.intervals(date, fallback: fallback)
        if applePoints.isEmpty && zeppSamples.isEmpty && !plan.rules.contains(where: {
            $0.start < Calendar.current.dateInterval(of: .day, for: date)!.end && ($0.end ?? .distantFuture) > Calendar.current.startOfDay(for: date)
        }) {
            var legacy = apple ?? SensorDay(captured: date)
            legacy.steps = steps
            return WatchSummaryDay(sample: legacy, label: "Apple 健康")
        }
        var result = WatchSummaryDay(label: parts.count == 1 ? parts[0].2.title : "按时段整合")
        var merged = SensorDay(captured: date)
        var found = false
        for (lower,upper,source) in parts where lower <= Date() {
            let stream = source == .apple ? applePoints : zeppSamples
            // A traveller's stored civil date stays authoritative even if the phone has changed zone.
            let within = parts.count == 1 ? stream : stream.filter { $0.captured >= lower && $0.captured < upper }
            guard let last = within.last else { result.incomplete = true; continue }
            found = true
            merged.captured = last.captured
            for point in within {
                merged.pulse = point.pulse ?? merged.pulse
                merged.oxygen = point.oxygen ?? merged.oxygen
                merged.sleep = point.sleep ?? merged.sleep
                merged.stress = point.stress ?? merged.stress
            }
            // The values are cumulative since midnight. Never add an entire partial day's
            // count or prorate a long gap across a change of device.
            func delta(_ field: KeyPath<SensorDay, Int?>) -> Int? {
                guard let end = within.last(where: { $0[keyPath: field] != nil }),
                      let total = end[keyPath: field] else { return nil }
                if lower == Calendar.current.startOfDay(for: date) { return total }
                let earlier = stream.last { $0.captured < lower && $0[keyPath: field] != nil }
                if let earlier, ((source == .apple && watchPoints?.isEmpty == false) || lower.timeIntervalSince(earlier.captured) <= 900),
                   let base = earlier[keyPath: field] { return max(0, total - base) }
                if source == .apple && watchPoints?.isEmpty == false { return total }
                result.incomplete = true
                guard let first = within.first(where: { $0[keyPath: field] != nil }),
                      first.captured < end.captured, let base = first[keyPath: field] else { return nil }
                return max(0, total - base)
            }
            if let count = delta(\.steps) { merged.steps = (merged.steps ?? 0) + count }
            else { result.incomplete = true }
            if let exercise = delta(\.exercise) { merged.exercise = (merged.exercise ?? 0) + exercise }
            if let calories = delta(\.calories) { merged.calories = (merged.calories ?? 0) + calories }
            if let distance = delta(\.distance) { merged.distance = (merged.distance ?? 0) + distance }
        }
        if found { result.sample = merged }
        return result
    }
}
