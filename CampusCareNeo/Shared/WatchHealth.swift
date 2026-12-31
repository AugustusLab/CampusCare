import Foundation
import HealthKit
import SwiftUI

enum HealthGroup: String, CaseIterable {
    case heart = "心脏与呼吸"
    case movement = "今日活动"
    case sleep = "睡眠与体温"
    case gait = "步态与运动"
    case surroundings = "环境与日照"
    case water = "饮水"

    var color: Color {
        switch self {
        case .heart: .pink
        case .movement: .orange
        case .sleep: .purple
        case .gait: .mint
        case .surroundings: .yellow
        case .water: .cyan
        }
    }

    var icon: String {
        switch self {
        case .heart: "heart.fill"
        case .movement: "flame.fill"
        case .sleep: "moon.stars.fill"
        case .gait: "figure.walk"
        case .surroundings: "sun.max.fill"
        case .water: "drop.fill"
        }
    }
}

struct HealthReading {
    let value: Double
    let date: Date
    let source: String

    static func coveredTime(_ ranges: [DateInterval], in window: DateInterval) -> TimeInterval {
        var end = window.start
        var seconds: TimeInterval = 0
        for range in ranges.sorted(by: { $0.start < $1.start }) {
            let upper = min(range.end, window.end)
            seconds += max(0, upper.timeIntervalSince(max(end, range.start)))
            end = max(end, upper)
        }
        return seconds
    }
}

struct HealthMeasure: Identifiable {
    let id: String
    let name: String
    let unit: String
    let group: HealthGroup
    let type: HKQuantityType?
    let scale: HKUnit
    let cumulative: Bool
    let digits: Int

    init(_ id: String, _ name: String, _ unit: String, _ group: HealthGroup,
         _ identifier: HKQuantityTypeIdentifier? = nil, _ scale: HKUnit = .count(),
         sum: Bool = false, digits: Int = 0) {
        self.id = id
        self.name = name
        self.unit = unit
        self.group = group
        self.type = identifier.flatMap { HKObjectType.quantityType(forIdentifier: $0) }
        self.scale = scale
        self.cumulative = sum
        self.digits = digits
    }

    func format(_ reading: HealthReading?) -> String {
        guard let value = reading?.value else { return "—" }
        if unit == "时分" {
            let minutes = Int(value.rounded())
            return "\(minutes / 60)时\(minutes % 60)分"
        }
        return value.formatted(.number.precision(.fractionLength(0...digits)))
    }

