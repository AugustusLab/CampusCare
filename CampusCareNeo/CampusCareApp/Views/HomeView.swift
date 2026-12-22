import SwiftUI

struct HomeView: View {
    @ObservedObject private var data = HealthDataModel.shared
    @EnvironmentObject private var steps: StepReader
    @State private var selection: Date?
    let openCheckin: () -> Void
    private var date: Date { selection ?? data.today }
    private var isToday: Bool { date == data.today }
    private var record: HealthRecord? { data.record(on: date) }
    private var water: Int? { data.cups(on: date) }
    private var goals: DailyGoals { data.goals(on: date) }
    private var count: Int? { data.stepCount(on: date) }

    private func chosenReading(_ metric: HealthMeasure) -> HealthReading? {
        let summary = data.summary(on: date)
        if summary.label == "Apple 健康" { return steps.readings[metric.id] }
        guard let reading = summary.sample,
              let value = metric.id == "pulse" ? reading.pulse : reading.oxygen else { return nil }
        return HealthReading(value: Double(value), date: reading.captured, source: summary.label)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(isToday ? "Today" : date.formatted(.dateTime.weekday(.wide)))
                            .font(.largeTitle.bold())
                        Spacer()
                        NavigationLink { HealthCalendar(model:data,date:date) } label: {
                            Image(systemName:"calendar").font(.title2).frame(width:44,height:44)
                        }.accessibilityLabel("健康日历").accessibilityIdentifier("calendarHome")
                        Text(date.formatted(.dateTime.month(.wide).day()))
                            .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    }
                    weekStrip
                    if isToday {
                        Button(action: openCheckin) {
                            moodRow
                        }.buttonStyle(.plain).accessibilityIdentifier("openDailyCheckin")
                    } else {
                        moodRow
                    }
                    HStack {
                        Text("Activity").font(.title2.bold())
                        Spacer()
                        NavigationLink("Weekly trends") { TrendView(initial: .water) }
                            .font(.subheadline.weight(.medium))
                    }.padding(.top, 6)
                    waterPanel
                    stepsPanel
                    if isToday {
                        NavigationLink { GoalsEditor(model: data) } label: {
                            Label("调整健康目标", systemImage: "target").font(.subheadline.bold())
                        }.accessibilityIdentifier("homeGoals")
                    }
                    if isToday {
                        NavigationLink {
                            HealthDetails(reader: steps, mergedSteps: count)
                        } label: {
                            VStack(alignment: .leading, spacing: 14) {
                                HStack {
                                    Label("健康数据", systemImage: "waveform.path.ecg").foregroundStyle(.pink)
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                }.font(.headline)
                                HStack(alignment: .top, spacing: 14) {
                                    ForEach(HealthMeasure.all.filter { ["pulse", "oxygen"].contains($0.id) }) { metric in
                                        MeasureRow(metric: metric, reading: chosenReading(metric))
                                    }
                                }
                                Text("查看 Apple 健康原始记录").font(.footnote).foregroundStyle(.secondary)
                            }.journalPanel()
                        }.buttonStyle(.plain).accessibilityIdentifier("openHealthData")
                    }
                    if let record {
                        VStack(spacing: 14) {
                            detail(.sleep, value: record.sleep)
                            Divider()
                            detail(.study, value: record.study)
                            Divider()
                            detail(.score, value: Double(record.score))
                        }.journalPanel()
                    }
                }.journalPage()
            }
            .background(Color(.systemGroupedBackground))
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await steps.refresh() }
            .onAppear { data.refreshToday() }
            .onChange(of: data.todayRecord?.date) { selection = nil }
            .onChange(of: data.today) { selection = nil }
        }
    }

    private var weekStrip: some View {
        HStack(spacing: 0) {
            ForEach(data.week, id: \.self) { day in
                let selected = day == date
                let logged = data.record(on: day) != nil
                Button {
                    selection = day
                } label: {
                    VStack(spacing: 7) {
                        Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption.weight(.medium))
                        Text(day.formatted(.dateTime.day())).font(.headline.monospacedDigit())
                        Circle().fill(logged ? (selected ? Color.white : .pink) : .clear).frame(width: 4, height: 4)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .foregroundStyle(selected ? Color.white : .primary)
                    .background(selected ? Color(red: 0.82, green: 0.09, blue: 0.31) : .clear, in: Capsule())
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                .accessibilityValue(logged ? "Checked in" : "No check-in")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.bottom, 4)
    }

    private var moodRow: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 9) {
                Text("Daily check-in").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Text(record?.mood ?? (isToday ? "How are you feeling?" : "No check-in"))
                    .font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                if isToday {
                    Label(record == nil ? "Check in" : "Edit entry", systemImage: "plus.circle.fill")
                        .font(.subheadline.bold()).foregroundStyle(.pink)
                }
            }
            Spacer(minLength: 0)
            if isToday || record != nil {
                MoodFlower(mood: record?.mood).frame(width: 104, height: 104)
            }
        }.journalPanel()
    }

    private var waterPanel: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                NavigationLink {
                    TrendView(initial: .water)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Water", systemImage: "drop.fill").font(.headline).foregroundStyle(.cyan)
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(water?.formatted() ?? (isToday ? "0" : "—")).font(.title.bold())
                                .monospacedDigit().contentTransition(.numericText())
                            Text("of \(goals.cups) cups").foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if isToday {
                    HStack(spacing: 10) {
                        Button { data.adjustWater(by: -1) } label: {
                            Image(systemName: "minus").frame(width: 44, height: 44).background(Color(.tertiarySystemFill), in: Circle())
                        }.disabled(data.water == 0).accessibilityLabel("Remove one cup")
                        Button { data.adjustWater(by: 1) } label: {
                            Image(systemName: "plus").frame(width: 44, height: 44)
                                .foregroundStyle(.white).background(Color(red: 0, green: 0.49, blue: 0.67), in: Circle())
                        }.accessibilityLabel("Add one cup")
                    }.font(.headline).buttonStyle(.plain)
                }
            }
            WaterMarks(cups: water ?? 0, target: goals.cups)
            if water != nil || isToday {
                Text("约 \((water ?? 0) * goals.milliliters) / \(goals.volume) mL · 每杯 \(goals.milliliters) mL")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.journalPanel()
    }

    private var stepsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                NavigationLink {
                    TrendView(initial: .steps)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Label("Steps", systemImage: "figure.walk").font(.headline).foregroundStyle(.orange)
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(count?.formatted() ?? "—").font(.title.bold()).monospacedDigit()
                            Text("of \(goals.steps.formatted())").foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if isToday {
                    Button {
                        Task { await steps.refresh(requestAccess: true) }
                    } label: {
                        if steps.busy { ProgressView() }
                        else { Label(count == nil ? "Connect" : "Refresh", systemImage: count == nil ? "heart.fill" : "arrow.clockwise") }
                    }.buttonStyle(.bordered).font(.subheadline.weight(.semibold)).disabled(steps.busy)
                }
            }
            if let count { ProgressView(value: Double(min(count, goals.steps)), total: Double(goals.steps)).tint(.orange) }
            let summary = data.summary(on: date)
            if summary.label != "Apple 健康" || data.plan.both {
                NavigationLink {
                    WatchSourcesView(model: data)
                } label: {
                    Label(summary.label + (summary.incomplete ? " · 部分时段缺少记录" : " · 管理来源"), systemImage: "applewatch")
                        .font(.footnote)
                }
            } else if isToday { Text(steps.status).font(.footnote).foregroundStyle(.secondary) }
        }.journalPanel()
    }

    private func detail(_ type: TrendType, value: Double) -> some View {
        NavigationLink {
            TrendView(initial: type)
        } label: {
            HStack {
                Image(systemName: type.icon).foregroundStyle(type.color).frame(width: 24)
                Text(type.rawValue)
                Spacer()
                Text(type.formatted(value)).fontWeight(.semibold)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
            }.frame(minHeight: 32).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
