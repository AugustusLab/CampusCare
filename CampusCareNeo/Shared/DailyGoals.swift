import Foundation

struct DailyGoals: Codable, Equatable {
    var steps = 8000
    var cups = 8
    var milliliters = 250
    var sleepMinutes = 480
    var exerciseMinutes = 30

    var valid: Bool {
        (500...60000).contains(steps) && (1...24).contains(cups)
        && (50...1000).contains(milliliters) && (60...960).contains(sleepMinutes)
        && (5...300).contains(exerciseMinutes) && exerciseMinutes.isMultiple(of: 5)
    }
    var sleepHours: Double { Double(sleepMinutes) / 60 }
    var volume: Int { cups * milliliters }

    static func unpack(_ data: Data?) -> Self? {
        guard let data, let goals = try? JSONDecoder().decode(Self.self, from: data),
              goals.valid else { return nil }
        return goals
    }
}
