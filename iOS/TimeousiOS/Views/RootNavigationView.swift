import SwiftUI

enum iPadSidebarTab: String, CaseIterable, Identifiable {
    case tasks = "Tasks"
    case focus = "Focus"
    case habits = "Habits"
    case settings = "Settings"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .tasks: "checklist"
        case .focus: "timer"
        case .habits: "heart.fill"
        case .settings: "gearshape"
        }
    }
}

struct RootNavigationView: View {
    @ObservedObject var appState: iOSAppState
    @ObservedObject var focusManager: FocusSessionManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var selectedPhoneTab: Int = 0
    @State private var selectedPadSidebar: iPadSidebarTab = .tasks
    @State private var anchorDate: Date = Calendar.current.startOfDay(for: Date())
    @State private var viewMode: iOSCalendarViewMode = .threeDays

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                iPadSplitWorkspace
            } else {
                iPhoneTabWorkspace
            }
        }
        .sheet(isPresented: $appState.showOnboarding) {
            iOSOnboardingView(appState: appState)
                .preferredColorScheme(appState.profile.appTheme.colorScheme)
        }
        .sheet(item: $appState.inspectedReminder) { reminder in
            NavigationStack {
                iOSTaskInspectorView(appState: appState, reminder: reminder)
            }
            .preferredColorScheme(appState.profile.appTheme.colorScheme)
        }
    }

    // MARK: - iPhone Layout (5-Tab Bar)

    private var iPhoneTabWorkspace: some View {
        TabView(selection: $selectedPhoneTab) {
            NavigationStack {
                iOSCalendarView(appState: appState, anchorDate: $anchorDate, viewMode: $viewMode)
            }
            .tabItem { Label("Calendar", systemImage: "calendar") }
            .tag(0)

            NavigationStack {
                iOSTasksView(appState: appState)
            }
            .tabItem { Label("Tasks", systemImage: "checklist") }
            .tag(1)

            NavigationStack {
                iOSFocusView(appState: appState, focusManager: focusManager)
            }
            .tabItem {
                Label(
                    focusManager.isActive ? (focusManager.menuBarCountdownText ?? "Focus") : "Focus",
                    systemImage: focusManager.isActive ? "timer" : "bolt.badge.clock"
                )
            }
            .tag(2)

            NavigationStack {
                iOSHabitsView(appState: appState)
            }
            .tabItem { Label("Habits", systemImage: "heart.fill") }
            .tag(3)

            NavigationStack {
                iOSSettingsView(appState: appState)
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
            .tag(4)
        }
    }

    // MARK: - iPad Layout (Side-by-Side Split Workspace)

    private var iPadSplitWorkspace: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                Picker("Sidebar", selection: $selectedPadSidebar) {
                    ForEach(iPadSidebarTab.allCases) { tab in
                        Image(systemName: tab.symbolName).tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                Divider()

                switch selectedPadSidebar {
                case .tasks:
                    iOSTasksView(appState: appState, embeddedInSplit: true)
                case .focus:
                    iOSFocusView(appState: appState, focusManager: focusManager, embeddedInSplit: true)
                case .habits:
                    iOSHabitsView(appState: appState, embeddedInSplit: true)
                case .settings:
                    iOSSettingsView(appState: appState, embeddedInSplit: true)
                }
            }
            .navigationTitle(selectedPadSidebar.rawValue)
            .navigationBarTitleDisplayMode(.inline)
        } detail: {
            NavigationStack {
                iOSCalendarView(appState: appState, anchorDate: $anchorDate, viewMode: $viewMode)
            }
        }
        .navigationSplitViewStyle(.balanced)
    }
}
