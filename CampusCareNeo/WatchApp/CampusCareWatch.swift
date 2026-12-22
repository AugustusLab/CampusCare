import SwiftUI

@main
struct CampusCareWatch: App {
    @StateObject private var steps = StepReader()
    @StateObject private var water = WaterConnection.shared
    @ObservedObject private var archive = WatchArchive.shared
    @State private var selected: HealthGroup?
    @Environment(\.scenePhase) private var phase

    private var mergedSteps: Int? { water.useSelection ? water.phoneSteps : steps.count ?? water.phoneSteps }

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 10) {
                        WatchSummary(steps: mergedSteps,
                                     cups: water.cups, pulse: steps.readings["pulse"], goals: water.goals,
                                     addCup: { water.logCup() }, open: { selected = $0 })
                        NavigationLink { WristCalendar() } label: { Label("健康日历",systemImage:"calendar") }
                        NavigationLink { WristBackup() } label: { Label("备份管理",systemImage:"externaldrive") }
                        if let error = archive.error { Text(error).foregroundStyle(.red) }
                        if !water.status.isEmpty { Text(water.status).font(.caption2).foregroundStyle(.secondary) }
                        if steps.lastRefresh == nil || steps.readings.isEmpty { refreshButton }
                        NavigationLink {
                            List {
                                LabeledContent("步数", value: water.goals.steps.formatted())
                                LabeledContent("饮水", value: "\(water.goals.cups) 杯")
                                LabeledContent("每杯", value: "\(water.goals.milliliters) mL")
                                LabeledContent("睡眠", value: "\(water.goals.sleepHours.formatted()) 小时")
                                LabeledContent("运动", value: "\(water.goals.exerciseMinutes) 分钟")
                                Text("在手机 Profile 的健康目标中调整").font(.caption2).foregroundStyle(.secondary)
                            }.navigationTitle("健康目标")
                        } label: { Label("健康目标", systemImage: "target") }
                        ForEach([HealthGroup.sleep, .gait, .surroundings, .water], id: \.self) { group in
                            NavigationLink {
                                HealthDetails(reader: steps, group: group, mergedSteps: mergedSteps)
                            } label: {
                                Label(group == .water ? "健康饮水量" : group.rawValue, systemImage: group.icon)
                                    .foregroundStyle(group.color).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        if steps.lastRefresh != nil && !steps.readings.isEmpty { refreshButton }
                        Text(steps.status).font(.caption2).foregroundStyle(.secondary)
                    }
                }.navigationTitle("今日")
                .navigationDestination(item: $selected) { group in
                    HealthDetails(reader: steps, group: group, mergedSteps: mergedSteps)
                }
            }
            .sheet(isPresented:$archive.prompt) { WristBackup() }
            .onAppear { water.start() }
            .onChange(of:steps.lastRefresh) { archive.capture(steps) }
            .task(id: phase) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    water.retryPending()
                    await steps.refresh()
                    try? await Task.sleep(for: .seconds(60))
                }
            }
        }
    }

    private var refreshButton: some View {
        Button(steps.busy ? "更新中…" : "授权与刷新") {
            Task { await steps.refresh(requestAccess: true) }
        }.disabled(steps.busy)
    }
}
