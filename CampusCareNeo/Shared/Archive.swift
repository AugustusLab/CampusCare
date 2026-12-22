import Foundation
import SQLite3
import CryptoKit

enum ArchiveError: LocalizedError {
    case storage, damaged, invalid, expired, conflict
    var errorDescription: String? {
        switch self {
        case .storage: "保存失败，请检查可用空间后重试。"
        case .damaged: "校验未通过，已保留原文件。请从可用备份恢复。"
        case .invalid: "记录格式或版本不受支持。"
        case .expired: "记录早于清除时间，不会重新导入。"
        case .conflict: "版本冲突，原始记录已保留。"
        }
    }
}

// Single-row snapshot transaction keeps the journal, event IDs and first receipts inseparable.
final class LocalVault {
    let root: URL
    var database: URL { root.appendingPathComponent("records.sqlite") }
    var backups: URL { root.appendingPathComponent("Backups", isDirectory: true) }
    var files: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "campuscare" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    init(root: URL = URL.applicationSupportDirectory.appendingPathComponent("CampusCare", isDirectory: true)) {
        self.root = root
    }
    func prepare() throws {
        var folder = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var options = URLResourceValues()
        options.isExcludedFromBackup = true
        try folder.setResourceValues(options)
    }
    var available: Int64? {
        (try? FileManager.default.attributesOfFileSystem(forPath: root.path)[.systemFreeSize] as? NSNumber)?.int64Value
    }
    var usage: Int64 {
        ([database] + files).reduce(0) { total,url in
            total + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }
    private func connection<T>(_ perform: (OpaquePointer) throws -> T) throws -> T {
        try prepare()
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        guard sqlite3_open(database.path, &handle) == SQLITE_OK, let db = handle else { throw ArchiveError.storage }
        guard sqlite3_exec(db, "PRAGMA synchronous=FULL; PRAGMA secure_delete=ON; CREATE TABLE IF NOT EXISTS snapshot(id INTEGER PRIMARY KEY, payload BLOB NOT NULL);",nil,nil,nil) == SQLITE_OK else { throw ArchiveError.storage }
        return try perform(db)
    }
    func read() throws -> Data? {
        try connection { db in
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(db,"SELECT payload FROM snapshot WHERE id=1",-1,&statement,nil) == SQLITE_OK else { throw ArchiveError.damaged }
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { return nil }
            guard result == SQLITE_ROW, let pointer = sqlite3_column_blob(statement,0) else { throw ArchiveError.damaged }
            return try Self.open(Data(bytes:pointer,count:Int(sqlite3_column_bytes(statement,0))))
        }
    }
    func write(_ data: Data) throws {
        let value = Self.seal(data)
        try connection { db in
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(db,"INSERT OR REPLACE INTO snapshot(id,payload) VALUES(1,?)",-1,&statement,nil) == SQLITE_OK else { throw ArchiveError.storage }
            try value.withUnsafeBytes { p in
                guard sqlite3_bind_blob(statement,1,p.baseAddress,Int32(p.count),nil) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE else { throw ArchiveError.storage }
                sqlite3_clear_bindings(statement)
            }
        }
    }
    static func seal(_ data: Data) -> Data {
        Data("CC02".utf8) + Data(SHA256.hash(data:data)) + data
    }
    static func open(_ data: Data) throws -> Data {
        guard data.count > 36, data.prefix(4) == Data("CC02".utf8) else { throw ArchiveError.invalid }
        let body = Data(data.dropFirst(36))
        guard Data(SHA256.hash(data:body)) == data[4..<36] else { throw ArchiveError.damaged }
        return body
    }
    @discardableResult func saveCopy(_ data: Data) throws -> URL {
        try prepare()
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        let url = backups.appendingPathComponent("\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString).campuscare")
        try Self.seal(data).write(to:url, options:[.atomic,.completeFileProtection])
        guard try Self.open(Data(contentsOf:url)) == data else { throw ArchiveError.damaged }
        return url
    }
}

struct SleepSpan: Codable, Equatable {
    var start: Date
    var end: Date
    var stage: String
}

struct WatchEntry: Codable, Equatable, Identifiable {
    var id = UUID()
    var owner: String
    var device: String
    var source: String
    var captured: Date
    var zone: String
    var day: String
    var modified: Date
    var version = 1
    var received: Date?
    var days = 30
    var goals: DailyGoals
    var values: [String:Double]
    var cupDelta: Int?
    var valid: Bool {
        (1...365).contains(days) && version > 0 && goals.valid && !device.isEmpty &&
        !owner.isEmpty && day.count == 10 && !values.isEmpty &&
        values.values.allSatisfy { $0.isFinite && abs($0) < 10000000 }
    }
    var key: String { "\(device)/\(id.uuidString)/\(version)" }
    var deadline: Date? { received?.addingTimeInterval(Double(days) * 86400) }
    func canRemove(at date: Date, sending: Bool = false) -> Bool {
        valid && !sending && deadline.map { date >= $0 } == true
    }
    mutating func acknowledge(version accepted: Int, at date: Date) {
        guard accepted == version, received == nil else { return }
        received = date
    }
    mutating func revise(_ fields: [String: Double], at date: Date) {
        guard fields != values else { return }
        modified = date
        values = fields
        version += 1
        received = nil
    }
    static func dayKey(_ date: Date, zone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year,.month,.day], from:date)
        return String(format:"%04d-%02d-%02d",parts.year!,parts.month!,parts.day!)
    }
    static func localID(_ key: String) -> String {
        if let value = UserDefaults.standard.string(forKey:key) { return value }
        let value = UUID().uuidString
        UserDefaults.standard.set(value,forKey:key)
        return value
    }
}

