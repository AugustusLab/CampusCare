import SwiftUI
import Combine
import UserNotifications

enum SourcePrompt: String, Identifiable {
    case choose, stale, settings
    var id: String { rawValue }
}

struct SourcePrompts: ViewModifier {
    @ObservedObject var model: HealthDataModel
    @Environment(\.scenePhase) private var phase
    @State private var prompt: SourcePrompt?
    @State private var dismissed: SourcePrompt?

    private func check() {
        guard phase == .active, prompt == nil else { return }
        if model.plan.both && model.plan.primary == nil && dismissed != .choose { prompt = .choose }
        else if model.plan.needsSwitch(at: Date()) && dismissed != .stale { prompt = .stale }
    }

    func body(content: Content) -> some View {
        content
            .onAppear { check() }
            .onChange(of: model.plan) { check() }
            .onChange(of: phase) { if phase == .active { dismissed = nil; check() } }
            .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in check() }
            .sheet(item: $prompt, onDismiss: { dismissed = model.plan.primary == nil ? .choose : (model.plan.needsSwitch(at: Date()) ? .stale : nil) }) { reason in
                NavigationStack {
                    WatchSourcesView(model: model, reason: reason)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("稍后") {
                                    if reason == .stale { model.snooze() }
                                    prompt = nil
                                }
                            }
                        }
                }
            }
    }
}

struct WatchSourcesView: View {
    @ObservedObject var model: HealthDataModel
    var reason: SourcePrompt = .settings
    @Environment(\.dismiss) private var dismiss
    @State private var switching: WatchSource?
    @State private var correction = false
    @AppStorage("watchAlerts") private var alerts = false
    @State private var denied = false

    private func choose(_ source: WatchSource) {
        if model.plan.primary == nil {
            if model.select(source, start: Calendar.current.startOfDay(for: Date())), reason != .settings { dismiss() }
        } else { switching = source }
    }

    var body: some View {
        List {
            if let main = model.plan.primary, model.plan.needsSwitch(at: Date()) {
                Section {
                    Text("\(main.title) 已超过 \(model.plan.reminderHours) 小时没有新记录。是否改用 \(main.other.title)？")
                    Button("更换主表") { switching = main.other }
                    Button("暂不更换，明天再提醒") {
                        model.snooze()
                        if reason != .settings { dismiss() }
                    }
                }
            }
            Section {
                ForEach(WatchSource.allCases) { source in
                    Button {
                        choose(source)
                    } label: {
                        HStack {
                            Image(systemName: "applewatch").font(.title2).foregroundStyle(source == .apple ? Color.pink : .teal)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(source.title).font(.headline)
                                if let time = model.plan.last(source) {
                                    Text("最近记录 " + time.formatted(.dateTime.month().day().hour().minute()))
                                        .font(.caption).foregroundStyle(.secondary)
                                } else {
                                    Text("暂无手表记录").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if model.plan.primary == source {
                                Label("主表", systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(.pink)
                            }
                        }.padding(.vertical, 4)
                    }.buttonStyle(.plain).disabled(model.plan.primary == source)
                    .accessibilityIdentifier("primary-" + source.rawValue)
                }
            } header: {
                Text(model.plan.primary == nil ? "以哪块手表的数据为准？" : "主表")
            } footer: {
                Text("首次选择从今天零点生效。其他手表继续记录。步数和手表趋势按来源整合，手动饮水与打卡独立保存。")
            }
            Section("今日分析") {
                let summary = model.summary(on: model.today)
                LabeledContent(summary.label, value: (summary.sample?.steps?.formatted() ?? "—") + " 步")
                if summary.incomplete { Text("部分时段缺少读数，仅统计能确认的步数。").font(.footnote).foregroundStyle(.secondary) }
                Button { correction = true } label: {
                    Label("指定时段使用另一块表", systemImage: "calendar.badge.clock")
                }.disabled(model.plan.primary == nil).accessibilityIdentifier("addSourceRange")
            }
            if !model.plan.rules.isEmpty {
                Section("来源记录 · 后添加的指定时段优先") {
                    ForEach(model.plan.rules.reversed()) { rule in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(rule.source.title + (rule.end == nil ? " · 主表" : " · 指定时段")).font(.headline)
                            Text(rule.start.formatted() + " 起" + (rule.end.map { " 至 " + $0.formatted() } ?? ""))
                                .font(.caption).foregroundStyle(.secondary)
                            if rule.end != nil {
                                Button("撤销此时段") { model.updatePlan { $0.rules.removeAll { $0.id == rule.id } } }
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
            Section {
                Picker("无新记录时长", selection: Binding(get: { model.plan.reminderHours },
                    set: { value in model.updatePlan { $0.reminderHours = value } })) {
                    Text("关闭").tag(0)
                    ForEach([6,12,24,48,72], id: \.self) { Text("\($0) 小时").tag($0) }
                }
                Toggle("仅在另一块表有新记录时提醒", isOn: Binding(
                    get: { model.plan.requireRecentAlternative ?? true },
                    set: { value in model.updatePlan { $0.requireRecentAlternative = value } }))
                Toggle("发送主表提醒通知", isOn: $alerts)
                    .onChange(of: alerts) {
                        Task {
                            if alerts {
                                let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert,.sound])) == true
                                denied = !allowed
                                if !allowed { alerts = false }
                            }
                            WatchReminder.update(model.plan)
                        }
                    }
                if denied { Text("通知权限未开启，仍会在应用内提醒。").font(.caption) }
            } header: { Text("换表提醒") } footer: {
                Text("关闭第一项后，两块表都没有更新时也会提醒。不会自动更换。零步也算有效记录。")
            }
        }
        .navigationTitle("手表与数据来源")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $switching) { source in
            NavigationStack {
                SourcePeriod(model: model, source: source, temporary: false) {
                    switching = nil
                    if reason != .settings { dismiss() }
                }
            }
        }
        .sheet(isPresented: $correction) {
            NavigationStack {
                SourcePeriod(model: model, source: model.plan.primary?.other ?? .zepp, temporary: true) {
                    correction = false
                }
            }
        }
    }
}

private struct SourcePeriod: View {
    @ObservedObject var model: HealthDataModel
    @State var source: WatchSource
    let temporary: Bool
    let done: () -> Void
    @State private var start = Calendar.current.startOfDay(for: Date())
    @State private var end = Date()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let available = model.activity.values.flatMap { $0.points(source) }.filter {
            $0.captured >= start && (!temporary || $0.captured < end)
        }
        Form {
            Section {
                if temporary {
                    Picker("数据来源", selection: $source) {
                        ForEach(WatchSource.allCases) { Text($0.title).tag($0) }
                    }
                } else {
                    Text("从何时开始使用 \(source.title) 的记录？").font(.headline)
                    Button("跳过，从现在开始") {
                        if model.select(source, start: Date()) { done() }
                    }.accessibilityIdentifier("switchFromNow")
                }
                DatePicker("开始", selection: $start, in: ...Date())
                if temporary { DatePicker("结束", selection: $end, in: ...Date()) }
            } footer: {
                Text("仅改变分析来源，原始记录不会被删除。起点计入，终点不计入。没有分时数据的区间可能显示缺口。")
            }
            Section {
                Text("已找到 \(available.count) 条记录").foregroundStyle(.secondary)
                Button(temporary ? "应用到指定时段" : "从所选时间更换主表") {
                    if model.select(source, start: start, end: temporary ? end : nil) { done() }
                }.disabled(temporary && (end <= start || available.isEmpty))
            }
        }
        .navigationTitle(temporary ? "指定数据来源" : "更换主表")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
    }
}
