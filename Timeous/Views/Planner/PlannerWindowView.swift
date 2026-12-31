import SwiftUI

private enum SidebarSection: String, CaseIterable, Identifiable {
    case tasks = "Tasks"
    case habits = "Habits"
    case insights = "Insights"
    var id: String { rawValue }
}

struct PlannerWindowView: View {
    @ObservedObject var appState: AppState

    @State private var sidebarSection: SidebarSection = .tasks
    @State private var searchText: String = ""
    @State private var sortOption: TaskSortOption = .urgency
    @State private var anchorDate: Date = Calendar.current.startOfDay(for: Date())
    @State private var viewMode: CalendarViewMode = .threeDays
    @State private var showInspector: Bool = true

    private var selectedReminder: ReminderSnapshot? {
        guard let id = appState.selectedTaskExternalID else { return nil }
        return appState.reminders.first { $0.externalID == id }
    }

    var body: some View {
        HSplitView {
            sidebarColumn
                .frame(minWidth: 260, idealWidth: 300, maxWidth: 360)

            centerTimelineColumn
                .frame(minWidth: 480, maxWidth: .infinity)

            if showInspector {
                if let selected = selectedReminder {
                    TaskInspectorView(appState: appState, reminder: selected)
                } else {
                    EmptyInspectorView(hasReminders: !appState.reminders.isEmpty)
                }
            }
        }
        .frame(minWidth: 980, minHeight: 620)
        .preferredColorScheme(appState.profile.appTheme.colorScheme)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        anchorDate = viewMode.stepDate(anchorDate, direction: -1)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                }
                .help("Previous \(viewMode.label)")

