import SwiftData
import SwiftUI

@MainActor
final class iOSAppCoordinator: ObservableObject {
    let container: ModelContainer
    let appState: iOSAppState

    init() {
        let schema = Schema([
            TaskMetadata.self,
            ScheduledSlot.self,
            Habit.self,
            FeedbackEvent.self,
            RoutineProfile.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            self.container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            self.container = try! ModelContainer(for: schema, configurations: [fallback])
        }
        self.appState = iOSAppState(modelContext: container.mainContext)
    }
}

@main
struct TimeousiOSApp: App {
    @StateObject private var coordinator = iOSAppCoordinator()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootNavigationView(appState: coordinator.appState, focusManager: coordinator.appState.focusManager)
                .preferredColorScheme(coordinator.appState.profile.appTheme.colorScheme)
                .task {
                    await coordinator.appState.bootstrap()
                }
                .onOpenURL { url in
                    coordinator.appState.handleDeepLink(url)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        Task {
                            await coordinator.appState.refreshAll(triggerAI: false, showSyncReport: false)
                        }
                    }
                }
        }
    }
}
