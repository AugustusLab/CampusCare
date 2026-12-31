import SwiftUI
import Charts

struct DayStats {
    let days: [BookDay]
    func mean(_ field: (BookDay)->Double?) -> Double? {
        let samples = days.compactMap(field)
        return samples.isEmpty ? nil : samples.reduce(0,+)/Double(samples.count)
    }
    func average(_ metric: DayMetric) -> Double? {
        mean { metric == .cups ? $0.volume : $0.values[metric.id] }
    }
    var sampledPulse: Double? {
        let n = days.reduce(0) { $0+$1.pulseCount }
        return n > 0 ? days.reduce(0) { $0+$1.pulseTotal }/Double(n):nil
    }
    var streak: (current:Int,best:Int) {
        var run = 0, longest = 0
        for d in days {
            run = d.complete ? run+1:0
            longest = max(run,longest)
        }
        return (run,longest)
    }
    var completeness: Double? { mean { Double($0.filled)/5 } }
    var rate: Double? { mean { day in day.filled == 0 ? nil : day.complete ? 1:0 } }
    var score: Double? { mean { $0.score.map(Double.init) } }
}

struct StatisticsView: View {
    @ObservedObject var model: HealthDataModel
    @State var anchor: Date
    @State private var range = "近 30 天"
    @State private var metric = DayMetric.steps
    @State private var first = DayWindow.shift(Date(),-30)
    @State private var last = Date()
    @State private var pick: Date?
    @State private var monthPick: Date?
    private let calendar = DayWindow.calendar
    private func period(_ date: Date,_ unit: Calendar.Component) -> [Date] {
        let interval = calendar.dateInterval(of:unit,for:date)!
        return DayWindow.days(from:interval.start,to:min(Date(),interval.end.addingTimeInterval(-1)))
    }
    private var dates: [Date] {
        switch range {
        case "月度": return period(anchor,.month)
        case "年度": return period(anchor,.year)
        case "自定义": return DayWindow.days(from:first,to:last)
        default: return DayWindow.days(from:DayWindow.shift(anchor,range == "当日" ? 0 : range == "近 7 天" ? -6:-29),to:anchor)
        }
    }
    private func number(_ value: Double?) -> String {
        value?.formatted(.number.precision(.fractionLength(0...1))) ?? "—"
    }
    private func percent(_ value: Double?) -> String { value?.formatted(.percent.precision(.fractionLength(0))) ?? "—" }
    private func value(_ d: BookDay) -> Double? { metric == .cups ? d.volume : d.values[metric.id] }
    private func unit(_ m: DayMetric) -> String { m == .cups ? "mL":m.unit }
    private func nearest(_ date: Date?, _ list: [BookDay]) -> BookDay? {
        guard let date else { return list.last }
        return list.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }
    @ViewBuilder private func graph(_ days: [BookDay]) -> some View {
        let valid = days.filter { value($0) != nil }
        VStack(alignment:.leading,spacing:14) {
            Picker("指标",selection:$metric) {
                ForEach(DayMetric.allCases) { m in Text(m.name).tag(m) }
            }.pickerStyle(.segmented)
            if valid.isEmpty {
                ContentUnavailableView("暂无\(metric.name)记录",systemImage:metric.icon,description:Text("尝试其他日期或同步设备"))
            } else {
                Chart(valid) { d in
                    if metric == .pulse || metric == .sleep {
                        LineMark(x:.value("日期",d.date),y:.value(metric.name,value(d)!)).interpolationMethod(.monotone)
                        PointMark(x:.value("日期",d.date),y:.value(metric.name,value(d)!)).symbolSize(18)
                    } else {
                        BarMark(x:.value("日期",d.date,unit:.day),y:.value(metric.name,value(d)!)).cornerRadius(4)
                    }
                    if d.id == valid.first?.id, let pick { RuleMark(x:.value("选择",pick)).foregroundStyle(.secondary) }
                }.foregroundStyle(metric.color).chartXSelection(value:$pick).frame(height:190)
                if let item = nearest(pick,days) {
                    NavigationLink { DayPage(model:model,date:item.date) } label: {
                        HStack {
                            Text(item.date.formatted(date:.abbreviated,time:.omitted))
                            Spacer()
                            Text(number(value(item))+" "+unit(metric)).bold()
                            Image(systemName:"chevron.right")
                        }
                    }
                }
            }
            NavigationLink { HealthCalendar(model:model,date:pick ?? anchor,metric:metric) } label: {
                Label("在日历查看\(metric.name)热力图",systemImage:"square.grid.3x3.fill")
            }
        }.journalPanel()
    }
    private func overview(_ stats: DayStats) -> some View {
        VStack(alignment:.leading,spacing:14) {
            Text("每日平均").font(.headline)
            ForEach(DayMetric.allCases) { m in
                LabeledContent {
                    Text(number(stats.average(m))+" "+unit(m)).monospacedDigit()
                } label: {
                    Label(m == .pulse ? "每日心率快照均值" : m.name,systemImage:m.icon).foregroundStyle(m.color)
                }
            }
            if let average = stats.sampledPulse {
                LabeledContent("Apple Watch 实测样本均值",value:number(average)+" 次/分")
            }
            Divider()
            LabeledContent("五项数据完整度",value:percent(stats.completeness))
            LabeledContent("四项目标达标率",value:percent(stats.rate))
            LabeledContent("连续达标 · 当前 / 最长",value:"\(stats.streak.current) / \(stats.streak.best) 天")
            Text("各项均值排除缺失日，保留真实零值。心率快照取每日最后一次读数，实测均值仅统计选中时段内的原始心率样本。达标率按有记录日计算，连续天数遇缺失日中断。")
                .font(.footnote).foregroundStyle(.secondary)
        }.journalPanel()
    }
    private func comparison(_ month: Date) -> some View {
        let current = DayStats(days:model.book(period(month,.month)))
        let previous = DayStats(days:model.book(period(DayWindow.shift(month,-1,.month),.month)))
        return VStack(alignment:.leading,spacing:12) {
            Text(month.formatted(.dateTime.year().month(.wide))+" 与上月").font(.headline)
            LabeledContent("平均打卡评分",value:number(current.score)+" / "+number(previous.score))
            LabeledContent("四项目标达标率",value:percent(current.rate)+" / "+percent(previous.rate))
            ForEach(DayMetric.allCases) { m in
                LabeledContent(m.name+" · "+unit(m), value:number(current.average(m))+" / "+number(previous.average(m)))
            }
            Text("当月截至今天，过去月份按整月计算。").font(.caption).foregroundStyle(.secondary)
        }.journalPanel()
    }
    private func months(_ anchor: Date) -> some View {
        let year = model.book(period(anchor,.year))
        let grouped = Dictionary(grouping:year,by:{calendar.dateInterval(of:.month,for:$0.date)!.start})
        let dates = grouped.keys.sorted()
        let key = monthPick.flatMap { calendar.dateInterval(of:.month,for:$0)?.start } ?? calendar.dateInterval(of:.month,for:anchor)!.start
        let stats = DayStats(days:grouped[key] ?? [])
        return VStack(alignment:.leading,spacing:12) {
            Text("年度 · 达标率与打卡评分").font(.headline)
            Chart(dates,id:\.self) { date in
                let month = DayStats(days:grouped[date]!)
                if let rate = month.rate {
                    BarMark(x:.value("月",date,unit:.month),y:.value("达标率",rate*100)).foregroundStyle(.green.opacity(0.65)).cornerRadius(4)
                }
                if let score = month.score {
                    LineMark(x:.value("月",date,unit:.month),y:.value("评分",score)).foregroundStyle(.pink).symbol(.circle)
                }
            }.chartYScale(domain:0...100).chartXSelection(value:$monthPick).frame(height:160)
            Text("\(key.formatted(.dateTime.month(.wide))) · 达标 \(percent(stats.rate)) · 评分 \(number(stats.score))").font(.caption)
        }.journalPanel()
    }
    var body: some View {
        let days = model.book(dates)
        ScrollView {
            VStack(spacing:16) {
                VStack {
                    Picker("范围",selection:$range) {
                        ForEach(["当日","近 7 天","近 30 天","月度","年度","自定义"],id:\.self) { Text($0) }
                    }.pickerStyle(.menu).accessibilityIdentifier("statsRange")
                    if range == "自定义" {
                        DatePicker("开始",selection:$first,in:...last,displayedComponents:.date)
                        DatePicker("结束",selection:$last,in:first...Date(),displayedComponents:.date)
                    } else { DatePicker("基准日期",selection:$anchor,in:...Date(),displayedComponents:.date) }
                }.journalPanel()
                graph(days)
                overview(DayStats(days:days))
                comparison(range == "自定义" ? last:anchor)
                months(range == "自定义" ? last:anchor)
            }.padding()
        }.background(Color(.systemGroupedBackground)).navigationTitle("趋势统计").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible,for:.navigationBar)
        .onChange(of:range) { pick = nil; monthPick = nil }
        .onChange(of:anchor) { pick = nil; monthPick = nil }
        .onChange(of:first) { pick = nil }
        .onChange(of:last) { pick = nil; monthPick = nil }
    }
}
