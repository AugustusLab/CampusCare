import Foundation
import Combine
import WatchConnectivity

@MainActor
final class WaterConnection: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WaterConnection()
    @Published private(set) var active = false
    @Published private(set) var status = ""
    private var session: WCSession? { WCSession.isSupported() ? .default : nil }

    func start() {
        guard let session else { return }
        session.delegate = self
        session.activate()
    }

    #if os(watchOS)
    @Published private(set) var cups = 0
    @Published private(set) var goals = DailyGoals()
    @Published private(set) var useSelection = false
    @Published private(set) var phoneSteps: Int?

    private var lastTap: TimeInterval = -.infinity

    func updateCount(receipt: [String: Any]? = nil) {
        let defaults = UserDefaults.standard
        var context = session?.receivedApplicationContext ?? [:]
        // A transfer receipt can arrive before the updated phone total, or vice versa.
        for candidate in [defaults.dictionary(forKey: "waterReceipt"), receipt].compactMap({ $0 }) {
            if let stamp = candidate["day"] as? Date,
               stamp > (context["day"] as? Date ?? .distantPast) {
                context = candidate
            }
        }
        if let receipt, receipt["day"] != nil { defaults.set(context, forKey: "waterReceipt") }
        if let data = context["revision"] as? Data,
           let edit = try? JSONDecoder().decode(DayRevision.self,from:data),edit.valid,
           let session, session.activationState == .activated {
            let store = WatchArchive.shared
            var draft = store.ledger
            var revisions = draft.revisions ?? [:]
            if revisions[edit.day]?.stamp ?? 0 <= edit.stamp {
                revisions[edit.day] = edit
                draft.revisions = revisions
                if (store.ledger.revisions?[edit.day] == edit || store.save(draft)),
                   !session.outstandingUserInfoTransfers.contains(where: { $0.userInfo["editReceipt"] as? String == edit.token }) {
                    session.transferUserInfo(["editReceipt":edit.token])
                }
            }
        }
        let date = context["day"] as? Date ?? .distantPast
        let current = Calendar.current.isDateInToday(date)
        if let latest = DailyGoals.unpack(context["targets"] as? Data) { goals = latest }
        useSelection = current && (context["useSelection"] as? Bool == true)
        phoneSteps = current ? context["steps"] as? Int : nil
        let recorded = current ? (context["cups"] as? Int ?? 0) : 0
        let known = Set(context["ids"] as? [String] ?? [])
        let pending = UserDefaults.standard.array(forKey: "pendingCups") as? [[String: Any]] ?? []
        if let stamp = context["policyDate"] as? Date, let days = context["days"] as? Int {
            WatchArchive.shared.policy(days,at:stamp)
        }
        let waiting = WatchArchive.shared.ledger.pending.filter { $0.cupDelta == 1 && Calendar.current.isDateInToday($0.captured) && !known.contains($0.id.uuidString) }
        cups = recorded + waiting.count + pending.filter {
            guard let date = $0["date"] as? Date, let id = $0["cupID"] as? String else { return false }
            return Calendar.current.isDateInToday(date) && !known.contains(id)
        }.count
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        Task { @MainActor in updateCount() }
    }

    func logCup() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastTap >= 0.8 else { return }
        lastTap = now
        if WatchArchive.shared.record(["cups":Double(cups+1)],cup:true) {
            status = "已在手表保存"
            WatchArchive.shared.retry(force:true)
            updateCount()
        } else { status = "保存失败，请检查存储" }
    }

    func retryPending() {
        WatchArchive.shared.retry()
        updateCount()
        guard let session, session.activationState == .activated else { return }
        let pending = UserDefaults.standard.array(forKey: "pendingCups") as? [[String: Any]] ?? []
        let queued = Set(session.outstandingUserInfoTransfers.compactMap { $0.userInfo["cupID"] as? String })
        for event in pending {
            if let id = event["cupID"] as? String, !queued.contains(id) {
                session.transferUserInfo(event)
            }
        }
        if !pending.isEmpty { status = "等待同步 " + String(pending.count) + " 杯" }
    }
    #else
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        guard let days = context["days"] as? Int, let stamp = context["policyDate"] as? Date else { return }
        Task { @MainActor in
            if stamp > HealthDataModel.shared.archive.policyDate && stamp.timeIntervalSinceNow < 120 {
                HealthDataModel.shared.setRetention(days,at:stamp)
                publishWater()
            }
        }
    }
    private func waterSnapshot() -> [String: Any] {
        let model = HealthDataModel.shared
        let date = Date()
        let ids = model.activity[DailyActivity.key(date)]?.receivedCups.map { $0.uuidString } ?? []
        var snapshot: [String: Any] = ["day": date, "cups": model.cups(on: date) ?? 0, "ids": ids]
        snapshot["targets"] = try? JSONEncoder().encode(model.goals(on: date))
        snapshot["useSelection"] = model.plan.primary != nil
        snapshot["steps"] = model.stepCount(on: date)
        if let edit = model.revision(for:"apple") { snapshot["revision"] = try? JSONEncoder().encode(edit) }
        snapshot["days"] = model.archive.retention
        snapshot["policyDate"] = model.archive.policyDate
        return snapshot
    }

    func publishWater() {
        guard let session, session.activationState == .activated else { return }
        let connected = session.isPaired && session.isWatchAppInstalled
        HealthDataModel.shared.updatePlan { $0.appleConnected = connected }
        guard connected else { return }
        do {
            try session.updateApplicationContext(waterSnapshot())
            status = "已提交至 Apple Watch 同步队列"
        } catch {
            status = "Waiting for Apple Watch"
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in publishWater() }
    }
    #endif

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            active = state == .activated
            #if os(watchOS)
            retryPending()
            #else
            publishWater()
            #endif
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo info: [String: Any]) {
        #if os(iOS)
        if let token = info["editReceipt"] as? String {
            Task { @MainActor in
                if HealthDataModel.shared.confirmEdit(token,source:"apple") { publishWater() }
            }
            return
        }
        if let raw = info["archive"] as? Data {
            let count = info["pending"] as? Int ?? 1
            let bytes = info["bytes"] as? Int
            let free = info["free"] as? Int64
            let save = { @MainActor in
                do {
                    let item = try JSONDecoder().decode(WatchEntry.self,from:raw)
                    guard item.source == "apple" else { return }
                    let stamp = try HealthDataModel.shared.ingest(item,pending:count,bytes:bytes,free:free)
                    var result = self.waterSnapshot()
                    result["archiveReceipt"] = item.key
                    result["stamp"] = stamp
                    session.transferUserInfo(result)
                    self.publishWater()
                } catch { self.status = error.localizedDescription }
            }
            if Thread.isMainThread { MainActor.assumeIsolated { save() } }
            else { DispatchQueue.main.sync { save() } }
            return
        }
        guard let raw = info["cupID"] as? String, let id = UUID(uuidString: raw),
              let date = info["date"] as? Date else { return }
        // Commit before returning to WatchConnectivity, including on a background wake.
        let commit = { @MainActor in
            if HealthDataModel.shared.receiveCup(id: id, date: date) {
                self.publishWater()
                var receipt = self.waterSnapshot()
                receipt["receivedCup"] = raw
                session.transferUserInfo(receipt)
            }
        }
        if Thread.isMainThread { MainActor.assumeIsolated { commit() } }
        else { DispatchQueue.main.sync { commit() } }
        #else
        if let key = info["archiveReceipt"] as? String, let stamp = info["stamp"] as? Date {
            Task { @MainActor in
                WatchArchive.shared.receive(key,stamp:stamp)
                updateCount(receipt:info)
                status = WatchArchive.shared.ledger.pending.isEmpty ? "已同步至 iPhone" : "正在同步"
            }
            return
        }
        guard let id = info["receivedCup"] as? String else { return }
        Task { @MainActor in
            var pending = UserDefaults.standard.array(forKey: "pendingCups") as? [[String: Any]] ?? []
            pending.removeAll { $0["cupID"] as? String == id }
            UserDefaults.standard.set(pending, forKey: "pendingCups")
            updateCount(receipt: info)
            status = pending.isEmpty ? "已同步至 iPhone" : "等待同步 " + String(pending.count) + " 杯"
        }
        #endif
    }
    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
}
