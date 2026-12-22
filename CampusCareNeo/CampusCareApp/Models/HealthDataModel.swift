import Foundation
import Combine

struct HealthRecord: Codable, Identifiable {
    var id = UUID()
    let date: Date
    var sleep: Double
    let study: Double
    var water: Int
    var steps: Int
    let mood: String
    let stress: Int
    var score: Int
}

// A single commit keeps check-ins, watch event IDs and activity totals together.
struct Journal: Codable {
    var history: [HealthRecord] = []
    var activity: [String: DailyActivity] = [:]
    var resetAt: Date?
    var archive: PhoneArchive?
    var selection: WatchPlan?
    var goals: [String: DailyGoals]?

    func targets(_ date: Date) -> DailyGoals {
        let day = DailyActivity.key(date)
        guard let goals, let key = goals.keys.filter({ $0 <= day }).max(),
              let target = goals[key], target.valid else { return DailyGoals() }
        return target
    }
}

@MainActor
final class HealthDataModel: ObservableObject {
    static let shared = HealthDataModel()
    let vault: LocalVault?
    let emptyArchive = PhoneArchive()
    let defaults: UserDefaults
    private let journalKey = "campusJournal.v1"
    @Published private(set) var journal = Journal()
    @Published private(set) var today = Calendar.current.startOfDay(for: Date())
    @Published private(set) var storageError: String?
    var readFailed = false

    init(defaults: UserDefaults = .standard, vault: LocalVault? = nil) {
        self.vault = vault ?? (defaults === UserDefaults.standard ? LocalVault() : nil)
        self.defaults = defaults
        restore()
    }

    var goals: DailyGoals { journal.targets(today) }
    func goals(on date: Date) -> DailyGoals { journal.targets(date) }

    @discardableResult
    func setGoals(_ targets: DailyGoals) -> Bool {
        refreshToday()
        guard targets.valid else { return false }
        var next = journal
        var values = next.goals ?? [:]
        values[DailyActivity.key(today)] = targets
        next.goals = values
        return commit(next)
    }

    var history: [HealthRecord] { journal.history }
    var activity: [String: DailyActivity] { journal.activity }
    var todayRecord: HealthRecord? { record(on: today) }
    var hasRecordedToday: Bool { todayRecord != nil }
    var water: Int { cups(on: today) ?? 0 }
    var steps: Int { stepCount(on: today) ?? 0 }
    var week: [Date] {
        (-6...0).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
    }

    func record(on date: Date) -> HealthRecord? {
        history.first { Calendar.current.isDate($0.date, inSameDayAs: date) }
    }

    func cups(on date: Date) -> Int? {
        activity[DailyActivity.key(date)]?.water ?? record(on: date)?.water
    }

    var plan: WatchPlan { journal.selection ?? WatchPlan() }

    func summary(on date: Date) -> WatchSummaryDay {
        (activity[DailyActivity.key(date)] ?? DailyActivity()).selection(on: date, plan: plan)
    }

    func stepCount(on date: Date) -> Int? {
        let summary = summary(on: date)
        if summary.label == "Apple 健康", summary.sample?.steps == nil,
           let old = record(on: date)?.steps, old > 0 { return old }
        return summary.sample?.steps
    }

    @discardableResult func updatePlan(_ change: (inout WatchPlan) -> Void) -> Bool {
        var next = journal
        var updated = plan
        change(&updated)
        if updated == plan { return true }
        next.selection = updated
        return commit(next)
    }

    @discardableResult func select(_ source: WatchSource, start: Date, end: Date? = nil) -> Bool {
        let now = Date()
        guard start <= now, (end ?? .distantFuture) > start else { return false }
        return updatePlan { plan in
            if end == nil {
                plan.changedAt = now
                plan.snoozedUntil = nil
            }
            plan.rules.append(SourceRule(source: source, start: start, end: end))
        }
    }

    func snooze() {
        updatePlan { $0.snoozedUntil = Date().addingTimeInterval(86400) }
    }

