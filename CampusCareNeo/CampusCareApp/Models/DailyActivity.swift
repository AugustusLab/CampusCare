import Foundation

struct DailyActivity: Codable {
    var steps: Int?
    var wristSnapshots: [SensorDay]?
    var watchPoints: [SensorDay]?
    var zeppPoints: [SensorDay]?
    var zepp: SensorDay?
    var apple: SensorDay?
    var water: Int?
    var receivedCups: Set<UUID> = []

    mutating func addCup(_ id: UUID, delta: Int = 1, previousWater: Int) {
        if receivedCups.insert(id).inserted {
            water = max(0, (water ?? previousWater) + delta)
        }
    }

    static func key(_ date: Date) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }
}

struct SensorDay: Codable, Equatable {
    var captured: Date
    var steps: Int?
    var pulse: Int?
    var oxygen: Int?
    var sleep: Int?
    var stress: Int?
    var calories: Int?
    var distance: Int?
    var exercise: Int?
    var stages: [SleepSpan]?
    var pulseSum: Double?
    var pulseCount: Int?
    var standMinutes: Double?
    var rest: Double?
    var hrv: Double?
    var resp: Double?
    var wrist: Double?
}
