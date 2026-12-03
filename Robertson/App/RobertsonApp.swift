import SwiftUI
import SwiftData
import BackgroundTasks

@main
struct RobertsonApp: App {
    static let refreshTaskID = "com.sideling.robertson.refresh"

    /// One shared store so the UI and background refresh write to the same database.
    static let container: ModelContainer = {
        do {
            return try ModelContainer(for: DaySummary.self, HeartRateSample.self)
        } catch {
            fatalError("Could not open the local database: \(error)")
        }
    }()

    @Environment(\.scenePhase) private var scenePhase

    init() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskID, using: nil) { task in
            Self.handleBackgroundRefresh(task as! BGAppRefreshTask)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(Self.container)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { Self.scheduleBackgroundRefresh() }
        }
    }

    // MARK: - Background refresh (sync + alerts)

    static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60) // iOS decides the real time
        try? BGTaskScheduler.shared.submit(request)
    }

    static func handleBackgroundRefresh(_ task: BGAppRefreshTask) {
        scheduleBackgroundRefresh()
        let work = Task { @MainActor in
            do {
                let context = container.mainContext
                try await SyncService(context: context).sync()
                try AlertService.evaluate(context: context)
                task.setTaskCompleted(success: true)
            } catch {
                task.setTaskCompleted(success: false)
            }
        }
        task.expirationHandler = { work.cancel() }
    }
}