    func importWatch(_ days: [String: [SensorDay]]) {
        var next = journal
        var selection = plan
        var modified = false
        for (key, points) in days {
            let valid = points.filter { $0.captured > (journal.resetAt ?? .distantPast) }
            guard let last = valid.last, next.activity[key]?.watchPoints != valid else { continue }
            next.activity[key,default: DailyActivity()].watchPoints = valid
            selection.note(.apple, at: last.captured)
            modified = true
        }
        if modified {
            next.selection = selection
            commit(next)
        }
    }

    func refreshToday() {
        let day = Calendar.current.startOfDay(for: Date())
        if day != today { today = day }
    }

    func restore() {
        do {
            var restored = Journal()
            let disk = try vault?.read()
            if let disk {
                restored = try JSONDecoder().decode(Journal.self, from:disk)
            } else if defaults.object(forKey: journalKey) != nil {
                guard let bytes = defaults.data(forKey: journalKey) else { throw CocoaError(.fileReadCorruptFile) }
                restored = try JSONDecoder().decode(Journal.self, from: bytes)
            } else {
                if let bytes = defaults.data(forKey: "healthHistory") {
                    restored.history = try JSONDecoder().decode([HealthRecord].self, from: bytes)
                }
                if let bytes = defaults.data(forKey: "dailyActivity") {
                    restored.activity = try JSONDecoder().decode([String: DailyActivity].self, from: bytes)
                }
                restored.resetAt = defaults.object(forKey: "activityResetAt") as? Date
            }
            restored.history.sort { $0.date > $1.date }
            reconcile(&restored)
            if restored.archive == nil { restored.archive = emptyArchive }
            if disk == nil, let vault {
                let migrated = try JSONEncoder().encode(restored)
                try vault.write(migrated)
                guard try vault.read() == migrated else { throw ArchiveError.storage }
            }
            journal = restored
            storageError = nil
            readFailed = false
        } catch {
            readFailed = true
            storageError = "Couldn’t open your saved records. Editing is paused to protect them."
        }
    }

    private func reconcile(_ next: inout Journal) {
        for index in next.history.indices {
            var record = next.history[index]
            guard let day = next.activity[DailyActivity.key(record.date)] else { continue }
            record.water = day.water ?? record.water
            let summary = day.selection(on: record.date, plan: next.selection ?? WatchPlan())
            record.steps = summary.sample?.steps ?? (summary.label == "Apple 健康" ? record.steps : 0)
            record.score = calculateScore(sleep: record.sleep, study: record.study,
                                          water: record.water, steps: record.steps, stress: record.stress, goals: next.targets(record.date))
            next.history[index] = record
        }
    }

    @discardableResult
    func commit(_ draft: Journal) -> Bool {
        guard !readFailed else { return false }
        var next = draft
        reconcile(&next)
        do {
            let bytes = try JSONEncoder().encode(next)
            if let vault { try vault.write(bytes) }
            else { defaults.set(bytes, forKey: journalKey) }
            let planChanged = journal.selection != next.selection
            journal = next
            if planChanged && defaults === UserDefaults.standard { WatchReminder.update(plan) }
            storageError = nil
            return true
        } catch {
            storageError = "Changes couldn’t be saved. Please try again."
            return false
        }
    }

    func resetActivity() {
        readFailed = false
        commit(Journal(resetAt: Date()))
    }

    @discardableResult
    func receiveCup(id: UUID, date: Date, delta: Int = 1) -> Bool {
        guard delta == 1 || delta == -1 else { return false }
        guard !readFailed else { return false }
        if let reset = journal.resetAt, date <= reset { return true }
        guard !activity.values.contains(where: { $0.receivedCups.contains(id) }) else { return true }
        refreshToday()
        var next = journal
        next.activity[DailyActivity.key(date), default: DailyActivity()].addCup(id, delta: delta, previousWater: cups(on: date) ?? 0)
        return commit(next)
    }

