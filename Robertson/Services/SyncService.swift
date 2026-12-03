import Foundation
import SwiftData

/// Pulls Oura data and stores it locally, so your history is kept on your phone.
@MainActor
struct SyncService {
    let context: ModelContext
    private let client = OuraClient()

    private static let lastSyncKey = "lastSuccessfulSync"

    static var lastSync: Date? { UserDefaults.standard.object(forKey: lastSyncKey) as? Date }

    func sync() async throws {
        // Refresh the token once up front so the parallel requests below don't each try to
        // spend the single-use refresh token at the same time.
        _ = try await OuraAuth.shared.validAccessToken()

        let now = Date()
        let calendar = Calendar.current
        // First run backfills a year of daily data; later runs re-pull a few days so late syncs are caught.
        let firstRun = Self.lastSync == nil
        let dailyStart = calendar.date(byAdding: .day, value: firstRun ? -365 : -4, to: now)!
        let hrStart = firstRun ? calendar.date(byAdding: .day, value: -14, to: now)!
                               : max(calendar.date(byAdding: .day, value: -2, to: now)!, Self.lastSync!.addingTimeInterval(-6 * 3600))

        let from = DaySummary.dayFormatter.string(from: dailyStart)
        let to = DaySummary.dayFormatter.string(from: calendar.date(byAdding: .day, value: 1, to: now)!)

        async let readiness = client.dailyReadiness(from: from, to: to)
        async let sleep = client.dailySleep(from: from, to: to)
        async let activity = client.dailyActivity(from: from, to: to)
        async let periods = client.sleepPeriods(from: from, to: to)

        for r in try await readiness {
            let row = summary(for: r.day)
            row.readiness = r.score
            row.temperatureDeviation = r.temperatureDeviation
        }
        for s in try await sleep { summary(for: s.day).sleepScore = s.score }
        for a in try await activity {
            let row = summary(for: a.day)
            row.activityScore = a.score
            row.steps = a.steps
        }
        for p in try await periods where p.type == "long_sleep" {
            let row = summary(for: p.day)
            row.lowestHeartRate = p.lowestHeartRate
            row.averageHRV = p.averageHrv
            row.totalSleepSeconds = p.totalSleepDuration
            row.deepSleepSeconds = p.deepSleepDuration
            row.remSleepSeconds = p.remSleepDuration
            row.lightSleepSeconds = p.lightSleepDuration
            row.sleepEfficiency = p.efficiency
        }

        // Heart rate in ≤30-day chunks (Oura's limit per request).
        var chunkStart = hrStart
        while chunkStart < now {
            let chunkEnd = min(calendar.date(byAdding: .day, value: 30, to: chunkStart)!, now)
            for reading in try await client.heartRate(from: chunkStart, to: chunkEnd) {
                guard let date = reading.date else { continue }
                // @Attribute(.unique) makes this an upsert on timestamp.
                context.insert(HeartRateSample(timestamp: date, bpm: reading.bpm, source: reading.source))
            }
            chunkStart = chunkEnd
        }

        try context.save()
        UserDefaults.standard.set(now, forKey: Self.lastSyncKey)
    }

    /// Finds the row for a day, creating it if needed.
    private func summary(for day: String) -> DaySummary {
        let descriptor = FetchDescriptor<DaySummary>(predicate: #Predicate { $0.day == day })
        if let existing = try? context.fetch(descriptor).first { return existing }
        let row = DaySummary(day: day)
        context.insert(row)
        return row
    }
}
