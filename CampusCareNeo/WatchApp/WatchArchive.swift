import SwiftUI
import WatchConnectivity
import UserNotifications

@MainActor final class WatchArchive: ObservableObject {
    static let shared = WatchArchive()
    let vault = LocalVault()
    @Published var ledger = WatchLedger()
    @Published var error: String?
    @Published var prompt = false
    private var locked = false
    private var lastScheduled: Date?
    private var lastSend = Date.distantPast
    var low: Bool { (vault.available ?? .max) < 8*1024*1024 }

    init() {
        do {
            if let raw = try vault.read() { ledger = try JSONDecoder().decode(WatchLedger.self,from:raw) }
        } catch { locked = true; self.error = ArchiveError.damaged.localizedDescription }
    }
    @discardableResult func save(_ draft: WatchLedger) -> Bool {
        guard !locked else { return false }
        do {
            try vault.write(try JSONEncoder().encode(draft))
            ledger = draft
            error = nil
            schedule()
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
    func record(_ values: [String:Double], cup: Bool = false) -> Bool {
        let now = Date()
        guard !values.isEmpty else { return false }
        let item = WatchEntry(owner:WatchEntry.localID("watchOwner"),device:WatchEntry.localID("watchDevice"),
            source:"apple",captured:now,zone:TimeZone.current.identifier,day:WatchEntry.dayKey(now),modified:now,
            days:ledger.retention,goals:WaterConnection.shared.goals,values:values,cupDelta:cup ? 1 : nil)
        if !cup, let last = ledger.entries.values.filter({ $0.day == item.day && $0.cupDelta == nil }).max(by:{$0.captured < $1.captured}),
           last.values == values || now.timeIntervalSince(last.captured) < 300 { return false }
        var copy = ledger
        copy.entries[item.key] = item
        return save(copy)
    }
    func capture(_ reader: StepReader) {
        guard reader.lastRefresh.map({ Calendar.current.isDateInToday($0) }) == true else { return }
        var values = reader.readings.filter { Calendar.current.isDateInToday($0.value.date) }.mapValues(\.value)
        values["steps"] = reader.count.map(Double.init)
        if record(values) { retry(force:true) }
    }
    func policy(_ days: Int, at stamp: Date = Date()) {
        guard (1...365).contains(days), stamp > (ledger.policyDate ?? .distantPast) else { return }
        var draft = ledger
        draft.setRetention(days)
        draft.policyDate = stamp
        if save(draft) { retry(force:true) }
    }
    func receive(_ key: String, stamp: Date) {
        guard ledger.entries[key]?.received == nil, ledger.entries[key] != nil else { return }
        var copy = ledger
        copy.acknowledge(key,at:stamp)
        copy.clockUnsafe = abs(Date().timeIntervalSince(stamp)) > 300
        if save(copy), ledger.pending.count % 8 == 0 { retry(force:true) }
    }
    func retry(force: Bool = false) {
        let now = Date()
        guard !locked, force || abs(now.timeIntervalSince(lastSend)) >= 50 else { return }
        lastSend = now
        let session = WCSession.default
        let queued = Set(session.outstandingUserInfoTransfers.compactMap { $0.userInfo["archiveKey"] as? String })
        var copy = ledger
        copy.clean(now,uptime:ProcessInfo.processInfo.systemUptime,sending:queued)
        if copy.needsReminder(at:now) || (low && now >= (copy.snoozed ?? .distantPast)) {
            prompt = true
            copy.snoozed = now.addingTimeInterval(86400)
        }
        if copy.entries.count != ledger.entries.count || copy.snoozed != ledger.snoozed ||
            copy.clockUnsafe != ledger.clockUnsafe || now.timeIntervalSince(ledger.lastCheck ?? .distantPast) > 3600 {
            guard save(copy) else { return }
        }
        guard session.activationState == .activated else { return }
        if let stamp = ledger.policyDate {
            try? session.updateApplicationContext(["policyDate":stamp,"days":ledger.retention])
        }
        let pending = ledger.pending
        let size = Int(vault.usage)
        for (i,item) in pending.prefix(12).enumerated() where !queued.contains(item.key) {
            guard let data = try? JSONEncoder().encode(item) else { continue }
            session.transferUserInfo(["archive":data,"archiveKey":item.key,"pending":pending.count-i,
                "bytes":size,"free":vault.available ?? -1])
        }
    }
    func snooze() {
        var copy = ledger
        copy.snoozed = Date().addingTimeInterval(86400)
        save(copy)
        prompt = false
    }
    func schedule(reset: Bool = false) {
        if reset { lastScheduled = nil }
        let center = UNUserNotificationCenter.current()
        let key = "campus.pending"
        guard let first = ledger.pending.first else {
            center.removePendingNotificationRequests(withIdentifiers:[key])
            lastScheduled = nil
            return
        }
        let fire = max(first.modified.addingTimeInterval(604800),ledger.snoozed ?? .distantPast)
        guard fire != lastScheduled else { return }
        lastScheduled = fire
        let content = UNMutableNotificationContent()
        content.title = "CampusCare 同步提醒"
        content.body = "仍有记录待保存。打开备份管理，连接手机同步。"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval:max(5,fire.timeIntervalSinceNow),repeats:false)
        center.add(UNNotificationRequest(identifier:key,content:content,trigger:trigger)) { _ in }
    }
}

struct WristBackup: View {
    @ObservedObject var store = WatchArchive.shared
    @Environment(\.dismiss) var dismiss
    @State var chosen = 30
    @State var message = ""
    @State var clearing = false
    @State var applying = false
    var body: some View {
        List {
            if let error = store.error { Text(error).foregroundStyle(.red) }
            if store.low { Text("空间不足，请尽快同步").foregroundStyle(.orange) }
            Text("待同步 \(store.ledger.pending.count) 条 · \(store.ledger.waitingDays(Date())) 天")
            Text("最近同步 " + (store.ledger.lastSync?.formatted() ?? "暂无"))
            Text("剩余 " + (store.vault.available.map { ByteCountFormatter.string(fromByteCount:$0,countStyle:.file) } ?? "设备未提供"))
            Button("立即同步") { store.retry(force:true); message = WCSession.default.isReachable ? "已请求同步" : "等待手机连接" }
            Button("明天提醒") { store.snooze(); dismiss() }
            Picker("同步后保留",selection:$chosen) {
                ForEach([7,30,90,180,365],id:\.self) { Text("\($0) 天").tag($0) }
                if ![7,30,90,180,365].contains(chosen) { Text("\(chosen) 天").tag(chosen) }
            }
            Stepper("\(chosen) 天",value:$chosen,in:1...365)
            Button("应用期限") { applying = true }.disabled(chosen == store.ledger.retention)
                .alert("应用 \(chosen) 天？",isPresented:$applying) {
                    Button("取消",role:.cancel) {}
                    Button("确认") { store.policy(chosen); message = "已设置 \(store.ledger.retention) 天" }
                } message: { Text("缩短期限可能移除已到期备份。") }
            Button("开启通知") {
                Task {
                    let enabled = (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])) == true
                    message = enabled ? "通知已开启" : "请在设置中允许通知"
                    store.schedule(reset:true)
                }
            }
            Button("清除已同步备份",role:.destructive) { clearing = true }
                .disabled(store.ledger.entries.count == store.ledger.pending.count)
                .alert("仅清除表上已同步记录？",isPresented:$clearing) {
                    Button("取消",role:.cancel) {}
                    Button("确认清除",role:.destructive) {
                        var copy = store.ledger
                        copy.entries = copy.entries.filter { $0.value.received == nil }
                        if store.save(copy) { message = "已清理，手机记录不受影响" }
                    }
                }
            Text(message).font(.caption)
        }.navigationTitle("手表备份").onAppear { chosen = store.ledger.retention }
    }
}