    static let all: [Self] = {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let speed = HKUnit.meter().unitDivided(by: .second())
        let km = HKUnit.meterUnit(with: .kilo)
        let ms = HKUnit.secondUnit(with: .milli)
        var metrics = [
            Self("pulse", "心率", "次/分", .heart, .heartRate, bpm),
            Self("rest", "静息心率", "次/分", .heart, .restingHeartRate, bpm),
            Self("walkHR", "步行平均心率", "次/分", .heart, .walkingHeartRateAverage, bpm),
            Self("hrv", "心率变异性", "ms", .heart, .heartRateVariabilitySDNN, ms),
            Self("oxygen", "血氧饱和度", "%", .heart, .oxygenSaturation, .percent(), digits: 1),
            Self("resp", "呼吸频率", "次/分", .heart, .respiratoryRate, bpm, digits: 1),
            Self("recovery", "运动后心率恢复", "次/分", .heart, .heartRateRecoveryOneMinute, bpm),
            Self("fitness", "最大摄氧量", "mL/kg/min", .heart, .vo2Max,
                 .literUnit(with: .milli).unitDivided(by: .gramUnit(with: .kilo)).unitDivided(by: .minute()), digits: 1),
            Self("afib", "房颤负荷", "%", .heart, .atrialFibrillationBurden, .percent(), digits: 1),
            Self("moveTime", "活动时间", "分钟", .movement, .appleMoveTime, .minute(), sum: true),
            Self("pushes", "轮椅推动", "次", .movement, .pushCount, .count(), sum: true),
            Self("wheelchair", "轮椅距离", "km", .movement, .distanceWheelchair, km, sum: true, digits: 2),
            Self("energy", "活动能量", "千卡", .movement, .activeEnergyBurned, .kilocalorie(), sum: true),
            Self("basal", "静息能量", "千卡", .movement, .basalEnergyBurned, .kilocalorie(), sum: true),
            Self("distance", "步行与跑步", "km", .movement, .distanceWalkingRunning, km, sum: true, digits: 2),
            Self("exercise", "锻炼", "分钟", .movement, .appleExerciseTime, .minute(), sum: true),
            Self("stand", "站立时长", "分钟", .movement, .appleStandTime, .minute(), sum: true),
            Self("flights", "已爬楼层", "层", .movement, .flightsClimbed, .count(), sum: true),
            Self("cycle", "骑行", "km", .movement, .distanceCycling, km, sum: true, digits: 2),
            Self("swim", "游泳", "m", .movement, .distanceSwimming, .meter(), sum: true),
            Self("strokes", "划水次数", "次", .movement, .swimmingStrokeCount, .count(), sum: true),
            Self("sleep", "睡眠合计", "时分", .sleep),
            Self("deep", "深度睡眠", "时分", .sleep),
            Self("core", "核心睡眠", "时分", .sleep),
            Self("rem", "快速眼动", "时分", .sleep),
            Self("wrist", "睡眠腕温", "℃", .sleep, .appleSleepingWristTemperature, .degreeCelsius(), digits: 2),
            Self("walkSpeed", "步行速度", "m/s", .gait, .walkingSpeed, speed, digits: 2),
            Self("stride", "步长", "cm", .gait, .walkingStepLength, .meterUnit(with: .centi), digits: 1),
            Self("asymmetry", "步行不对称性", "%", .gait, .walkingAsymmetryPercentage, .percent(), digits: 1),
            Self("support", "双脚支撑时间", "%", .gait, .walkingDoubleSupportPercentage, .percent(), digits: 1),
            Self("up", "上楼速度", "m/s", .gait, .stairAscentSpeed, speed, digits: 2),
            Self("down", "下楼速度", "m/s", .gait, .stairDescentSpeed, speed, digits: 2),
            Self("run", "跑步速度", "m/s", .gait, .runningSpeed, speed, digits: 2),
            Self("power", "跑步功率", "W", .gait, .runningPower, .watt()),
            Self("contact", "触地时间", "ms", .gait, .runningGroundContactTime, ms),
            Self("vertical", "垂直振幅", "cm", .gait, .runningVerticalOscillation, .meterUnit(with: .centi), digits: 1),
            Self("runStride", "跑步步幅", "m", .gait, .runningStrideLength, .meter(), digits: 2),
            Self("walkTest", "六分钟步行距离", "m", .gait, .sixMinuteWalkTestDistance, .meter()),
            Self("cyclingSpeed", "骑行速度", "m/s", .gait, .cyclingSpeed, speed, digits: 1),
            Self("cyclingPower", "骑行功率", "W", .gait, .cyclingPower, .watt()),
            Self("cadence", "骑行踏频", "转/分", .gait, .cyclingCadence, bpm),
            Self("sun", "今日户外日照", "分钟", .surroundings, .timeInDaylight, .minute(), sum: true),
            Self("noise", "环境声级", "dBA", .surroundings, .environmentalAudioExposure, .decibelAWeightedSoundPressureLevel(), digits: 1),
            Self("depth", "水下深度", "m", .surroundings, .underwaterDepth, .meter(), digits: 1),
            Self("waterTemp", "水温", "℃", .surroundings, .waterTemperature, .degreeCelsius(), digits: 1),
            Self("water", "健康记录饮水量", "mL", .water, .dietaryWater, .literUnit(with: .milli), sum: true)
        ]
        if #available(iOS 18, watchOS 11, *) {
            metrics.append(Self("disturbances", "睡眠呼吸干扰", "次", .sleep, .appleSleepingBreathingDisturbances, .count(), digits: 1))
        }
        return metrics
    }()

    static var readTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>(all.compactMap { $0.type })
        types.insert(HKCategoryType(.sleepAnalysis))
        types.insert(HKQuantityType(.stepCount))
        return types
    }

    static func fetch(store: HKHealthStore, now: Date) async throws -> [String: HealthReading] {
        let start = Calendar.current.startOfDay(for: now)
        let daily = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        let recent = HKQuery.predicateForSamples(withStart: now.addingTimeInterval(-86400 * 7), end: now)
        var values: [String: HealthReading] = [:]
        for metric in all {
            try Task.checkCancellation()
            guard let type = metric.type else { continue }
            if metric.cumulative {
                let query = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: type, predicate: daily), options: .cumulativeSum)
                if let sum = try? await query.result(for: store)?.sumQuantity() {
                    values[metric.id] = HealthReading(value: sum.doubleValue(for: metric.scale), date: now, source: "今日合计")
                }
            } else {
                let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: recent)],
                                                    sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
                if let sample = try? await query.result(for: store).first {
                    let factor = metric.unit == "%" ? 100.0 : 1.0
                    values[metric.id] = HealthReading(value: sample.quantity.doubleValue(for: metric.scale) * factor,
                                                     date: sample.endDate, source: sample.sourceRevision.source.name)
                }
            }
        }
        let window = DateInterval(start: now.addingTimeInterval(-86400), end: now)
        let range = HKQuery.predicateForSamples(withStart: window.start, end: now)
        let sleep = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: range)],
                                            sortDescriptors: [])
        let samples = (try? await sleep.result(for: store)) ?? []
        let stages: [String: [HKCategoryValueSleepAnalysis]] = [
            "sleep": [.asleepUnspecified, .asleepCore, .asleepDeep, .asleepREM],
            "deep": [.asleepDeep], "core": [.asleepCore], "rem": [.asleepREM]
        ]
        for (id, allowed) in stages {
            let ranges = samples.filter { sample in allowed.contains { $0.rawValue == sample.value } }
                .map { DateInterval(start: $0.startDate, end: $0.endDate) }
            let seconds = HealthReading.coveredTime(ranges, in: window)
            if seconds > 0 { values[id] = HealthReading(value: seconds / 60, date: now, source: "近 24 小时") }
        }
        return values
    }
}

