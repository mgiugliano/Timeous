import AppKit
import SwiftData
import SwiftUI

@MainActor
final class AppCoordinator: ObservableObject {
    let container: ModelContainer
    let appState: AppState
    let nudgeController: NudgePanelController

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
            // Fallback to in-memory store if persistent container cannot be opened (e.g. test sandbox edge case)
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            self.container = try! ModelContainer(for: schema, configurations: [fallback])
        }
        self.appState = AppState(modelContext: container.mainContext)
        self.nudgeController = NudgePanelController()

        self.appState.onShowNudgeHUD = { [weak self] in
            guard let self else { return }
            self.nudgeController.show(appState: self.appState)
        }
        self.appState.onHideNudgeHUD = { [weak self] in
            self?.nudgeController.hide()
        }
    }
}

@main
struct TimeousApp: App {
    @StateObject private var coordinator = AppCoordinator()
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some Scene {
        Window("Timeous Planner", id: "planner") {
            PlannerWindowView(appState: coordinator.appState)
                .task {
                    wireWindowHandlers()
                    await coordinator.appState.bootstrap()
                }
                .onOpenURL { url in
                    wireWindowHandlers()
                    coordinator.appState.handleDeepLink(url)
                }
        }
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Plan Ahead") {
                    coordinator.appState.generateAheadPlan()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])

                Button("Sync Calendars & Reminders") {
                    Task { await coordinator.appState.refreshAll(triggerAI: true, showSyncReport: true) }
                }
                .keyboardShortcut("r", modifiers: [.command])

                Button("Suggest Task for Free Slot Now") {
                    coordinator.appState.evaluateProactiveNudge(force: true)
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            }
        }

        MenuBarExtra {
            MenuBarView(
                appState: coordinator.appState,
                focusManager: coordinator.appState.focusManager,
                openPlanner: {
                    wireWindowHandlers()
                    openPlannerWindow()
                },
                openSettings: {
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }
            )
            .task {
                wireWindowHandlers()
            }
        } label: {
            MenuBarLabelView(focusManager: coordinator.appState.focusManager)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(appState: coordinator.appState)
        }
    }

    private func wireWindowHandlers() {
        coordinator.appState.onOpenPlannerWindow = {
            openPlannerWindow()
        }
    }

    private func openPlannerWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "planner")
    }
}

private struct MenuBarLabelView: View {
    @ObservedObject var focusManager: FocusSessionManager

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: focusManager.isActive ? "timer" : "clock.badge.checkmark")
            if let countdown = focusManager.menuBarCountdownText {
                Text(countdown)
                    .monospacedDigit()
            }
        }
    }
}
