import Combine
import Foundation

struct DeviceReport: Codable {
    var source: String
    var pending: Int
    var lastContact: Date
    var bytes: Int?
    var free: Int64?
}

struct DailyEdit: Codable {
    var id = UUID()
    var version: Int
    var modified: Date
    var water: Int?
    var sleep: Int?
    var note: String
    var confirmed: Bool?
    var accepted: [String]?
    var targets: [String]?
}

struct PhoneArchive: Codable {
    var owner = UUID().uuidString
    var retention = 30
    var policyDate = Date.distantPast
    var receipts: [String: WatchEntry] = [:]
    var devices: [String: DeviceReport] = [:]
    var edits: [String: DailyEdit] = [:]
    var extras: [String: [String:Double]] = [:]
    var version = 2
}

extension HealthDataModel {
    var archive: PhoneArchive { journal.archive ?? emptyArchive }
    var copies: [URL] { vault?.files ?? [] }
    var lastReceipt: Date? { archive.receipts.values.compactMap(\.received).max() }
    var pendingReported: Int { archive.devices.values.reduce(0) { $0 + $1.pending } }
    var available: Int64? { vault?.available }
    var used: Int64 { vault?.usage ?? 0 }
    var lowSpace: Bool { available.map { $0 < 25 * 1024 * 1024 } ?? false }

    @discardableResult func setRetention(_ days: Int, at date: Date = Date()) -> Bool {
        guard (1...365).contains(days), date >= archive.policyDate else { return false }
        var draft = journal
        var info = archive
        info.retention = days
        info.policyDate = date
        for key in info.receipts.keys { info.receipts[key]?.days = days }
        draft.archive = info
        return commit(draft)
    }

    func rememberExtras(_ values: [String: Double], at date: Date) {
        let key = DailyActivity.key(date)
        guard !values.isEmpty, archive.extras[key] != values, date > (journal.resetAt ?? .distantPast) else { return }
        var draft = journal
        var info = archive
        info.extras[key] = values
        draft.archive = info
        commit(draft)
    }

    func saveEdit(date: Date, cups: Int?, sleep: Int?, note: String) -> Bool {
        guard date <= Date(), (0...500).contains(cups ?? 0), (0...1440).contains(sleep ?? 0) else { return false }
        let key = DailyActivity.key(date)
        var draft = journal
        var info = archive
        let old = info.edits[key]
        info.edits[key] = DailyEdit(id:old?.id ?? UUID(),version:(old?.version ?? 0)+1,modified:Date(),water:cups,sleep:sleep,note:note)
        var targets = Set(info.devices.values.map(\.source))
        if plan.appleConnected { targets.insert("apple") }
        if plan.zeppConnected { targets.insert("zepp") }
        info.edits[key]?.targets = Array(targets)
        draft.archive = info
        if let cups { draft.activity[key,default:DailyActivity()].water = cups }
        if let sleep, let index = draft.history.firstIndex(where:{ DailyActivity.key($0.date) == key }) {
            draft.history[index].sleep = Double(sleep)/60
        }
        return commit(draft)
    }

    // The return value is safe to transmit only after the entire SQLite transaction succeeds.
    func ingest(_ item: WatchEntry, pending: Int, bytes: Int? = nil, free: Int64? = nil,
                now: Date = Date()) throws -> Date {
        guard !readFailed else { throw ArchiveError.damaged }
        guard let zone = TimeZone(identifier:item.zone), WatchEntry.dayKey(item.captured,zone:zone) == item.day,
              ["zepp","apple"].contains(item.source),item.valid, item.captured <= now.addingTimeInterval(120),
              item.modified <= now.addingTimeInterval(120),
              item.captured.timeIntervalSince1970 > 0 else { throw ArchiveError.invalid }
        if item.captured <= (journal.resetAt ?? .distantPast) { throw ArchiveError.expired }
        if let duplicate = archive.receipts[item.key], let stamp = duplicate.received {
            guard duplicate.values == item.values, duplicate.cupDelta == item.cupDelta,
                  duplicate.captured == item.captured else { throw ArchiveError.conflict }
            return stamp
        }
        var next = journal
        var info = archive
        var entry = item
        entry.owner = info.owner
        entry.received = now
        entry.days = info.retention
        let key = entry.day
        var day = next.activity[key] ?? DailyActivity()
        let previous = info.receipts.values.filter { $0.device == item.device && $0.id == item.id }
            .max { $0.version < $1.version }
        if (previous?.version ?? 0) >= entry.version { throw ArchiveError.conflict }
        if let delta = entry.cupDelta {
            guard delta == 1 || delta == -1 else { throw ArchiveError.invalid }
            let known = next.activity.values.contains { $0.receivedCups.contains(entry.id) }
            if !known || previous != nil {
                day.receivedCups.insert(entry.id)
                day.water = max(0, (day.water ?? next.history.first { DailyActivity.key($0.date) == key }?.water ?? 0)
                                + delta - (previous?.cupDelta ?? 0))
            }
        } else {
            func integer(_ name: String) -> Int? { entry.values[name].map { Int($0.rounded()) } }
            let sample = SensorDay(captured:entry.captured,steps:integer("steps"),pulse:integer("pulse"),
                oxygen:integer("oxygen"),sleep:integer("sleep"),stress:integer("stress"),
                calories:integer("energy"),distance:integer("distanceM"),exercise:integer("exercise"))
            let apple = entry.source == "apple"
            var points = apple ? (day.wristSnapshots ?? []) : day.points(.zepp)
            if let previous { points.removeAll { $0.captured == previous.captured } }
            if !points.contains(sample) { points.append(sample) }
            points.sort { $0.captured < $1.captured }
            if apple { day.wristSnapshots = points }
            else { day.zeppPoints = points; day.zepp = points.last }
            var selection = plan
            selection.note(apple ? .apple : .zepp,at:entry.captured)
            next.selection = selection
        }
        info.receipts[entry.key] = entry
        info.devices[entry.device] = DeviceReport(source:entry.source,pending:max(0,pending-1),lastContact:now,bytes:bytes,free:free)
        next.archive = info
        next.activity[key] = day
        guard commit(next) else { throw ArchiveError.storage }
        return now
    }