struct MeasureRow: View {
    let metric: HealthMeasure
    let reading: HealthReading?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(metric.name).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(metric.format(reading)).font(.system(.title3, design: .rounded).bold()).monospacedDigit()
                if reading != nil && metric.unit != "时分" {
                    Text(metric.unit).font(.caption2).foregroundStyle(.secondary)
                }
            }
            if let reading {
                Text(reading.source + " · " + reading.date.formatted(.dateTime.month().day().hour().minute()))
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct HealthDetails: View {
    @ObservedObject var reader: StepReader
    var group: HealthGroup? = nil
    var mergedSteps: Int? = nil

    var body: some View {
        List {
            Button {
                Task { await reader.refresh(requestAccess: true) }
            } label: {
                Label(reader.busy ? "更新中…" : "授权与刷新", systemImage: "arrow.clockwise")
            }.disabled(reader.busy)
            .accessibilityIdentifier("refreshHealth")
            if reader.lastRefresh == nil && !reader.busy {
                Text(reader.status).font(.footnote).foregroundStyle(.secondary)
            }
            Text("显示最近 7 天内的最新读数、今日累计值和近 24 小时睡眠。横线表示暂无可读记录。")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(HealthGroup.allCases.filter { group == nil || $0 == group }, id: \.self) { section in
                Section {
                    if section == .movement {
                        LabeledContent("今日步数", value: (mergedSteps ?? reader.count)?.formatted() ?? "—")
                    }
                    if section == .water {
                        Text("这里显示 Apple 健康中的饮水量。手动记录的杯数单独统计。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(HealthMeasure.all.filter { $0.group == section }.sorted {
                        reader.readings[$0.id] != nil && reader.readings[$1.id] == nil
                    }) { metric in
                        MeasureRow(metric: metric, reading: reader.readings[metric.id])
                    }
                } header: {
                    Label(section.rawValue, systemImage: section.icon).foregroundStyle(section.color)
                }
            }
        }.navigationTitle(group?.rawValue ?? "健康数据")
    }
}
