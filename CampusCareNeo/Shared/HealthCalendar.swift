import SwiftUI

struct ActivityRings: View {
    var day: BookDay
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width,proxy.size.height)
            let line = side/11
            ZStack {
                ForEach(Array(DayMetric.allCases.dropLast().enumerated()),id:\.offset) { index,metric in
                    let value = day.fraction(metric)
                    let color = value == nil ? Color.gray : metric.color
                    ZStack {
                        Circle().stroke(color.opacity(0.19),lineWidth:line)
                        Circle().trim(from:0,to:min(1,max(0,value ?? 0))).stroke(color,style:StrokeStyle(lineWidth:line,lineCap:.round))
                            .rotationEffect(.degrees(-90))
                    }.padding(line*(0.52+Double(index)*1.17))
                }
                Circle().fill(day.values["pulse"] == nil ? Color.gray.opacity(0.28) : .red).frame(width:side/10)
            }.frame(width:side,height:side)
        }.aspectRatio(1,contentMode:.fit).accessibilityHidden(true)
    }
}

struct CalendarBoard: View {
    var wrist: Bool
    @Binding var selected: Date
    @Binding var week: Bool
    @Binding var filter: DayMetric?
    var days: [BookDay]
    var open: (Date)->Void
    var inspect: (BookDay)->Void
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.dynamicTypeSize) var type
    private var calendar: Calendar { DayWindow.calendar }
    private func shift(_ amount: Int) {
        let next = DayWindow.shift(selected,week ? 7*amount : amount,week ? .day : .month)
        withAnimation(reduced ? nil : .easeInOut(duration:0.23)) { selected = min(next,calendar.startOfDay(for:Date())) }
    }
    private var header: some View {
        HStack(spacing:wrist ? 1 : 12) {
            Button { shift(-1) } label: { Image(systemName:"chevron.left").frame(minWidth:wrist ? 28:44,minHeight:wrist ? 27:44) }
                .accessibilityLabel("上一页").accessibilityIdentifier("calendarPrev")
            Spacer(minLength:0)
            Button { week.toggle() } label: {
                Text(selected.formatted(.dateTime.year().month(.abbreviated))).font(wrist ? .caption.bold() : .title3.bold())
                    .lineLimit(1).minimumScaleFactor(0.65).contentTransition(.numericText())
            }.accessibilityIdentifier("changePeriod")
            Spacer(minLength:0)
            Button { shift(1) } label: { Image(systemName:"chevron.right").frame(minWidth:wrist ? 28:44,minHeight:wrist ? 27:44) }
                .accessibilityLabel("下一页").accessibilityIdentifier("calendarNext")
                .disabled(calendar.isDate(Date(),equalTo:selected,toGranularity:week ? .weekOfYear : .month))
        }.buttonStyle(.plain)
    }
    @ViewBuilder func mark(_ day: BookDay) -> some View {
        if let filter {
            let amount = day.fraction(filter)
            let present = day.values[filter.id] != nil
            let intensity = amount ?? ((day.values["pulse"] ?? 0)/180)
            ZStack {
                RoundedRectangle(cornerRadius:wrist ? 3:8).fill(present ? filter.color.opacity(0.15+0.7*min(intensity,1)) : Color.gray.opacity(0.1))
                if !wrist {
                    if let amount { Text("\(Int(amount*100))%").monospacedDigit() }
                    else { Text(day.values[filter.id].map { Int($0).formatted() } ?? "–") }
                }
            }.font(.caption2.bold()).minimumScaleFactor(0.5).lineLimit(1).frame(height:wrist ? 4:26)
        } else if wrist {
            HStack(spacing:1) {
                ForEach(DayMetric.allCases) { metric in
                    let amount = day.fraction(metric) ?? (day.values[metric.id] == nil ? nil : 1)
                    Capsule().fill(amount == nil ? .gray.opacity(0.35) : metric.color.opacity((amount ?? 0) >= 1 ? 1:0.45))
                        .frame(width:2,height:amount == nil ? 2: 2+min(1,amount ?? 0)*5)
                }
            }.frame(height:7)
        } else { ActivityRings(day:day).frame(maxWidth:32,maxHeight:32) }
    }
    private func cell(_ day: BookDay) -> some View {
        let future = day.date > Date()
        let current = calendar.isDateInToday(day.date)
        let chosen = calendar.isDate(day.date,inSameDayAs:selected)
        let visual = VStack(spacing:wrist ? 0:3) {
            Text("\(calendar.component(.day,from:day.date))")
                .font(wrist ? .system(size:13,weight:.semibold,design:.rounded) : .subheadline.weight(.semibold))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(current ? Color.pink : Color.primary)
            if !future {
                mark(day)
                Capsule().fill(day.pending > 0 ? Color.orange : day.records.isEmpty ? .clear : Color.teal)
                    .frame(width:wrist ? 8:12,height:wrist ? 1.5:3)
            }
        }
        .frame(maxWidth:.infinity,minHeight:wrist ? 25:66)
        .background(chosen ? Color.accentColor.opacity(0.15) : Color.clear,in:RoundedRectangle(cornerRadius:wrist ? 6:12))
        .overlay { if chosen { RoundedRectangle(cornerRadius:wrist ? 6:12).stroke(Color.accentColor,lineWidth:1.2) } }
        .opacity(future ? 0.28:1)
        .contentShape(Rectangle())
        let label = DayMetric.allCases.map { $0.name+day.description($0) }.joined(separator:" ")
        return visual.gesture(LongPressGesture(minimumDuration:0.48).exclusively(before:TapGesture()).onEnded { phase in
            guard !future else { return }
            switch phase {
            case .first: inspect(day)
            case .second: selected = day.date; open(day.date)
            }
        })
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(day.date.formatted(date:.complete,time:.omitted) + " " + day.sync + " " + label)
        .accessibilityIdentifier("date-"+WatchEntry.dayKey(day.date))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if !future { selected = day.date; open(day.date) } }
        .accessibilityAction(named:Text("备份状态")) { if !future { inspect(day) } }
    }
    var body: some View {
        let grid = DayWindow.grid(selected,week:week)
        let entries = Dictionary(uniqueKeysWithValues:days.map { ($0.id,$0) })
        VStack(spacing:wrist ? 2:12) {
            header
            HStack {
                Button(week ? "月视图" : "周视图") { withAnimation { week.toggle() } }.accessibilityIdentifier("weekToggle")
                Spacer()
                Button("今天") { withAnimation { selected = calendar.startOfDay(for:Date()) } }.accessibilityIdentifier("goToday")
            }.buttonStyle(.bordered).font(wrist ? .caption2 : .subheadline.bold())
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(minimum:0),spacing:wrist ? 1:3),count:7),spacing:wrist ? 1:5) {
                ForEach(["一","二","三","四","五","六","日"],id:\.self) { text in
                    Text(text).font(wrist ? .system(size:10):.caption).foregroundStyle(.secondary)
                }
                ForEach(grid.indices,id:\.self) { i in
                    if let date = grid[i], let day = entries[date] { cell(day) }
                    else { Color.clear.frame(height:1) }
                }
            }.id(grid.first ?? nil).transition(.opacity)
            .simultaneousGesture(DragGesture(minimumDistance:24).onEnded { drag in
                if abs(drag.translation.width) > abs(drag.translation.height)*1.5 { shift(drag.translation.width < 0 ? 1:-1) }
            })
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(minimum:0),spacing:3),count:wrist || type.isAccessibilitySize ? 2:5),spacing:6) {
                ForEach(DayMetric.allCases) { m in
                    Button { withAnimation { filter = filter == m ? nil:m } } label: {
                        VStack(spacing:4) {
                            Image(systemName:m.icon).foregroundStyle(m.color)
                            Text(m.name).font(.caption).foregroundStyle(.primary)
                        }.frame(maxWidth:.infinity,minHeight:44)
                        .background(filter == m ? m.color.opacity(0.18) : .clear,in:RoundedRectangle(cornerRadius:12))
                    }.buttonStyle(.plain).accessibilityIdentifier("heat-"+m.id)
                }
            }
            Text(filter == .pulse ? "颜色深浅表示心率快照，无达标线" : filter == nil ? "轻点指标查看热力图 · 长按日期查备份" : "灰色缺数据 · 0% 未完成 · 100% 达标")
                .font(.caption2).foregroundStyle(.secondary)
            HStack {
                Label("已同步",systemImage:"minus").foregroundStyle(.teal)
                Label("待传",systemImage:"minus").foregroundStyle(.orange)
            }.font(.caption2)
        }.sensoryFeedback(.selection,trigger:selected)
        .sensoryFeedback(.selection,trigger:filter)
    }
}

struct DailyProgress: View {
    let day: BookDay
    let wrist: Bool
    var body: some View {
        VStack(spacing:12) {
            if day.empty {
                Label("当天暂无记录",systemImage:"calendar.badge.minus").foregroundStyle(.secondary)
            } else {
                ActivityRings(day:day).frame(width:wrist ? 84:125)
                ForEach(DayMetric.allCases) { m in
                    VStack(alignment:.leading,spacing:5) {
                        ViewThatFits(in:.horizontal) {
                            HStack { Label(m.name,systemImage:m.icon); Spacer(); Text(day.description(m)) }
                            VStack(alignment:.leading) { Label(m.name,systemImage:m.icon); Text(day.description(m)) }
                        }
                        if let value = day.fraction(m) {
                            ProgressView(value:min(1,value)).tint(m.color).accessibilityValue("\(Int(value*100))%")
                            Text("\(Int(value*100))%" + (m == .cups ? " · 约 \(Int(day.volume ?? 0)) mL" : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.font(wrist ? .caption:.subheadline).monospacedDigit()
                }
            }
        }
    }
}
