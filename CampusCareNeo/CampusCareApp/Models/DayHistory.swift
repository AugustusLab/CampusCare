import Foundation

extension HealthDataModel {
    func book(_ dates: [Date]) -> [BookDay] {
        let grouped = Dictionary(grouping:archive.receipts.values,by:\.day)
        let records = Dictionary(grouping:history,by:{ DailyActivity.key($0.date) })
        return dates.map { date in
            let key = DailyActivity.key(date)
            let row = activity[key]
            let selected = summary(on:date)
            let sample = selected.sample
            let edit = archive.edits[key]
            let record = records[key]?.first
            let events = (grouped[key] ?? []).sorted { $0.captured < $1.captured }
            var item = BookDay(date:date,goals:goals(on:date),records:events)
            item.origin = selected.label + (selected.incomplete ? " · 部分时段缺失" : "")
            item.time = [record?.date,sample?.captured,events.last?.captured,edit?.modified].compactMap{$0}.max()
            item.study = record?.study
            item.mood = record?.mood
            item.score = record?.score
            item.note = edit?.note ?? ""
            if let edit, edit.water != nil || edit.sleep != nil { item.editStatus = "本机修订 v\(edit.version) · " + (edit.confirmed == true ? "已回执" : "等待手表确认") }
            if selected.label == "Apple 健康" { item.values = archive.extras[key] ?? [:] }
            for event in events where event.source == "apple" && event.cupDelta == nil && selected.label == WatchSource.apple.title {
                item.values.merge(event.values) { _,new in new }
            }
            for event in events where event.source == "zepp" && event.cupDelta == nil && selected.label == WatchSource.zepp.title {
                for name in ["standHours","deep","surface","pai","sleepQuality","burning","vo2","trainingLoad"] {
                    if let n = event.values[name] { item.values[name] = n }
                }
            }
            func add(_ name: String, _ value: Int?) {
                if let value { item.values[name] = Double(value) }
            }
            add("steps",sample?.steps ?? (selected.label == "Apple 健康" && (record?.steps ?? 0)>0 ? record?.steps : nil))
            add("cups",row?.water ?? record?.water)
            add("sleep",edit?.sleep ?? sample?.sleep ?? record.map { Int(($0.sleep*60).rounded()) })
            add("pulse",sample?.pulse)
            add("oxygen",sample?.oxygen)
            add("exercise",sample?.exercise)
            add("stress",sample?.stress)
            add("energy",sample?.calories)
            if let meters = sample?.distance { item.values["distance"] = Double(meters)/1000 }
            for source in WatchSource.allCases {
                let points = row?.points(source) ?? []
                let fallback = selected.label == source.title ? source : plan.initial ?? source
                for point in points where plan.source(at:point.captured,fallback:fallback) == source {
                    if let value = point.pulseSum, let count = point.pulseCount {
                        item.pulseTotal += value
                        item.pulseCount += count
                    }
                    if let v = point.hrv { item.values["hrv"] = v }
                    if let v = point.resp { item.values["resp"] = v }
                    if let v = point.wrist { item.values["wrist"] = v }
                    if let v = point.rest { item.values["rest"] = v }
                    if let v = point.standMinutes, selected.label == WatchSource.apple.title { item.values["stand"] = v }
                    if let bpm = point.pulse { item.pulse[point.captured] = Double(bpm) }
                    if let stages = point.stages { item.stages = stages }
                }
            }
            if item.empty { item.time = nil; item.origin = "" }
            else if events.isEmpty && sample?.captured == date && record == nil { item.time = nil }
            if record != nil || edit != nil { item.origin += " · 手动记录" }
            return item
        }
    }
}
