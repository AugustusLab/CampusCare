import SwiftUI
import Charts

struct GoalsEditor: View {
    @ObservedObject var model: HealthDataModel
    @State private var draft: DailyGoals
    @Environment(\.dismiss) private var dismiss

    init(model: HealthDataModel) {
        self.model = model
        _draft = State(initialValue: model.goals)
    }

    var body: some View {
        Form {
            Section("活动") {
                Stepper(value: $draft.steps, in: 500...60000, step: 500) {
                    goal("每日步数", "\(draft.steps.formatted()) 步", "figure.walk", .orange)
                }.accessibilityIdentifier("stepGoal")
                Stepper(value: $draft.exerciseMinutes, in: 5...300, step: 5) {
                    goal("运动时间", "\(draft.exerciseMinutes) 分钟", "flame.fill", .orange)
                }
            }
            Section {
                Stepper(value: $draft.cups, in: 1...24) {
                    goal("每日饮水", "\(draft.cups) 杯", "drop.fill", .cyan)
                }
                Stepper(value: $draft.milliliters, in: 50...1000, step: 25) {
                    goal("每杯容量", "\(draft.milliliters) mL", "waterbottle.fill", .cyan)
                }
            } footer: { Text("每天合计约 \(draft.volume) mL。当天所有手动记录均按此容量估算。") }
            Section {
                Stepper(value: $draft.sleepMinutes, in: 60...960, step: 15) {
                    goal("睡眠时长", "\(draft.sleepHours.formatted()) 小时", "bed.double.fill", .indigo)
                }
            } footer: { Text("保存后从今天生效。Apple Watch 会在连接后更新。华米手表需在两端开启同步。") }
            Button("恢复默认值") { draft = DailyGoals() }
        }
        .navigationTitle("健康目标")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    if model.setGoals(draft) {
                        dismiss()
                    }
                }.accessibilityIdentifier("saveGoals")
            }
        }
    }

    private func goal(_ title: String, _ value: String, _ icon: String, _ tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(tint).frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Text(value).font(.headline).monospacedDigit().contentTransition(.numericText())
            }
        }.padding(.vertical, 4)
    }
}

private enum Vital: String, CaseIterable {
    case pulse = "心率", oxygen = "血氧", sleep = "睡眠", exercise = "运动"
    var unit: String {
        switch self {
        case .pulse: "次/分"
        case .oxygen: "%"
        case .sleep: "小时"
        case .exercise: "分钟"
        }
    }
    var color: Color {
        switch self {
        case .pulse: .pink
        case .oxygen: .cyan
        case .sleep: .indigo
        case .exercise: .orange
        }
    }
    func value(_ day: SensorDay?) -> Double? {
        switch self {
        case .pulse: day?.pulse.map(Double.init)
        case .oxygen: day?.oxygen.map(Double.init)
        case .sleep: day?.sleep.map { Double($0) / 60 }
        case .exercise: day?.exercise.map(Double.init)
        }
    }
}

struct SensorTrends: View {
    @ObservedObject var data: HealthDataModel
    @State private var metric: Vital = .pulse
    @State private var mode = 0
    private var zepp: Bool { mode == 2 }

    private func sample(_ date: Date) -> SensorDay? {
        let day = data.activity[DailyActivity.key(date)]
        if mode == 0 { return data.summary(on: date).sample }
        var plan = WatchPlan()
        plan.rules = [SourceRule(source: zepp ? .zepp : .apple, start: .distantPast, end: nil)]
        return day?.selection(on: date, plan: plan).sample
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("手表趋势", systemImage: "waveform.path.ecg").font(.headline)
                Spacer()
                Picker("来源", selection: $mode) {
                    Text("整合分析").tag(0)
                    Text("Apple Watch").tag(1)
                    Text("华米").tag(2)
                }.labelsHidden().tint(.primary)
            }
            if mode == 0 {
                NavigationLink {
                    WatchSourcesView(model: data)
                } label: {
                    Label("管理主表与指定时段", systemImage: "clock.arrow.circlepath")
                        .font(.subheadline)
                }
            }
            Picker("指标", selection: $metric) {
                ForEach(Vital.allCases.filter { !zepp || $0 != .exercise }, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            let days = data.week.filter { metric.value(sample($0)) != nil }
            if let last = days.last, let sample = sample(last), let value = metric.value(sample) {
                Text("\(value.formatted(.number.precision(.fractionLength(0...2)))) \(metric.unit)")
                    .font(.title2.bold()).monospacedDigit()
                Text("最近采集于 " + sample.captured.formatted(.dateTime.month().day().hour().minute()))
                    .font(.caption).foregroundStyle(.secondary)
                Chart(data.week, id: \.self) { date in
                    if let value = metric.value(self.sample(date)) {
                        BarMark(x: .value("日期", date, unit: .day), y: .value(metric.unit, value))
                            .foregroundStyle(metric.color.gradient).cornerRadius(5)
                    }
                }
                .chartXScale(domain: data.week[0]...Calendar.current.date(byAdding: .day, value: 1, to: data.today)!)
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                .frame(height: 130)
                Text("近 7 天 · 每天最后一次采集的读数，缺失日期留空。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(zepp ? "暂无记录，请在 Profile 中开启华米手表同步。" : "暂无记录。请在首页授权读取 Apple 健康。")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if metric == .sleep { Text("今日目标 \(data.goals.sleepHours.formatted()) 小时").font(.footnote) }
            if metric == .exercise { Text("今日目标 \(data.goals.exerciseMinutes) 分钟").font(.footnote) }
            if mode != 1, let today = sample(data.today) {
                if let stress = today.stress { LabeledContent("压力指数", value: stress.formatted()) }
                if let energy = today.calories { LabeledContent("今日消耗", value: "\(energy) 千卡") }
                if let distance = today.distance { LabeledContent("今日距离", value: "\(distance) m") }
            }
        }.journalPanel()
        .onChange(of: mode) { if zepp && metric == .exercise { metric = .pulse } }
    }
}