    func manualCopy() throws {
        guard let vault, !readFailed else { throw ArchiveError.damaged }
        try vault.saveCopy(try JSONEncoder().encode(journal))
        objectWillChange.send()
    }

    func restoreCopy(_ file: URL) throws {
        guard vault != nil, copies.contains(file) else { throw ArchiveError.invalid }
        let raw = try LocalVault.open(Data(contentsOf:file))
        var restored = try JSONDecoder().decode(Journal.self,from:raw)
        guard (restored.archive?.version ?? 2) == 2, restored.goals?.values.allSatisfy(\.valid) != false,
              restored.archive?.receipts.values.allSatisfy(\.valid) != false else { throw ArchiveError.invalid }
        if !readFailed { try manualCopy() }
        // Replaying an old backup must never turn an acknowledged event into a second drink.
        if !readFailed {
            var info = restored.archive ?? PhoneArchive()
            for (key,receipt) in archive.receipts where info.receipts[key] == nil {
                info.receipts[key] = receipt
                if receipt.cupDelta != nil { restored.activity[receipt.day,default:DailyActivity()].receivedCups.insert(receipt.id) }
            }
            info.devices.merge(archive.devices) { _,latest in latest }
            restored.archive = info
        }
        restored.resetAt = max(restored.resetAt ?? .distantPast, journal.resetAt ?? .distantPast)
        let failed = readFailed
        readFailed = false
        guard commit(restored) else { readFailed = failed; throw ArchiveError.storage }
    }

    func deleteCopy(_ url: URL) throws {
        guard copies.contains(url) else { throw ArchiveError.invalid }
        try FileManager.default.removeItem(at:url)
        objectWillChange.send()
    }

    func eraseLocal() throws {
        let failed = readFailed
        readFailed = false
        guard commit(Journal(resetAt:Date(),archive:PhoneArchive())) else { readFailed = failed; throw ArchiveError.storage }
        for url in copies { try deleteCopy(url) }
        for key in ["campusJournal.v1","healthHistory","dailyActivity","activityResetAt","stepSampleCount","stepSampleDate",
                    "askedForSteps","requestedWatchHealth","waterReceipt","watchAlertDeadline"] {
            defaults.removeObject(forKey:key)
        }
    }

    func exportJSON() throws -> Data {
        guard !readFailed else { throw ArchiveError.damaged }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(journal)
    }
}

extension HealthDataModel {
    func revision(for source: String) -> DayRevision? {
        for key in archive.edits.keys.sorted() {
            guard let edit = archive.edits[key], edit.accepted?.contains(source) != true,
                  edit.sleep != nil || edit.water != nil else { continue }
            return DayRevision(day:key,version:edit.version,stamp:Int(edit.modified.timeIntervalSince1970*1000),
                               water:edit.water,sleep:edit.sleep)
        }
        return nil
    }

    func confirmEdit(_ token: String, source: String) -> Bool {
        guard let key = token.split(separator:"/").first.map(String.init), var edit = archive.edits[key],
              token == "\(key)/\(edit.version)/\(Int(edit.modified.timeIntervalSince1970*1000))" else { return false }
        if edit.accepted?.contains(source) == true { return true }
        var info = archive
        var draft = journal
        edit.accepted = (edit.accepted ?? []) + [source]
        edit.confirmed = (edit.targets ?? []).allSatisfy { edit.accepted?.contains($0) == true }
        info.edits[key] = edit
        draft.archive = info
        return commit(draft)
    }
}

extension DayRevision {
    var frame: [UInt8] {
        var packet: [UInt8] = [15]
        packet += ZeppPacket.little(Int(day.replacingOccurrences(of:"-",with:"")) ?? 0,4)
        packet += ZeppPacket.little(version,4)
        packet += ZeppPacket.little(stamp,6)
        packet += ZeppPacket.little(water ?? 65535,2)
        packet += ZeppPacket.little(sleep ?? 65535,2)
        return packet
    }
}
