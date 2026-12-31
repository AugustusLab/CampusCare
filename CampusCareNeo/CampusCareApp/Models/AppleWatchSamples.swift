import HealthKit
import Foundation

// The iPhone HealthKit total may contain phone steps or a Zepp import.
// Use only samples whose originating hardware identifies itself as an Apple Watch.
enum AppleWatchSamples {
    static func collect(_ store: HKHealthStore, now: Date) async throws -> [String:[SensorDay]] {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now))!
        let range = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictEndDate)
        var points: [String:[Date:SensorDay]] = [:]
        func minute(_ date: Date) -> Date {
            Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / 60) * 60)
        }
        func isWatch(_ item: HKSample) -> Bool {
            item.sourceRevision.productType?.lowercased().hasPrefix("watch") == true
        }
        let types: [(HKQuantityTypeIdentifier, HKUnit)] = [
            (.activeEnergyBurned,.kilocalorie()), (.distanceWalkingRunning,.meter()),
            (.appleStandTime,.minute()), (.restingHeartRate,.count().unitDivided(by:.minute())),
            (.heartRateVariabilitySDNN,.secondUnit(with:.milli)), (.respiratoryRate,.count().unitDivided(by:.minute())),
            (.appleSleepingWristTemperature,.degreeCelsius()),
            (.stepCount,.count()), (.appleExerciseTime,.minute()),
            (.heartRate, .count().unitDivided(by: .minute())), (.oxygenSaturation,.percent())
        ]
        for (id, unit) in types {
            try Task.checkCancellation()
            let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: range)],
                                                sortDescriptors: [SortDescriptor(\.endDate)])
            guard let samples = try? await query.result(for:store) else { continue }
            var totals: [String:Double] = [:]
            for sample in samples where isWatch(sample) {
                let key = DailyActivity.key(sample.endDate)
                let slot = minute(sample.endDate)
                let raw = sample.quantity.doubleValue(for: unit)
                var record = points[key]?[slot] ?? SensorDay(captured: slot)
                totals[key,default: 0] += raw
                switch id {
                case .stepCount: record.steps = Int(totals[key]!.rounded())
                case .appleExerciseTime: record.exercise = Int(totals[key]!.rounded())
                case .heartRate:
                    record.pulse = Int(raw.rounded())
                    record.pulseSum = (record.pulseSum ?? 0) + raw
                    record.pulseCount = (record.pulseCount ?? 0) + 1
                case .distanceWalkingRunning: record.distance = Int(totals[key]!.rounded())
                case .activeEnergyBurned: record.calories = Int(totals[key]!.rounded())
                case .appleStandTime: record.standMinutes = totals[key]
                case .restingHeartRate: record.rest = raw
                case .heartRateVariabilitySDNN: record.hrv = raw
                case .respiratoryRate: record.resp = raw
                case .appleSleepingWristTemperature: record.wrist = raw
                case .oxygenSaturation: record.oxygen = Int((raw * 100).rounded())
                default: break
                }
                points[key,default: [:]][slot] = record
            }
        }
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: range)], sortDescriptors: [])
        let stages: [HKCategoryValueSleepAnalysis] = [.asleepUnspecified,.asleepCore,.asleepDeep,.asleepREM]
        let sleep = ((try? await query.result(for: store)) ?? []).filter { item in
            isWatch(item) && stages.contains { $0.rawValue == item.value }
        }
        // Assign each night's sleep to the wake-up day using a noon-to-noon window.
        let groups = Dictionary(grouping: sleep) { sample in
            DailyActivity.key(calendar.date(byAdding: .hour, value: 12, to: sample.endDate)!)
        }
        for items in groups.values {
            guard let last = items.map(\.endDate).max() else { continue }
            let key = DailyActivity.key(last)
            let slot = minute(last)
            var point = points[key]?[slot] ?? SensorDay(captured: slot)
            let intervals = items.map { DateInterval(start: $0.startDate, end: $0.endDate) }
            let window = DateInterval(start: last.addingTimeInterval(-86400), end: last)
            point.stages = items.sorted { $0.startDate < $1.startDate }.map { item in
                let name: String
                switch HKCategoryValueSleepAnalysis(rawValue:item.value) {
                case .asleepCore: name = "核心"
                case .asleepDeep: name = "深睡"
                case .asleepREM: name = "快速眼动"
                default: name = "睡眠"
                }
                return SleepSpan(start:item.startDate,end:item.endDate,stage:name)
            }
            point.sleep = Int((HealthReading.coveredTime(intervals, in: window) / 60).rounded())
            points[key,default: [:]][slot] = point
        }
        return points.mapValues { $0.values.sorted { $0.captured < $1.captured } }
    }
}
