import SwiftUI
import Charts

struct HealthCalendar: View {
    @ObservedObject var model: HealthDataModel
    @State private var selected: Date
    @State private var detail: Date?
    @State private var status: BookDay?
    @State private var week = false
    @State private var metric: DayMetric?
    init(model: HealthDataModel, date: Date = Date(), metric: DayMetric? = nil) {
        self.model = model
        _selected = State(initialValue:DayWindow.calendar.startOfDay(for:date))
        _metric = State(initialValue:metric)
    }
    var body: some View {
        let days = model.book(DayWindow.grid(selected,week:week).compactMap{$0})
        let available = days.filter { !$0.empty && $0.date <= Date() }
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                CalendarBoard(wrist:false,selected:$selected,week:$week,filter:$metric,days:days,
                              open:{ detail = $0 },inspect:{ status = $0 }).journalPanel()
                HStack {
                    VStack(alignment:.leading,spacing:6) {
                        Text(week ? "本周概览":"月度概览").font(.headline)
                        Text("\(available.count) 天有记录 · \(available.filter(\.complete).count) 天四项目标达标")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let item = days.first(where:{$0.date == selected}) { ActivityRings(day:item).frame(width:54) }
                }.journalPanel()
                NavigationLink { StatisticsView(model:model,anchor:selected) } label: {
                    Label("查看趋势与月度对比",systemImage:"chart.xyaxis.line").frame(maxWidth:.infinity,minHeight:36)
                }.buttonStyle(.bordered)
            }.padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("健康日历").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible,for:.navigationBar)
        .navigationDestination(item:$detail) { date in DayPage(model:model,date:date) }
        .alert("手表备份",isPresented:Binding(get:{status != nil},set:{if !$0 { status = nil }})) {
            Button("完成") { status = nil }
        } message: { Text(status?.backup ?? "") }
        .sensoryFeedback(.impact,trigger:status?.date)
    }
}

