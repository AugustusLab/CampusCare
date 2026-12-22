import Combine
import HealthKit

@MainActor
final class StepReader: ObservableObject {
    @Published private(set) var count: Int?
    @Published private(set) var status = "授权读取 Apple 健康数据后即可查看。"
    @Published private(set) var busy = false
    @Published private(set) var readings: [String: HealthReading] = [:]
    @Published private(set) var lastRefresh: Date?
    private let store = HKHealthStore()
    private let type = HKQuantityType(.stepCount)
    private let defaults = UserDefaults.standard
    var onVitals: ((Date, [String: HealthReading]) -> Void)?
    var onSamples: (([Date: Int]) -> Void)?

    private var lastWatchRead = Date.distantPast
    private var generation = 0
    func reset() {
        lastWatchRead = .distantPast
        generation += 1
        count = nil
        readings = [:]
        lastRefresh = nil
        status = "授权读取 Apple 健康数据后即可查看。"
    }

    func refresh(requestAccess: Bool = false) async {
        let requestGeneration = generation
        guard !busy else { return }
        guard HKHealthStore.isHealthDataAvailable() else {
            status = "此设备无法使用 Apple 健康。"
            return
        }
        let now = Date()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let cached = defaults.object(forKey: "stepSampleDate") as? Date
        count = cached.map { calendar.isDate($0, inSameDayAs: today) } == true
            ? defaults.integer(forKey: "stepSampleCount") : nil
        if let lastRefresh, !calendar.isDateInToday(lastRefresh) { readings = [:]; self.lastRefresh = nil }
        guard requestAccess || defaults.bool(forKey: "askedForSteps") else { return }
        busy = true
        defer { busy = false }
        do {
            if requestAccess {
                try await store.requestAuthorization(toShare: [], read: HealthMeasure.readTypes)
                guard requestGeneration == generation else { return }
                defaults.set(true, forKey: "askedForSteps")
                defaults.set(true, forKey: "requestedWatchHealth")
            }
            if defaults.bool(forKey: "requestedWatchHealth") {
                let snapshot = try await HealthMeasure.fetch(store: store, now: now)
                guard requestGeneration == generation, !Task.isCancelled else { return }
                if Calendar.current.isDateInToday(now) {
                    readings = snapshot
                    lastRefresh = now
                    onVitals?(now, snapshot)
                }
            }
            let start = calendar.date(byAdding: .day, value: -6, to: today)!
            let range = HKQuery.predicateForSamples(withStart: start, end: now)
            let query = HKStatisticsCollectionQueryDescriptor(
                predicate: .quantitySample(type: type, predicate: range),
                options: .cumulativeSum, anchorDate: today, intervalComponents: DateComponents(day: 1))
            let collection = try await query.result(for: store)
            guard requestGeneration == generation else { return }
            var days: [Date: Int] = [:]
            collection.enumerateStatistics(from: start, to: now) { statistic, _ in
                if let quantity = statistic.sumQuantity() {
                    days[statistic.startDate] = Int(quantity.doubleValue(for: .count()))
                }
            }
            onSamples?(days)
            #if os(iOS)
            if defaults.bool(forKey: "requestedWatchHealth"),
               requestAccess || now.timeIntervalSince(lastWatchRead) >= 300,
               let sourceDays = try? await AppleWatchSamples.collect(store, now: now) {
                guard requestGeneration == generation, !Task.isCancelled else { return }
                HealthDataModel.shared.importWatch(sourceDays)
                lastWatchRead = now
            }
            #endif
            guard Calendar.current.isDateInToday(today) else {
                count = nil
                status = "刷新以查看今日步数。"
                return
            }
            if let value = days[today] {
                count = value
                defaults.set(value, forKey: "stepSampleCount")
                defaults.set(now, forKey: "stepSampleDate")
                status = "更新于 " + now.formatted(date: .omitted, time: .shortened)
                return
            }
            status = "今天暂无可读步数，请检查健康权限。"
        } catch {
            guard requestGeneration == generation else { return }
            status = "刷新失败，请稍后重试。"
        }
        if count != nil, let cached {
            status += " 上次更新于 " + cached.formatted(date: .omitted, time: .shortened)
        }
    }
}
