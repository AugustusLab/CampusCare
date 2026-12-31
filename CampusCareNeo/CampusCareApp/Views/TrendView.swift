import SwiftUI
import Charts

enum TrendType: String, CaseIterable {
    case sleep = "Sleep", study = "Study", water = "Water", steps = "Steps", score = "Score"

    var color: Color {
        switch self {
        case .sleep: .blue
        case .study: .mint
        case .water: .cyan
        case .steps: .orange
        case .score: .pink
        }
    }

    var icon: String {
        switch self {
        case .sleep: "bed.double.fill"
        case .study: "book.fill"
        case .water: "drop.fill"
        case .steps: "figure.walk"
        case .score: "heart.fill"
        }
    }

    func formatted(_ value: Double?) -> String {
        guard let value else { return "—" }
        let number = value.formatted(.number.precision(.fractionLength(0...2)))
        switch self {
        case .sleep, .study: return number + " h"
        case .water: return number + (value == 1 ? " cup" : " cups")
        case .steps: return number + " steps"
        case .score: return number + " pts"
        }
    }

    func value(on date: Date, data: HealthDataModel) -> Double? {
        switch self {
        case .sleep: data.record(on: date)?.sleep
        case .study: data.record(on: date)?.study
        case .water: data.cups(on: date).map(Double.init)
        case .steps: data.stepCount(on: date).map(Double.init)
        case .score: data.record(on: date).map { Double($0.score) }
        }
    }
}

struct TrendView: View {
    @ObservedObject private var data = HealthDataModel.shared
    @State private var metric: TrendType
    @State private var selected: Date?

    init(initial: TrendType = .sleep) {
        _metric = State(initialValue: initial)
    }

    var body: some View {
        let dates = data.week
        let values = dates.compactMap { metric.value(on: $0, data: data) }
        let mean = values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Measure", selection: $metric) {
                    ForEach(TrendType.allCases, id: \.self) { type in Text(type.rawValue).tag(type) }
                }.pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 14) {
                    Text(selected?.formatted(date: .abbreviated, time: .omitted) ?? "Daily average")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text(metric.formatted(selected.map { metric.value(on: $0, data: data) } ?? mean))
                        .font(.title.bold()).monospacedDigit()
                    Chart(dates, id: \.self) { date in
                        let day = date.formatted(.dateTime.weekday(.abbreviated))
                        let value = metric.value(on: date, data: data)
                        BarMark(x: .value("Day", day), y: .value(metric.rawValue, value ?? 0), width: .ratio(0.58))
                            .foregroundStyle(metric.color.opacity(selected == nil || selected == date ? 1 : 0.32))
                            .cornerRadius(5)
                            .accessibilityValue(metric.formatted(value))
                        if value == 0 {
                            PointMark(x: .value("Day", day), y: .value(metric.rawValue, 0))
                                .foregroundStyle(metric.color).symbolSize(18)
                        }
                    }
                    .chartYScale(domain: 0...max(1, (values.max() ?? 0) * 1.1))
                    .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) }
                    .frame(height: 175)
                    .chartXSelection(value: Binding<String?>(
                        get: { selected?.formatted(.dateTime.weekday(.abbreviated)) },
                        set: { label in
                            guard let label else { return }
                            selected = dates.first { $0.formatted(.dateTime.weekday(.abbreviated)) == label }
                        }
                    ))
                    Text(values.isEmpty ? "No entries for this week." : "Based on \(values.count) of 7 days")
                        .font(.footnote).foregroundStyle(.secondary)
                }.journalPanel()
                if let first = values.first, let last = values.last, values.count > 1 {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Highest").foregroundStyle(.secondary).font(.subheadline)
                            Text(metric.formatted(values.max())).font(.headline)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 6) {
                            Text("First to latest").foregroundStyle(.secondary).font(.subheadline)
                            Text((last > first ? "+" : "") + metric.formatted(last - first)).font(.headline)
                        }
                    }.journalPanel()
                }
                Text("Last 7 days").font(.title2.bold())
                VStack(spacing: 0) {
                    ForEach(dates.reversed(), id: \.self) { day in
                        Button {
                            selected = selected == day ? nil : day
                        } label: {
                            HStack {
                                Text(day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                                Spacer()
                                Text(metric.formatted(metric.value(on: day, data: data))).monospacedDigit().fontWeight(.medium)
                            }
                            .foregroundStyle(selected == day ? metric.color : .primary)
                            .frame(minHeight: 48).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if day != dates.first { Divider() }
                    }
                }.journalPanel()
            }.journalPage()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Weekly trends").navigationBarTitleDisplayMode(.inline)
        .onChange(of: metric) { selected = nil }
        .onChange(of: data.today) { selected = nil }
    }
}