struct DayPage: View {
    @ObservedObject var model: HealthDataModel
    let date: Date
    @State private var editing = false
    @State private var pulseTime: Date?
    @State private var sleepTime: Date?
    @ViewBuilder private func charts(_ day: BookDay) -> some View {
        if day.pulse.count > 1 {
            Section("心率 · 采样快照") {
                Chart(day.pulse.keys.sorted(),id:\.self) { t in
                    LineMark(x:.value("时间",t),y:.value("心率",day.pulse[t]!)).interpolationMethod(.monotone)
                        .foregroundStyle(.red).symbol(.circle)
                    if let pulseTime { RuleMark(x:.value("选中",pulseTime)).foregroundStyle(.secondary) }
                }.frame(height:145).chartXSelection(value:$pulseTime)
                if let pulseTime, let t = day.pulse.keys.min(by:{abs($0.timeIntervalSince(pulseTime)) < abs($1.timeIntervalSince(pulseTime))}) {
                    Text("\(t.formatted(date:.omitted,time:.shortened)) · \(Int(day.pulse[t]!)) 次/分")
                }
            }
        }
        if !day.stages.isEmpty {
            Section("睡眠阶段") {
                Chart(day.stages.indices,id:\.self) { i in
                    let s = day.stages[i]
                    RectangleMark(xStart:.value("开始",s.start),xEnd:.value("结束",s.end),y:.value("阶段",s.stage))
                        .foregroundStyle(by:.value("阶段",s.stage)).cornerRadius(3)
                }.chartLegend(.hidden).frame(height:144).chartXSelection(value:$sleepTime)
                if let sleepTime, let span = day.stages.first(where:{$0.start<=sleepTime && $0.end>=sleepTime}) {
                    Text("\(span.stage) · \(span.start.formatted(date:.omitted,time:.shortened)) – \(span.end.formatted(date:.omitted,time:.shortened))")
                }
            }
        }
    }
    var body: some View {
        let item = model.book([date])[0]
        List {
            Section {
                if let score = item.score { LabeledContent("打卡评分",value:"\(score) / 100").font(.headline) }
                DailyProgress(day:item,wrist:false).padding(.vertical,8)
            } header: { Text(date.formatted(date:.complete,time:.omitted)) }
              footer: { Text("饮水按当天每杯 \(item.goals.milliliters) mL 估算。心率为采样快照。") }
            charts(item)
            Section("身体指标") {
                ForEach(HealthMeasure.all.filter { item.values[$0.id] != nil && !["pulse","sleep","exercise","steps"].contains($0.id) }) { metric in
                    let value = item.values[metric.id]!
                    LabeledContent(metric.name,value:metric.format(HealthReading(value:value,date:date,source:item.origin))+" "+metric.unit)
                }
                ForEach(["standHours","surface","pai","sleepQuality","burning","vo2","trainingLoad"],id:\.self) { key in
                    let labels = ["standHours":"站立活动小时数","surface":"体表温度 · ℃","pai":"今日 PAI","sleepQuality":"睡眠评分","burning":"燃脂分钟数","vo2":"最大摄氧量","trainingLoad":"训练负荷"]
                    if let n = item.values[key] { LabeledContent(labels[key] ?? key,value:n.formatted()) }
                }
                if item.pulseCount > 0 {
                    LabeledContent("实测心率均值 · \(item.pulseCount) 个样本",value:"\(Int((item.pulseTotal/Double(item.pulseCount)).rounded())) 次/分")
                }
                if let stress = item.values["stress"] { LabeledContent("压力指数",value:Int(stress).formatted()) }
                if item.values.isEmpty { Text("没有可用的传感器记录").foregroundStyle(.secondary) }
            }
            Section("每日打卡") {
                if let study = item.study { LabeledContent("学习",value:"\(study.formatted()) 小时") }
                if let mood = item.mood { LabeledContent("心情",value:mood) }
                if !item.note.isEmpty { Text(item.note) }
                if item.score == nil && item.note.isEmpty { Text("尚未打卡").foregroundStyle(.secondary) }
                Button("修订饮水、睡眠与备注") { editing = true }.accessibilityIdentifier("editDay")
            }
            Section("来源与备份") {
                if !item.origin.isEmpty { Text(item.origin) }
                if let time = item.time { Text("最近记录 \(time.formatted())") }
                Text(item.backup)
                ForEach(item.records.reversed(),id:\.key) { r in
                    DisclosureGroup("\(r.source == "apple" ? "Apple Watch" : "Amazfit") · \(r.captured.formatted(date:.omitted,time:.standard))") {
                        Text("\(r.device.prefix(8)) · \(r.zone) · v\(r.version)")
                        ForEach(r.values.keys.sorted(),id:\.self) { key in LabeledContent(key,value:r.values[key]!.formatted()) }
                        if let stamp = r.received { Text("首次保存 \(stamp.formatted())") }
                        if let deadline = r.deadline { Text("手表到期 \(deadline.formatted())") }
                    }.font(.footnote)
                }
            }
        }.navigationTitle("每日详情").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented:$editing) { DayCorrection(model:model,item:item) }
    }
}

private struct DayCorrection: View {
    @ObservedObject var model: HealthDataModel
    let item: BookDay
    @Environment(\.dismiss) var dismiss
    @State var water = ""
    @State var sleep = ""
    @State var note = ""
    @State var warning = ""
    @State var confirm = false
    var body: some View {
        NavigationStack {
            Form {
                TextField("饮水杯数",text:$water).keyboardType(.numberPad)
                TextField("睡眠分钟数",text:$sleep).keyboardType(.numberPad)
                TextField("本机备注",text:$note,axis:.vertical)
                if !warning.isEmpty { Text(warning).foregroundStyle(.red) }
                Button("保存修订") { confirm = true }
            }.navigationTitle("修订记录")
            .toolbar { Button("取消") { dismiss() } }
            .alert("保存新版本并重新同步？",isPresented:$confirm) {
                Button("取消",role:.cancel) {}
                Button("保存") {
                    let current = model.book([item.date])[0]
                    guard current.values["cups"] == item.values["cups"], current.editStatus == item.editStatus else {
                        warning = "已有新记录，请关闭后重新编辑。"; return
                    }
                    guard (water.isEmpty || Int(water) != nil), (sleep.isEmpty || Int(sleep) != nil),
                          model.saveEdit(date:item.date,cups:Int(water),sleep:Int(sleep),note:note) else {
                        warning = "未保存，请检查杯数、分钟数或存储空间。"; return
                    }
                    WaterConnection.shared.publishWater()
                    dismiss()
                }
            } message: { Text("手表原始读数会保留。备注只保存在手机。") }
        }.onAppear {
            water = item.values["cups"].map { String(Int($0)) } ?? ""
            sleep = item.values["sleep"].map { String(Int($0)) } ?? ""
            note = item.note
        }
    }
}
