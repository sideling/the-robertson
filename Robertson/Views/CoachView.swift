import SwiftUI
import SwiftData

struct CoachView: View {
    @Query(sort: \DaySummary.day, order: .reverse) private var days: [DaySummary]
    @Query(DashboardView.recentHeartRate) private var heartRate: [HeartRateSample]

    @State private var turns: [CoachService.Turn] = []
    @State private var draft = ""
    @State private var thinking = false
    @State private var errorMessage: String?

    private let suggestions = [
        "How recovered am I today?",
        "Why was my sleep worse this week?",
        "Should I train hard today?",
        "What's trending in my resting heart rate?",
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if turns.isEmpty {
                                Text("Ask anything about your Oura data.").foregroundStyle(.secondary)
                                ForEach(suggestions, id: \.self) { s in
                                    Button(s) { send(s) }.buttonStyle(.bordered)
                                }
                            }
                            ForEach(turns) { turn in
                                Bubble(turn: turn).id(turn.id)
                            }
                            if thinking { ProgressView().padding(.leading) }
                            if let errorMessage {
                                Text(errorMessage).font(.footnote).foregroundStyle(.red)
                            }
                        }
                        .padding()
                    }
                    .onChange(of: turns) { _, new in
                        if let last = new.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                    }
                }

                HStack {
                    TextField("Ask your coach…", text: $draft, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...4)
                    Button { send(draft) } label: { Image(systemName: "arrow.up.circle.fill").font(.title) }
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || thinking)
                }
                .padding()
            }
            .navigationTitle("Coach")
            .toolbar {
                if !turns.isEmpty { Button("New chat") { turns = []; errorMessage = nil } }
            }
        }
    }

    private func send(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        let history = turns
        turns.append(.init(role: .user, text: question))
        draft = ""
        thinking = true
        errorMessage = nil

        let context = CoachService.context(from: Array(days.prefix(30)), latestHeartRate: heartRate.first)
        Task {
            defer { thinking = false }
            do {
                let answer = try await CoachService().ask(history: history, question: question, dataContext: context)
                turns.append(.init(role: .assistant, text: answer))
            } catch {
                errorMessage = error.localizedDescription
                turns.removeLast()
                draft = question
            }
        }
    }
}

private struct Bubble: View {
    let turn: CoachService.Turn
    var body: some View {
        HStack {
            if turn.role == .user { Spacer(minLength: 40) }
            Text(LocalizedStringKey(turn.text))   // renders basic markdown
                .padding(12)
                .background(turn.role == .user ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 14))
                .textSelection(.enabled)
            if turn.role == .assistant { Spacer(minLength: 40) }
        }
    }
}