struct WatchLedger: Codable {
    var entries: [String:WatchEntry] = [:]
    var retention = 30
    var policyDate: Date?
    var clockUnsafe: Bool?
    var revisions: [String:DayRevision]?
    var lastSync: Date?
    var snoozed: Date?
    var lastCheck: Date?
    var lastUptime: TimeInterval?
    var pending: [WatchEntry] { entries.values.filter { $0.received == nil }.sorted { $0.modified < $1.modified } }
    func waitingDays(_ now: Date) -> Int {
        guard let oldest = pending.first else { return 0 }
        return max(0, Int(now.timeIntervalSince(oldest.modified)/86400))
    }
    func needsReminder(at now: Date) -> Bool {
        waitingDays(now) >= 7 && now >= (snoozed ?? .distantPast)
    }
    mutating func setRetention(_ days: Int) {
        guard (1...365).contains(days) else { return }
        retention = days
        for key in entries.keys { entries[key]?.days = days }
    }
    mutating func acknowledge(_ key: String, at date: Date) {
        guard let item = entries[key], item.received == nil else { return }
        entries[key]?.acknowledge(version:item.version, at:date)
        lastSync = max(date,lastSync ?? .distantPast)
    }
    mutating func clean(_ now: Date, uptime: TimeInterval, sending: Set<String> = []) {
        defer { lastCheck = now; lastUptime = uptime }
        if let lastCheck, let lastUptime {
            let gap = now.timeIntervalSince(lastCheck)
            if gap < 0 || (uptime >= lastUptime && abs(gap - (uptime-lastUptime)) > 300) {
                clockUnsafe = true
                snoozed = nil
                return
            }
        }
        guard clockUnsafe != true else { return }
        entries = entries.filter { !$0.value.canRemove(at: now, sending:sending.contains($0.key)) }
    }
}

struct DayRevision: Codable, Equatable {
    let day: String
    let version: Int
    let stamp: Int
    let water: Int?
    let sleep: Int?
    var token: String { "\(day)/\(version)/\(stamp)" }
    var valid: Bool { day.count == 10 && version > 0 && stamp > 0 && (0...500).contains(water ?? 0) && (0...1440).contains(sleep ?? 0) }
}
