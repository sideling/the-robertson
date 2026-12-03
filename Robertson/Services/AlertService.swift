import Foundation
import SwiftData
import UserNotifications

/// Compares the newest day against your own 30-day baseline and sends a local notification
/// when something stands out. Rules are deliberately simple; tune the thresholds to taste.
@MainActor
enum AlertService {
    static let enabledKey = "alertsEnabled"
    private static let lastAlertedDayKey = "lastAlertedDay"

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func evaluate(context: ModelContext) throws {
        guard UserDefaults.standard.bool(forKey: enabledKey) else { return }

        var descriptor = FetchDescriptor<DaySummary>(sortBy: [SortDescriptor(\.day, order: .reverse)])
        descriptor.fetchLimit = 31
        let days = try context.fetch(descriptor)
        guard let today = days.first, today.readiness != nil else { return }
        guard UserDefaults.standard.string(forKey: lastAlertedDayKey) != today.day else { return }

        let findings = insights(today: today, history: Array(days.dropFirst()))
        guard !findings.isEmpty else { return }

        let content = UNMutableNotificationContent()
        content.title = "Oura check-in"
        content.body = findings.joined(separator: " ")
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "oura-\(today.day)", content: content, trigger: nil)
        )
        UserDefaults.standard.set(today.day, forKey: lastAlertedDayKey)
    }

    /// Plain-English findings for a day. Also used on the dashboard.
    static func insights(today: DaySummary, history: [DaySummary]) -> [String] {
        var out: [String] = []
        let baselineHR = average(history.compactMap(\.lowestHeartRate))
        let baselineHRV = average(history.compactMap(\.averageHRV))

        if let r = today.readiness, r < 65 {
            out.append("Readiness is low (\(r)); consider an easy day.")
        }
        if let hr = today.lowestHeartRate, let base = baselineHR, Double(hr) >= base + 5 {
            out.append("Resting HR \(hr) bpm is \(Int(Double(hr) - base)) above your usual.")
        }
        if let hrv = today.averageHRV, let base = baselineHRV, Double(hrv) <= base * 0.8 {
            out.append("HRV \(hrv) ms is well below your usual \(Int(base)) ms.")
        }
        if let t = today.temperatureDeviation, t >= 0.5 {
            out.append(String(format: "Body temperature is up %.1f°C; watch for illness.", t))
        }
        if let s = today.sleepScore, s < 60 {
            out.append("Sleep score was \(s); aim for an earlier night.")
        }
        return out
    }

    private static func average(_ values: [Int]) -> Double? {
        values.count >= 7 ? Double(values.reduce(0, +)) / Double(values.count) : nil
    }
}
