import SwiftUI

struct AnalysisView: View {
    @ObservedObject private var data = HealthDataModel.shared
    @EnvironmentObject private var steps: StepReader

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        NavigationLink { HealthCalendar(model:data) } label: { Label("健康日历",systemImage:"calendar") }
                        Spacer()
                        NavigationLink { StatisticsView(model:data,anchor:data.today) } label: {
                            Label("趋势统计",systemImage:"chart.xyaxis.line")
                        }.accessibilityIdentifier("statistics")
                    }.buttonStyle(.bordered)
                    Text("This week").font(.title2.bold())
                    VStack(alignment: .leading, spacing: 14) {
                        let logged = data.week.filter { data.record(on: $0) != nil }.count
                        Text("\(logged) of 7 days logged").font(.headline)
                        HStack {
                            ForEach(data.week, id: \.self) { day in
                                VStack(spacing: 8) {
                                    let entry = data.record(on: day)
                                    if let entry {
                                        MoodFlower(mood: entry.mood).frame(height: 34)
                                    } else {
                                        Image(systemName: "circle.dashed").font(.title2).foregroundStyle(.tertiary).frame(height: 34)
                                    }
                                    Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption)
                                }.frame(maxWidth: .infinity)
                            }
                        }
                        Divider()
                        NavigationLink(destination: TrendView()) {
                            HStack {
                                Label("Weekly trends", systemImage: "chart.bar.xaxis")
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.bold())
                            }.frame(minHeight: 36)
                        }.accessibilityLabel("Weekly trend")
                    }.journalPanel()
                    SensorTrends(data: data)
                    if let record = data.todayRecord {
                        Text("Today’s check-in").font(.title2.bold())
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 20) {
                                ZStack {
                                    Circle().stroke(Color(.systemFill), lineWidth: 10)
                                    Circle().trim(from: 0, to: CGFloat(record.score) / 100)
                                        .stroke(.pink, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                    Text(record.score.formatted()).font(.largeTitle.bold())
                                }.frame(width: 92, height: 92).padding(6)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("Check-in score").font(.headline)
                                    if let date = data.week.dropLast().last, let previous = data.record(on: date) {
                                        let diff = record.score - previous.score
                                        Text(diff == 0 ? "Same as yesterday" : "\(diff > 0 ? "+" : "")\(diff) vs yesterday")
                                            .foregroundStyle(.secondary)
                                    }
                                    Text("Mood · " + record.mood).font(.subheadline)
                                }
                            }
                            ForEach([TrendType.sleep, .study, .water, .steps], id: \.self) { type in
                                Divider()
                                NavigationLink {
                                    TrendView(initial: type)
                                } label: {
                                    HStack {
                                        Image(systemName: type.icon).frame(width: 24).foregroundStyle(type.color)
                                        Text(type.rawValue)
                                        Spacer()
                                        Text(type.formatted(type.value(on: data.today, data: data))).fontWeight(.medium)
                                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                                    }.frame(minHeight: 32).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }.journalPanel()
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Daily insights").font(.headline)
                            Text(summary).foregroundStyle(.secondary)
                            Text("The score uses sleep, study, water, steps and mood. Missing steps earn no points.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }.journalPanel()
                    } else {
                        Text("Save a check-in to see today’s score and compare it with yesterday.")
                            .foregroundStyle(.secondary).journalPanel()
                    }
                }.journalPage()
            }
            .navigationTitle("Analysis").background(Color(.systemGroupedBackground))
            .refreshable { await steps.refresh() }
        }
    }

    private var summary: String {
        var notes = [String]()
        if let steps = data.stepCount(on: data.today) {
            notes.append(steps >= data.goals.steps ? "You reached your step goal." : "\((data.goals.steps - steps).formatted()) steps to your walking goal.")
        }
        notes.append(data.water >= data.goals.cups ? "You reached your water goal." : "\(data.goals.cups - data.water) more cups to reach your water goal.")
        if let record = data.todayRecord {
            if record.sleep < data.goals.sleepHours { notes.append("Plan a little more time to wind down tonight.") }
            if record.study > 6 { notes.append("Take a break between study sessions.") }
            if record.mood == "Exhausted" || record.mood == "Tired" {
                notes.append("Consider a quieter activity before your next task.")
            }
        }
        return notes.joined(separator: " ")
    }
}
