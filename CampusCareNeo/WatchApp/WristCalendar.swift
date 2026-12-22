import SwiftUI
import WatchKit

struct WristCalendar: View {
    @ObservedObject var store = WatchArchive.shared
    @State private var selected = DayWindow.calendar.startOfDay(for:Date())
    @State private var week = true
    @State private var metric: DayMetric?
    @State private var status: BookDay?
    @State private var detail: Date?
    @State private var rotation = 0.0
    @State private var origin = DayWindow.calendar.startOfDay(for:Date())
    var body: some View {
        let events = Dictionary(grouping:store.ledger.entries.values,by:\.day)
        let makeDay: (Date) -> BookDay = { date in
            let key = WatchEntry.dayKey(date)
            var day = BookDay.wrist(date,entries:events[key] ?? [])
            if let edit = store.ledger.revisions?[key] {
                if let cups = edit.water { day.values["cups"] = Double(cups) }
                if let sleep = edit.sleep { day.values["sleep"] = Double(sleep) }
                day.editStatus = "手机修订 v\(edit.version)"
            }
            return day
        }
        let days = DayWindow.grid(selected,week:week).compactMap{$0}.map(makeDay)
        ScrollView {
            CalendarBoard(wrist:true,selected:$selected,week:$week,filter:$metric,days:days,open:{ detail = $0 },inspect:{ status = $0 })
                .focusable()
                .digitalCrownRotation($rotation,from:-36500,through:0,by:1,sensitivity:.low,isContinuous:false,isHapticFeedbackEnabled:true)
                .onChange(of:rotation) { selected = DayWindow.shift(origin,Int(rotation.rounded())) }
                .onChange(of:selected) { rotation = Double(DayWindow.calendar.dateComponents([.day],from:origin,to:selected).day ?? 0) }
            if let day = days.first(where:{$0.date==selected}) {
                Button(selected.formatted(.dateTime.month().day())) { detail = selected }
                DailyProgress(day:day,wrist:true)
            }
        }.navigationTitle("日历")
        .navigationDestination(item:$detail) { date in
            let day = makeDay(date)
            ScrollView {
                DailyProgress(day:day,wrist:true)
                ForEach(HealthMeasure.all.filter { day.values[$0.id] != nil }) { metric in
                    MeasureRow(metric:metric,reading:HealthReading(value:day.values[metric.id]!,date:date,source:"Apple Watch"))
                }
                Text(day.backup).font(.caption)
            }.navigationTitle(date.formatted(.dateTime.month().day()))
        }
        .alert("手表备份",isPresented:Binding(get:{status != nil},set:{if !$0 { status=nil }})) {
            Button("完成") { status=nil }
        } message: { Text(status?.backup ?? "") }
    }
}