                Button("Today") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        anchorDate = Calendar.current.startOfDay(for: Date())
                    }
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        anchorDate = viewMode.stepDate(anchorDate, direction: 1)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                }
                .help("Next \(viewMode.label)")

                Picker("View", selection: $viewMode) {
                    ForEach(CalendarViewMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 310)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Button("Plan Today (1 Day)") { appState.generateAheadPlan(horizonDays: 1) }
                    Button("Plan Next 3 Days") { appState.generateAheadPlan(horizonDays: 3) }
                    Button("Plan Work Week (5 Days)") { appState.generateAheadPlan(horizonDays: 5) }
                    Button("Plan Full Week (7 Days)") { appState.generateAheadPlan(horizonDays: 7) }
                    Divider()
                    Button("Plan Next 14 Days") { appState.generateAheadPlan(horizonDays: 14) }
                    Button("Plan Next 30 Days") { appState.generateAheadPlan(horizonDays: 30) }
                } label: {
                    Label("Plan Ahead", systemImage: "wand.and.stars")
                } primaryAction: {
                    appState.generateAheadPlan(horizonDays: appState.profile.defaultPlanningHorizonDays)
                }
                .help("Automatically propose optimal calendar slots for unscheduled Reminders and Habits")

                Button {
                    Task { await appState.runAIAnalysis(includeLocked: false) }
                } label: {
                    if appState.isAnalyzingAI {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("AI Assess", systemImage: "sparkles")
                    }
                }
                .disabled(appState.isAnalyzingAI)
                .help("Assess duration, priority, energy & tags via your OpenAI-compatible API")

                Button {
                    appState.evaluateProactiveNudge(force: true)
                } label: {
                    Label("Suggest Now", systemImage: "bolt.badge.clock")
                }
                .help("Propose a task for the current open slot")

                Button {
                    Task { await appState.refreshAll(triggerAI: false, showSyncReport: true) }
                } label: {
                    if appState.isSyncing {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(appState.isSyncing)
                .help("Sync Apple Calendars & Reminders and show report")

                Menu {
                    ForEach(AppTheme.allCases) { theme in
                        Button {
                            appState.profile.appTheme = theme
                            appState.saveContext()
                            appState.objectWillChange.send()
                        } label: {
                            Label(
                                theme.displayName,
                                systemImage: appState.profile.appTheme == theme ? "checkmark" : theme.symbolName
                            )
                        }
                    }
                } label: {
                    Image(systemName: appState.profile.appTheme.symbolName)
                }
                .help("Switch Theme (System / Light / Dark)")

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showInspector.toggle()
                    }
                } label: {
                    Image(systemName: showInspector ? "sidebar.right" : "sidebar.squares.right")
                }
                .help(showInspector ? "Hide Task Inspector" : "Show Task Inspector")
            }
        }
        .sheet(isPresented: $appState.showOnboarding) {
            OnboardingView(appState: appState)
                .preferredColorScheme(appState.profile.appTheme.colorScheme)
        }
    }

    // MARK: - Left Sidebar

    private var sidebarColumn: some View {
        VStack(spacing: 0) {
            Picker("", selection: $sidebarSection) {
                ForEach(SidebarSection.allCases) { sec in Text(sec.rawValue).tag(sec) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .padding(10)

            Divider()

            switch sidebarSection {
            case .tasks:
                tasksSidebar
            case .habits:
                HabitsView(appState: appState)
            case .insights:
                insightsSidebar
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var tasksSidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField("Filter reminders...", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.caption)
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))

                Menu {
                    ForEach(TaskSortOption.allCases) { opt in
                        Button {
                            sortOption = opt
                        } label: {
                            if sortOption == opt {
                                Label(opt.displayName, systemImage: "checkmark")
                            } else {
                                Text(opt.displayName)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.caption)
                        .padding(6)
                        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Sort reminders (\(sortOption.displayName))")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            HStack {
                Text("Sorted by \(sortOption.displayName)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Text("\(filteredAndSortedReminders.count) tasks")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 4)

            if !appState.eventKit.hasRemindersAccess {
                VStack(spacing: 10) {
                    Image(systemName: "checklist")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Reminders access needed")
                        .font(.headline)
                    Button("Grant Access") {
                        Task { await appState.requestCalendarAndRemindersPermissions() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            } else if filteredAndSortedReminders.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.seal")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(appState.reminders.isEmpty ? "No incomplete reminders in selected lists." : "No reminders match your filter.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            } else if sortOption == .list {
                List(selection: $appState.selectedTaskExternalID) {
                    ForEach(groupedReminders, id: \.listTitle) { group in
                        Section(header: Text("\(group.listTitle) (\(group.items.count))").font(.caption.weight(.semibold))) {
                            ForEach(group.items) { rem in
                                ReminderRowView(
                                    reminder: rem,
                                    metadata: appState.taskMetadataByExternalID[rem.externalID],
                                    scheduledMinutes: appState.scheduledMinutes(for: rem.externalID),
                                    showListBadge: false
                                )
                                .tag(rem.externalID)
                                .draggable(rem.externalID)
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
            } else {
                List(selection: $appState.selectedTaskExternalID) {
                    ForEach(filteredAndSortedReminders) { rem in
                        ReminderRowView(
                            reminder: rem,
                            metadata: appState.taskMetadataByExternalID[rem.externalID],
                            scheduledMinutes: appState.scheduledMinutes(for: rem.externalID),
                            showListBadge: true
                        )
                        .tag(rem.externalID)
                        .draggable(rem.externalID)
                    }
                }
                .listStyle(.sidebar)
            }
        }
    }

    private var insightsSidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Adaptive Learning", systemImage: "brain.head.profile")
                        .font(.headline)
                    let model = appState.adaptiveLearner
                    ForEach(model.learnedInsights(), id: \.self) { line in
                        Text("• \(line)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 6) {
                    Label("Free Slot Status", systemImage: "clock.badge.checkmark")
                        .font(.headline)
                    if let gap = appState.currentFreeGap {
                        Text("Open right now: \(formatDuration(gap.durationMinutes)) free until \(gap.end.formatted(date: .omitted, time: .shortened)).")
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else {
                        Text("Currently busy or outside awake hours.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 6) {
                    Label("Sync Overview", systemImage: "arrow.triangle.2.circlepath")
                        .font(.headline)
                    Text("Watching \(appState.profile.watchedReminderListIDs.count) Reminder list(s) and consolidating \(appState.profile.busyCalendarIDs.count) Calendar(s).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Target calendar: \(appState.profile.timeousCalendarName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
            }
            .padding(12)
        }
    }

    // MARK: - Center Column

    private var centerTimelineColumn: some View {
        VStack(spacing: 0) {
            if !appState.ghostProposals.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "wand.and.stars")
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(appState.ghostProposals.count) proposed block\(appState.ghostProposals.count == 1 ? "" : "s") ready")
                            .font(.subheadline.weight(.semibold))
                        Text("Review dashed proposals below, accept individually, or commit all to your \(appState.profile.timeousCalendarName) calendar.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Discard") {
                        appState.clearGhostProposals()
                    }
                    Button("Commit All") {
                        appState.commitAllGhostProposals()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.accentColor.opacity(0.10))
                Divider()
            }

            if let error = appState.errorMessage {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(error).font(.caption)
                    Spacer()
                    Button("Dismiss") { appState.errorMessage = nil }.buttonStyle(.borderless).font(.caption)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.12))
            } else if let status = appState.statusMessage {
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                    Text(status).font(.caption)
                    Spacer()
                    Button { appState.statusMessage = nil } label: { Image(systemName: "xmark").font(.caption2) }
                        .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.accentColor.opacity(0.08))
            }

            CalendarWorkspaceView(appState: appState, anchorDate: $anchorDate, viewMode: $viewMode)
        }
    }

    private var filteredAndSortedReminders: [ReminderSnapshot] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = q.isEmpty
            ? appState.reminders
            : appState.reminders.filter {
                $0.title.lowercased().contains(q) ||
                $0.listTitle.lowercased().contains(q) ||
                ($0.notes?.lowercased().contains(q) ?? false)
            }
        return appState.sortedReminders(base, by: sortOption)
    }

    private var groupedReminders: [(listTitle: String, items: [ReminderSnapshot])] {
        let dict = Dictionary(grouping: filteredAndSortedReminders, by: \.listTitle)
        return dict.keys.sorted().map { ($0, dict[$0] ?? []) }
    }
}

private struct EmptyInspectorView: View {
    let hasReminders: Bool

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 30))
                .foregroundStyle(.secondary)
            Text("Task Inspector")
                .font(.headline)
            Text(
                hasReminders
                    ? "Select a reminder from the sidebar or click a Timeous calendar block to inspect and edit duration, splitting, priority, energy, and tags."
                    : "Grant Reminders access or add incomplete tasks in Apple Reminders to inspect scheduling options here."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
        }
        .frame(minWidth: 280, idealWidth: 310, maxWidth: 360, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

private struct ReminderRowView: View {
    let reminder: ReminderSnapshot
    let metadata: TaskMetadata?
    let scheduledMinutes: Int
    let showListBadge: Bool

    var body: some View {
        let est = metadata?.estimatedMinutes ?? 45
        let progress = min(1.0, Double(scheduledMinutes) / Double(max(1, est)))
        let energy = metadata?.energy ?? .medium

        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 6) {
                Circle()
                    .fill(Color(hex: reminder.listColorHex))
                    .frame(width: 7, height: 7)
                    .padding(.top, 5)
                Text(reminder.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(2)
                Spacer(minLength: 4)
                Text(formatDuration(est))
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(energy.tintColor.opacity(0.16), in: Capsule())
                    .foregroundStyle(energy.tintColor)
            }

            HStack(spacing: 6) {
                Image(systemName: energy.symbolName)
                    .font(.system(size: 10))
                    .foregroundStyle(energy.tintColor)
                if let meta = metadata {
                    Text("P\(meta.priorityScore)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(meta.priorityScore >= 80 ? .red : .secondary)
                    if meta.isSplittable && est >= 60 {
                        Image(systemName: "square.split.2x1")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .help("Splittable into multiple slots")
                    }
                }
                if showListBadge {
                    Text(reminder.listTitle)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                if let due = reminder.dueDate {
                    Text(due.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption2)
                        .foregroundStyle(due < Date() ? .red : .secondary)
                }
                Spacer()
                if scheduledMinutes > 0 {
                    Text("\(formatDuration(scheduledMinutes))/\(formatDuration(est))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(progress >= 1.0 ? .green : .secondary)
                }
            }

            if scheduledMinutes > 0 {
                ProgressView(value: progress)
                    .tint(progress >= 1.0 ? .green : energy.tintColor)
                    .controlSize(.mini)
            }
        }
        .padding(.vertical, 3)
    }
}
