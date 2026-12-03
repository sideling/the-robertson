import SwiftUI
import SwiftData
import Charts

struct DashboardView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \DaySummary.day, order: .reverse) private var days: [DaySummary]
    @Query(DashboardView.recentHeartRate) private var heartRate: [HeartRateSample]

    static var recentHeartRate: FetchDescriptor<HeartRateSample> {
        var d = FetchDescriptor<HeartRateSample>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        d.fetchLimit = 600   // ~2 days of readings is plenty for this screen
        return d
    }

    @State private var syncing = false
    @State private var errorMessage: String?

    private var today: DaySummary? { days.first }
    private var last24h: [HeartRateSample] {
        let cutoff = Date().addingTimeInterval(-24 * 3600)
        return heartRate.prefix(while: { $0.timestamp >= cutoff }).reversed()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let errorMessage {
                        Text(errorMessage).font(.footnote).foregroundStyle(.red)
                    }

                    if let today {
                        Text(dayLabel(today.day)).font(.subheadline).foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            ScoreTile(title: "Readiness", value: today.readiness, tint: .teal)
                            ScoreTile(title: "Sleep", value: today.sleepScore, tint: .indigo)
                            ScoreTile(title: "Activity", value: today.activityScore, tint: .orange)
                        }

                        let findings = AlertService.insights(today: today, history: Array(days.dropFirst().prefix(30)))
                        if !findings.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Label("Worth noting", systemImage: "exclamationmark.circle").font(.headline)
                                ForEach(findings, id: \.self) { Text("• \($0)").font(.subheadline) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .background(.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
                        }

                        HStack(spacing: 12) {
                            StatTile(title: "Lowest HR", value: today.lowestHeartRate.map { "\($0) bpm" })
                            StatTile(title: "HRV", value: today.averageHRV.map { "\($0) ms" })
                            StatTile(title: "Slept", value: today.totalSleepSeconds.map { String(format: "%.1f h", Double($0) / 3600) })
                        }
                    } else {
                        ContentUnavailableView("No data yet",
                                               systemImage: "circle.dashed",
                                               description: Text("Connect Oura in Settings, then pull down to sync."))
                    }

                    heartRateCard
                }
                .padding()
            }
            .navigationTitle("Today")
            .refreshable { await sync() }
            .task {
                // Auto-sync on open if connected and the last sync is over 15 minutes old.
                let stale = SyncService.lastSync.map { Date().timeIntervalSince($0) > 900 } ?? true
                if OuraAuth.shared.isConnected && stale { await sync() }
            }
        }
    }

    private var heartRateCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Heart rate", systemImage: "heart.fill").font(.headline).foregroundStyle(.red)
                Spacer()
                if let latest = heartRate.first {
                    Text("\(latest.bpm) bpm").font(.title3.bold())
                }
            }
            if let latest = heartRate.first {
                Text("Last reading \(latest.timestamp.formatted(.relative(presentation: .named))) (\(latest.source)). Open the Oura app to sync newer data.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !last24h.isEmpty {
                Chart(last24h) { sample in
                    LineMark(x: .value("Time", sample.timestamp), y: .value("bpm", sample.bpm))
                        .foregroundStyle(.red)
                        .interpolationMethod(.monotone)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 160)
            }
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }

    private func sync() async {
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        do {
            try await SyncService(context: context).sync()
            try AlertService.evaluate(context: context)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func dayLabel(_ day: String) -> String {
        DaySummary.dayFormatter.date(from: day)?.formatted(date: .complete, time: .omitted) ?? day
    }
}

private struct ScoreTile: View {
    let title: String
    let value: Int?
    let tint: Color

    var body: some View {
        VStack(spacing: 6) {
            Gauge(value: Double(value ?? 0), in: 0...100) { EmptyView() } currentValueLabel: {
                Text(value.map(String.init) ?? "–").font(.title2.bold())
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(tint)
            .scaleEffect(1.3)
            .frame(height: 70)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct StatTile: View {
    let title: String
    let value: String?

    var body: some View {
        VStack(spacing: 4) {
            Text(value ?? "–").font(.headline)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }
}
