import Foundation

/// Thin client for the Oura v2 API (https://cloud.ouraring.com/v2/docs).
struct OuraClient {
    private let base = URL(string: "https://api.ouraring.com/v2/usercollection/")!

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    // MARK: - Endpoints

    func dailyReadiness(from: String, to: String) async throws -> [DailyReadiness] {
        try await fetchAll("daily_readiness", ["start_date": from, "end_date": to])
    }

    func dailySleep(from: String, to: String) async throws -> [DailySleep] {
        try await fetchAll("daily_sleep", ["start_date": from, "end_date": to])
    }

    func dailyActivity(from: String, to: String) async throws -> [DailyActivity] {
        try await fetchAll("daily_activity", ["start_date": from, "end_date": to])
    }

    func sleepPeriods(from: String, to: String) async throws -> [SleepPeriod] {
        try await fetchAll("sleep", ["start_date": from, "end_date": to])
    }

    /// Oura limits heart-rate requests to 30 days per call, so callers should chunk long windows.
    func heartRate(from: Date, to: Date) async throws -> [HeartRateReading] {
        let iso = ISO8601DateFormatter()
        return try await fetchAll("heartrate", ["start_datetime": iso.string(from: from), "end_datetime": iso.string(from: to)])
    }

    // MARK: - Paging

    private struct Page<T: Decodable>: Decodable {
        let data: [T]
        let nextToken: String?
    }

    private func fetchAll<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> [T] {
        var results: [T] = []
        var nextToken: String?
        repeat {
            var components = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
            var items = query.map { URLQueryItem(name: $0.key, value: $0.value) }
            if let nextToken { items.append(.init(name: "next_token", value: nextToken)) }
            components.queryItems = items

            var request = URLRequest(url: components.url!)
            let token = try await OuraAuth.shared.validAccessToken()
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            guard status == 200 else { throw OuraError.http(status, String(data: data, encoding: .utf8) ?? "") }

            let page = try decoder.decode(Page<T>.self, from: data)
            results += page.data
            nextToken = page.nextToken
        } while nextToken != nil
        return results
    }
}

// MARK: - Response models (only the fields this app uses)

struct DailyReadiness: Decodable {
    let day: String
    let score: Int?
    let temperatureDeviation: Double?
}

struct DailySleep: Decodable {
    let day: String
    let score: Int?
}

struct DailyActivity: Decodable {
    let day: String
    let score: Int?
    let steps: Int?
}

struct SleepPeriod: Decodable {
    let day: String
    let type: String?                 // "long_sleep" is the main night
    let lowestHeartRate: Int?
    let averageHrv: Int?
    let totalSleepDuration: Int?
    let deepSleepDuration: Int?
    let remSleepDuration: Int?
    let lightSleepDuration: Int?
    let efficiency: Int?
}

struct HeartRateReading: Decodable {
    let timestamp: String
    let bpm: Int
    let source: String

    var date: Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: timestamp) ?? ISO8601DateFormatter().date(from: timestamp)
    }
}
