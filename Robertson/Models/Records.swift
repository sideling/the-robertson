import Foundation
import SwiftData

/// One row per Oura day (the WAKE date for sleep/readiness). Your long-term history.
@Model
final class DaySummary {
    @Attribute(.unique) var day: String   // "YYYY-MM-DD"
    var readiness: Int?
    var sleepScore: Int?
    var activityScore: Int?
    var steps: Int?
    var temperatureDeviation: Double?
    var lowestHeartRate: Int?
    var averageHRV: Int?
    var totalSleepSeconds: Int?
    var deepSleepSeconds: Int?
    var remSleepSeconds: Int?
    var lightSleepSeconds: Int?
    var sleepEfficiency: Int?

    init(day: String) { self.day = day }

    var date: Date? { DaySummary.dayFormatter.date(from: day) }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

/// Individual heart-rate readings (roughly every 5 minutes while worn).
@Model
final class HeartRateSample {
    @Attribute(.unique) var timestamp: Date
    var bpm: Int
    var source: String   // awake, rest, sleep, session, workout, live

    init(timestamp: Date, bpm: Int, source: String) {
        self.timestamp = timestamp
        self.bpm = bpm
        self.source = source
    }
}