    func adjustWater(by delta: Int) {
        refreshToday()
        guard delta == 1 || delta == -1 else { return }
        var next = journal
        next.activity[DailyActivity.key(today), default: DailyActivity()].water = max(0, water + delta)
        commit(next)
    }

    @discardableResult
    func recordSensors(_ samples: SensorDay, fromZepp: Bool) -> Bool {
        guard !readFailed, samples.captured <= Date().addingTimeInterval(120) else { return false }
        if let reset = journal.resetAt, samples.captured <= reset { return true }
        refreshToday()
        let key = DailyActivity.key(samples.captured)
        var day = activity[key] ?? DailyActivity()
        var next = journal
        if fromZepp {
            var points = day.points(.zepp)
            guard !points.contains(where: { $0.captured == samples.captured }) else { return true }
            points.append(samples)
            points.sort { $0.captured < $1.captured }
            day.zeppPoints = points
            day.zepp = points.last
            var selection = plan
            selection.note(.zepp, at: samples.captured)
            next.selection = selection
        } else {
            if let old = day.apple, old.captured >= samples.captured { return true }
            day.apple = samples
        }
        next.activity[key] = day
        return commit(next)
    }

    func receiveSteps(_ samples: [Date: Int]) {
        refreshToday()
        var next = journal
        var modified = false
        for (date, total) in samples where total >= 0 && date > (journal.resetAt ?? .distantPast) {
            let key = DailyActivity.key(date)
            if next.activity[key]?.steps != total {
                next.activity[key, default: DailyActivity()].steps = total
                modified = true
            }
        }
        if modified { commit(next) }
    }

    @discardableResult
    func updateFromCheckin(sleep: Double, study: Double, water: Int, mood: String) -> Bool {
        refreshToday()
        let stress = ["Great": 2, "Good": 3, "OK": 5, "Tired": 7, "Exhausted": 8][mood] ?? 5
        guard (0...24).contains(sleep), (0...24).contains(study), water >= 0 else { return false }
        let record = HealthRecord(id: todayRecord?.id ?? UUID(), date: Date(), sleep: sleep, study: study,
                                  water: water, steps: steps, mood: mood, stress: stress, score: 0)
        var next = journal
        next.history.removeAll { Calendar.current.isDate($0.date, inSameDayAs: today) }
        next.history.insert(record, at: 0)
        next.activity[DailyActivity.key(today), default: DailyActivity()].water = water
        return commit(next)
    }

    func calculateCurrentScore() -> Int { todayRecord?.score ?? 0 }

    func calculateScore(sleep: Double, study: Double, water: Int, steps: Int, stress: Int, goals: DailyGoals) -> Int {
        let sleepRatio = sleep / goals.sleepHours
        let stepRatio = Double(steps) / Double(goals.steps)
        let waterRatio = Double(water) / Double(goals.cups)
        var score = 0
        
        if sleepRatio >= 1.0 { score += 30 }
        else if sleepRatio >= 0.875 { score += 25 }
        else if sleepRatio >= 0.75 { score += 18 }
        else if sleepRatio >= 0.625 { score += 10 }
        else if sleep > 0 { score += 5 }
        
        if study >= 4 && study <= 6 { score += 20 }
        else if study > 6 { score += 15 }
        else if study >= 3 { score += 12 }
        else if study >= 2 { score += 8 }
        else if study > 0 { score += 5 }
        
        if stepRatio >= 1.25 { score += 20 }
        else if stepRatio >= 1.0 { score += 18 }
        else if stepRatio >= 0.75 { score += 14 }
        else if stepRatio >= 0.5 { score += 8 }
        else if steps > 0 { score += 3 }
        
        if waterRatio >= 1.0 { score += 15 }
        else if waterRatio >= 0.75 { score += 12 }
        else if waterRatio >= 0.5 { score += 8 }
        else if water > 0 { score += 3 }
        
        if stress <= 3 { score += 15 }
        else if stress <= 5 { score += 12 }
        else if stress <= 7 { score += 8 }
        else if stress > 0 { score += 4 }
        
        return min(score, 100)
    }

}
