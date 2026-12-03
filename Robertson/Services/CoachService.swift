import Foundation

/// AI coach: answers questions about your Oura data using the Claude API (Messages API over HTTP;
/// there is no official Swift SDK). Your recent data is sent along with each question.
struct CoachService {
    struct Turn: Identifiable, Equatable {
        enum Role: String { case user, assistant }
        let id = UUID()
        let role: Role
        let text: String
    }

    private let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    private let model = "claude-opus-5-5"

    private static let systemPrompt = """
    You are a friendly, practical health and recovery coach for one person who wears an Oura ring.
    You are given their recent Oura data as a table. Answer using that data: cite specific days and numbers, \
    compare against their own baseline rather than population norms, and keep answers short enough to read on a phone. \
    You are not a doctor: for symptoms or readings that could signal illness, say so plainly and suggest seeing a professional.
    """

    /// - Parameters:
    ///   - history: earlier turns in this chat (oldest first)
    ///   - question: the new question
    ///   - dataContext: a text table of recent days, built by `Self.context(from:)`
    func ask(history: [Turn], question: String, dataContext: String) async throws -> String {
        guard let apiKey = Keychain.get(SecretKey.anthropicAPIKey), !apiKey.isEmpty else {
            throw CoachError.missingAPIKey
        }

        // The data goes in the first user message so it stays at the front and can be cached.
        var messages: [[String: Any]] = []
        let all = history + [Turn(role: .user, text: question)]
        for (index, turn) in all.enumerated() {
            let text = index == 0 ? "My recent Oura data:\n\(dataContext)\n\n\(turn.text)" : turn.text
            messages.append(["role": turn.role.rawValue, "content": text])
        }

        let body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "system": Self.systemPrompt,
            "messages": messages,
            "output_config": ["effort": "medium"],
            "cache_control": ["type": "ephemeral"],
            // If the model declines, the API retries on a fallback model automatically.
            "fallbacks": "default",
        ]

        var request = URLRequest(url: endpoint, timeoutInterval: 300)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1

        struct APIError: Decodable { struct Inner: Decodable { let message: String }; let error: Inner }
        guard status == 200 else {
            let message = (try? JSONDecoder().decode(APIError.self, from: data))?.error.message
            throw CoachError.http(status, message ?? String(data: data, encoding: .utf8) ?? "")
        }

        struct Block: Decodable { let type: String; let text: String? }
        struct Reply: Decodable { let content: [Block]; let stop_reason: String? }
        let reply = try JSONDecoder().decode(Reply.self, from: data)

        if reply.stop_reason == "refusal" { throw CoachError.refused }
        let text = reply.content.filter { $0.type == "text" }.compactMap(\.text).joined()
        if reply.stop_reason == "max_tokens" { return text + "\n\n(Answer was cut off.)" }
        return text
    }

    /// Builds a compact table of recent days for the model.
    static func context(from days: [DaySummary], latestHeartRate: HeartRateSample?) -> String {
        var lines = ["day | readiness | sleep | activity | steps | lowest HR | HRV ms | sleep h | deep min | REM min | temp °C"]
        for d in days.sorted(by: { $0.day < $1.day }) {
            func v(_ x: Int?) -> String { x.map(String.init) ?? "-" }
            let hours = d.totalSleepSeconds.map { String(format: "%.1f", Double($0) / 3600) } ?? "-"
            let deep = d.deepSleepSeconds.map { String($0 / 60) } ?? "-"
            let rem = d.remSleepSeconds.map { String($0 / 60) } ?? "-"
            let temp = d.temperatureDeviation.map { String(format: "%+.2f", $0) } ?? "-"
            lines.append("\(d.day) | \(v(d.readiness)) | \(v(d.sleepScore)) | \(v(d.activityScore)) | \(v(d.steps)) | \(v(d.lowestHeartRate)) | \(v(d.averageHRV)) | \(hours) | \(deep) | \(rem) | \(temp)")
        }
        if let hr = latestHeartRate {
            lines.append("\nLatest heart rate: \(hr.bpm) bpm (\(hr.source)) at \(hr.timestamp.formatted(date: .abbreviated, time: .shortened))")
        }
        return lines.joined(separator: "\n")
    }
}

enum CoachError: LocalizedError {
    case missingAPIKey, refused
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey: "Add your Anthropic API key in Settings to use the coach."
        case .refused: "The coach couldn't answer that one. Try rephrasing."
        case .http(let code, let message): "Claude API error \(code): \(message.prefix(200))"
        }
    }
}
