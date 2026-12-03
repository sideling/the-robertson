import SwiftUI
import SwiftData
import Charts

struct TrendsView: View {
    @Query(sort: \DaySummary.day) private var allDays: [DaySummary]
    @State private var range = 30

    private var days: [DaySummary] { Array(allDays.suffix(range)) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Picker("Range", selection: $range) {
                        Text("7 days").tag(7)
                        Text("30 days").tag(30)
                        Text("90 days").tag(90)
                        Text("1 year").tag(365)
                    }
                    .pickerStyle(.segmented)

                    TrendChart(title: "Readiness", days: days, color: .teal) { $0.readiness.map(Double.init) }
                    TrendChart(title: "Sleep score", days: days, color: .indigo) { $0.sleepScore.map(Double.init) }
                    TrendChart(title: "Lowest heart rate (bpm)", days: days, color: .red) { $0.lowestHeartRate.map(Double.init) }
                    TrendChart(title: "HRV (ms)", days: days, color: .green) { $0.averageHRV.map(Double.init) }
                    TrendChart(title: "Hours slept", days: days, color: .purple) { $0.totalSleepSeconds.map { Double($0) / 3600 } }
                    TrendChart(title: "Steps", days: days, color: .orange) { $0.steps.map(Double.init) }
                }
                .padding()
            }
            .navigationTitle("Trends")
        }
    }
}

private struct TrendChart: View {
    let title: String
    let days: [DaySummary]
    let color: Color
    let value: (DaySummary) -> Double?

    private struct Point: Identifiable { let date: Date; let value: Double; var id: Date { date } }

    private var points: [Point] {
        days.compactMap { d in
            guard let date = d.date, let v = value(d) else { return nil }
            return Point(date: date, value: v)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if !points.isEmpty {
                    let avg = points.map(\.value).reduce(0, +) / Double(points.count)
                    Text("avg \(avg, specifier: avg < 20 ? "%.1f" : "%.0f")").font(.caption).foregroundStyle(.secondary)
                }
            }
            if points.isEmpty {
                Text("No data in this range").font(.caption).foregroundStyle(.secondary)
            } else {
                Chart(points) { point in
                    LineMark(x: .value("Day", point.date, unit: .day), y: .value(title, point.value))
                        .foregroundStyle(color)
                        .interpolationMethod(.monotone)
                    if points.count <= 31 {
                        PointMark(x: .value("Day", point.date, unit: .day), y: .value(title, point.value))
                            .foregroundStyle(color)
                            .symbolSize(20)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 150)
            }
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }
}
