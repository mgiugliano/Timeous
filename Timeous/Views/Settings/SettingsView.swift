import SwiftUI

struct SettingsView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        TabView {
            GeneralSettingsTab(appState: appState)
                .tabItem { Label("General", systemImage: "gearshape") }

            SourcesSettingsTab(appState: appState)
                .tabItem { Label("Calendars & Lists", systemImage: "calendar.badge.checkmark") }

            RoutinesSettingsTab(appState: appState)
                .tabItem { Label("Routines", systemImage: "sun.max") }

            NudgesSettingsTab(appState: appState)
                .tabItem { Label("Nudges", systemImage: "bell.badge") }

            AIProviderSettingsTab(appState: appState)
                .tabItem { Label("AI Provider", systemImage: "sparkles") }

            LearningSettingsTab(appState: appState)
                .tabItem { Label("Learning", systemImage: "brain") }
        }
        .frame(width: 620, height: 540)
        .preferredColorScheme(appState.profile.appTheme.colorScheme)
    }
}

private struct GeneralSettingsTab: View {
    @ObservedObject var appState: AppState
    @State private var launchAtLogin: Bool = false

    var body: some View {
        Form {
            Section("Appearance") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Theme")
                        .font(.subheadline.weight(.medium))
                    Picker("Theme", selection: Binding(
                        get: { appState.profile.appTheme },
                        set: {
                            appState.profile.appTheme = $0
                            appState.saveContext()
                            appState.objectWillChange.send()
                        }
                    )) {
                        ForEach(AppTheme.allCases) { theme in
                            Label(theme.displayName, systemImage: theme.symbolName).tag(theme)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }
            }

            Section("macOS Integration") {
                Toggle("Launch Timeous automatically at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, newValue in
                        appState.setLaunchAtLogin(newValue)
                    }
                HStack {
                    Text("Dedicated Schedule Calendar")
                    Spacer()
                    TextField("Timeous", text: Binding(
                        get: { appState.profile.timeousCalendarName },
                        set: {
                            appState.profile.timeousCalendarName = $0
                            appState.saveContext()
                        }
                    ))
                    .frame(width: 160)
                    .textFieldStyle(.roundedBorder)
                }
            }

            Section("Reminders ↔ Calendar Sync & Safety") {
                Toggle("Automatically delete remaining future unstarted blocks when a Reminder is checked off early", isOn: Binding(
                    get: { appState.profile.autoDeleteFutureSlotsOnReminderCompletion },
                    set: {
                        appState.profile.autoDeleteFutureSlotsOnReminderCompletion = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ))

                Toggle("Strictly read-only Reminders (never mark Reminders completed from Timeous)", isOn: Binding(
                    get: { appState.profile.strictReadOnlyReminders },
                    set: {
                        appState.profile.strictReadOnlyReminders = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ))

                Text("macOS requires Full Access in EventKit to read Calendars and Reminders (no OS-level read-only tier exists). Timeous enforces a hard calendar-ID write guard so it can only ever modify its dedicated \"\(appState.profile.timeousCalendarName)\" calendar, and never alters your Reminder notes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Ahead Planning") {
                Stepper("Default Plan-Ahead horizon: \(appState.profile.defaultPlanningHorizonDays) days", value: Binding(
                    get: { appState.profile.defaultPlanningHorizonDays },
                    set: {
                        appState.profile.defaultPlanningHorizonDays = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ), in: 1...30)
            }
        }
        .formStyle(.grouped)
        .onAppear { launchAtLogin = appState.isLaunchAtLoginEnabled }
    }
}

private struct SourcesSettingsTab: View {
    @ObservedObject var appState: AppState

    var body: some View {
        Form {
            Section("Busy Calendars to Consolidate") {
                if appState.calendars.isEmpty {
                    Button("Grant Calendar Access") {
                        Task { await appState.requestCalendarAndRemindersPermissions() }
                    }
                } else {
                    ForEach(appState.calendars) { cal in
                        Toggle(isOn: Binding(
                            get: { appState.profile.busyCalendarIDs.contains(cal.id) },
                            set: { on in
                                var set = appState.profile.busyCalendarIDs
                                if on { set.insert(cal.id) } else { set.remove(cal.id) }
                                appState.profile.busyCalendarIDs = set
                                appState.saveContext()
                                Task { await appState.refreshAll(triggerAI: false) }
                            }
                        )) {
                            HStack {
                                Circle().fill(Color(hex: cal.colorHex)).frame(width: 9, height: 9)
                                Text(cal.title)
                                if cal.isTimeousCalendar {
                                    Text("Timeous Target")
                                        .font(.caption2)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                                }
                                Spacer()
                                Text(cal.sourceTitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Section("Watched Apple Reminders Lists & Scheduling Window") {
                if appState.reminderLists.isEmpty {
                    Button("Grant Reminders Access") {
                        Task { await appState.requestCalendarAndRemindersPermissions() }
                    }
                } else {
                    ForEach(appState.reminderLists) { list in
                        HStack {
                            Toggle(isOn: Binding(
                                get: { appState.profile.watchedReminderListIDs.contains(list.id) },
                                set: { on in
                                    var set = appState.profile.watchedReminderListIDs
                                    if on { set.insert(list.id) } else { set.remove(list.id) }
                                    appState.profile.watchedReminderListIDs = set
                                    appState.saveContext()
                                    Task { await appState.refreshAll(triggerAI: true) }
                                }
                            )) {
                                HStack {
                                    Circle().fill(Color(hex: list.colorHex)).frame(width: 9, height: 9)
                                    Text(list.title)
                                    Text("(\(list.sourceTitle))").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Picker("", selection: Binding(
                                get: { appState.profile.listDomains[list.id] ?? .anytime },
                                set: { newDomain in
                                    var map = appState.profile.listDomains
                                    map[list.id] = newDomain
                                    appState.profile.listDomains = map
                                    appState.saveContext()
                                    appState.objectWillChange.send()
                                }
                            )) {
                                ForEach(ListScheduleDomain.allCases) { domain in
                                    Text(domain.displayName).tag(domain)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 145)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct RoutinesSettingsTab: View {
    @ObservedObject var appState: AppState
    @State private var editingBlock: ProtectedBlock?
    @State private var isAddingNewBlock: Bool = false

    var body: some View {
        Form {
            Section("Chronotype & Awake Hours") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Peak Focus Style")
                        .font(.subheadline.weight(.medium))
                    Picker("Peak Focus Style", selection: Binding(
                        get: { appState.profile.chronotype },
                        set: {
                            appState.profile.chronotype = $0
                            appState.saveContext()
                            appState.objectWillChange.send()
                        }
                    )) {
                        ForEach(Chronotype.allCases) { c in Text(c.displayName).tag(c) }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    Text(appState.profile.chronotype.descriptionText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Stepper("Awake from: \(formatMinutesOfDay(appState.profile.wakeMinutes))", value: Binding(
                    get: { appState.profile.wakeMinutes },
                    set: {
                        appState.profile.wakeMinutes = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ), in: 240...720, step: 30)

                Stepper("End of day: \(formatMinutesOfDay(appState.profile.sleepMinutes))", value: Binding(
                    get: { appState.profile.sleepMinutes },
                    set: {
                        appState.profile.sleepMinutes = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ), in: 1080...1410, step: 30)

                Stepper("Meeting buffer: \(appState.profile.bufferMinutes) min", value: Binding(
                    get: { appState.profile.bufferMinutes },
                    set: {
                        appState.profile.bufferMinutes = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ), in: 0...30, step: 5)

                Stepper("Minimum free slot: \(appState.profile.minimumSlotMinutes) min", value: Binding(
                    get: { appState.profile.minimumSlotMinutes },
                    set: {
                        appState.profile.minimumSlotMinutes = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ), in: 15...60, step: 5)
            }

            Section("Work Hours (Mon–Sun)") {
                let schedules = appState.profile.weekdaySchedules
                ForEach(schedules) { day in
                    HStack(spacing: 10) {
                        Toggle(day.weekdayName, isOn: Binding(
                            get: { day.isWorkday },
                            set: { enabled in
                                updateWeekday(day.weekday) { $0.isWorkday = enabled }
                            }
                        ))
                        .frame(width: 78, alignment: .leading)

                        if day.isWorkday {
                            DatePicker("", selection: minuteBinding(
                                get: { day.startMinutes },
                                set: { mins in updateWeekday(day.weekday) { $0.startMinutes = min(mins, $0.endMinutes - 30) } }
                            ), displayedComponents: .hourAndMinute)
                            .labelsHidden()

                            Text("to").font(.caption).foregroundStyle(.secondary)

                            DatePicker("", selection: minuteBinding(
                                get: { day.endMinutes },
                                set: { mins in updateWeekday(day.weekday) { $0.endMinutes = max(mins, $0.startMinutes + 30) } }
                            ), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                        } else {
                            Text("Off-hours / Weekend")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                    }
                }
            }

            Section("Protected Routine Windows (Lunch, Sports, etc.)") {
                let blocks = appState.profile.protectedBlocks
                ForEach(blocks) { block in
                    HStack(spacing: 8) {
                        Toggle(isOn: Binding(
                            get: { block.isEnabled },
                            set: { enabled in
                                var updated = appState.profile.protectedBlocks
                                if let i = updated.firstIndex(where: { $0.id == block.id }) {
                                    updated[i].isEnabled = enabled
                                    appState.profile.protectedBlocks = updated
                                    appState.saveContext()
                                    appState.objectWillChange.send()
                                }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(block.name)
                                    .font(.callout.weight(.medium))
                                Text("\(formatMinutesOfDay(block.startMinutes))–\(formatMinutesOfDay(block.endMinutes)) • \(weekdaySummary(block.weekdays))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if !block.allowedCategoryTag.isEmpty {
                            Text("#\(block.allowedCategoryTag)")
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.quaternary, in: Capsule())
                        }
                        Button("Edit") {
                            editingBlock = block
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button(role: .destructive) {
                            appState.profile.protectedBlocks = blocks.filter { $0.id != block.id }
                            appState.saveContext()
                            appState.objectWillChange.send()
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }

                Button {
                    isAddingNewBlock = true
                } label: {
                    Label("Add Protected Routine Block…", systemImage: "plus.circle")
                }
                .controlSize(.small)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editingBlock) { block in
            ProtectedBlockEditorSheet(block: block, isNew: false) { saved in
                var updated = appState.profile.protectedBlocks
                if let idx = updated.firstIndex(where: { $0.id == saved.id }) {
                    updated[idx] = saved
                    appState.profile.protectedBlocks = updated
                    appState.saveContext()
                    appState.objectWillChange.send()
                }
            }
        }
        .sheet(isPresented: $isAddingNewBlock) {
            let fresh = ProtectedBlock(
                name: "Evening Wind-Down",
                startMinutes: 20 * 60 + 30,
                endMinutes: 22 * 60,
                weekdays: [1, 2, 3, 4, 5, 6, 7],
                allowedCategoryTag: "reading",
                isEnabled: true
            )
            ProtectedBlockEditorSheet(block: fresh, isNew: true) { saved in
                var updated = appState.profile.protectedBlocks
                updated.append(saved)
                appState.profile.protectedBlocks = updated
                appState.saveContext()
                appState.objectWillChange.send()
            }
        }
    }

    private func updateWeekday(_ weekday: Int, mutate: (inout WeekdaySchedule) -> Void) {
        var list = appState.profile.weekdaySchedules
        if let idx = list.firstIndex(where: { $0.weekday == weekday }) {
            mutate(&list[idx])
            appState.profile.weekdaySchedules = list
            appState.saveContext()
            appState.objectWillChange.send()
        }
    }

    private func minuteBinding(get: @escaping () -> Int, set: @escaping (Int) -> Void) -> Binding<Date> {
        Binding<Date>(
            get: {
                let cal = Calendar.current
                let startOfDay = cal.startOfDay(for: Date())
                return cal.date(byAdding: .minute, value: get(), to: startOfDay) ?? startOfDay
            },
            set: { newDate in
                let cal = Calendar.current
                let mins = cal.component(.hour, from: newDate) * 60 + cal.component(.minute, from: newDate)
                set(mins)
            }
        )
    }

    private func weekdaySummary(_ days: [Int]) -> String {
        let sorted = days.sorted()
        if sorted == [1, 2, 3, 4, 5, 6, 7] { return "Every day" }
        if sorted == [2, 3, 4, 5, 6] { return "Weekdays" }
        if sorted == [1, 7] { return "Weekends" }
        let symbols = Calendar.current.shortWeekdaySymbols
        return sorted.map { symbols[max(0, min(symbols.count - 1, $0 - 1))] }.joined(separator: ", ")
    }
}

private struct ProtectedBlockEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var block: ProtectedBlock
    let isNew: Bool
    let onSave: (ProtectedBlock) -> Void

    private let weekdaySymbols = Calendar.current.shortWeekdaySymbols

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New Protected Routine Block" : "Edit Protected Routine Block")
                .font(.title3.weight(.semibold))

            Form {
                TextField("Name (e.g., Lunch, Gym, Family Dinner)", text: $block.name)

                DatePicker("Starts at", selection: minuteBinding(
                    get: { block.startMinutes },
                    set: { block.startMinutes = min($0, block.endMinutes - 15) }
                ), displayedComponents: .hourAndMinute)

                DatePicker("Ends at", selection: minuteBinding(
                    get: { block.endMinutes },
                    set: { block.endMinutes = max($0, block.startMinutes + 15) }
                ), displayedComponents: .hourAndMinute)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Active Days")
                        .font(.caption.weight(.medium))
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { day in
                            let selected = block.weekdays.contains(day)
                            Button(weekdaySymbols[day - 1]) {
                                if selected {
                                    block.weekdays.removeAll { $0 == day }
                                } else {
                                    block.weekdays = (block.weekdays + [day]).sorted()
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .tint(selected ? .accentColor : .secondary)
                        }
                    }
                }

                TextField("Allowed category tag (optional, e.g. sports, lunch)", text: $block.allowedCategoryTag)
                Text("Tasks or habits with a matching tag can still be scheduled inside this window while all other tasks stay out.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button(isNew ? "Add Block" : "Save Changes") {
                    block.name = block.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    block.allowedCategoryTag = block.allowedCategoryTag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    onSave(block)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(block.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || block.weekdays.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func minuteBinding(get: @escaping () -> Int, set: @escaping (Int) -> Void) -> Binding<Date> {
        Binding<Date>(
            get: {
                let cal = Calendar.current
                let startOfDay = cal.startOfDay(for: Date())
                return cal.date(byAdding: .minute, value: get(), to: startOfDay) ?? startOfDay
            },
            set: { newDate in
                let cal = Calendar.current
                let mins = cal.component(.hour, from: newDate) * 60 + cal.component(.minute, from: newDate)
                set(mins)
            }
        )
    }
}

private struct NudgesSettingsTab: View {
    @ObservedObject var appState: AppState

    var body: some View {
        Form {
            Section("Proactive Free-Slot Awakening") {
                Toggle("Gently propose a task when my Mac is active and my calendar is free", isOn: Binding(
                    get: { appState.profile.nudgesEnabled },
                    set: {
                        appState.profile.nudgesEnabled = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ))

                Toggle("Suppress nudges while another app is in fullscreen", isOn: Binding(
                    get: { appState.profile.suppressNudgesInFullscreen },
                    set: {
                        appState.profile.suppressNudgesInFullscreen = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ))

                Stepper("Cooldown between nudges: \(appState.profile.nudgeCooldownMinutes) min", value: Binding(
                    get: { appState.profile.nudgeCooldownMinutes },
                    set: {
                        appState.profile.nudgeCooldownMinutes = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ), in: 5...180, step: 5)

                Stepper("Consider me away after \(appState.profile.idleThresholdSeconds / 60) min idle", value: Binding(
                    get: { appState.profile.idleThresholdSeconds },
                    set: {
                        appState.profile.idleThresholdSeconds = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ), in: 60...1800, step: 60)
            }

            Section("Preview") {
                HStack {
                    Button("Preview Floating Nudge Now") {
                        appState.evaluateProactiveNudge(force: true)
                    }
                    Spacer()
                    if let paused = appState.nudgesPausedUntil, paused > Date() {
                        Button("Resume Paused Nudges") {
                            appState.nudgesPausedUntil = nil
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AIProviderSettingsTab: View {
    @ObservedObject var appState: AppState
    @State private var baseURL: String = ""
    @State private var model: String = ""
    @State private var apiKey: String = ""
    @State private var customContext: String = ""
    @State private var testResult: String?
    @State private var isTesting: Bool = false

    var body: some View {
        Form {
            Section("OpenAI-Compatible Endpoint") {
                HStack(spacing: 6) {
                    Text("Presets:").font(.caption).foregroundStyle(.secondary)
                    Button("OpenAI") {
                        baseURL = "https://api.openai.com/v1"; model = "gpt-4o-mini"
                    }
                    Button("OpenRouter") {
                        baseURL = "https://openrouter.ai/api/v1"; model = "openai/gpt-4o-mini"
                    }
                    Button("Ollama") {
                        baseURL = "http://localhost:11434/v1"; model = "llama3.2"; apiKey = ""
                    }
                    Button("LM Studio") {
                        baseURL = "http://localhost:1234/v1"; model = "local-model"; apiKey = ""
                    }
                    Button("Tailscale / LAN") {
                        baseURL = "http://100.x.x.x:8000/v1"
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                TextField("Base URL (https://… or http://… for LAN/Tailscale)", text: $baseURL)
                TextField("Model", text: $model)
                SecureField("API Key (stored in macOS Keychain)", text: $apiKey)

                Toggle("Automatically analyze new or edited Reminders", isOn: Binding(
                    get: { appState.profile.aiAutoAnalyzeEnabled },
                    set: {
                        appState.profile.aiAutoAnalyzeEnabled = $0
                        appState.saveContext()
                    }
                ))
            }

            Section("Optional Context Hint") {
                TextField("e.g., 'Lab' tasks are deep focus research; 'Home' tasks are evenings", text: $customContext, axis: .vertical)
                    .lineLimit(2...4)
                Text("Privacy: Timeous sends only Reminder title, notes, list name, due date, and Apple priority. Calendar event titles are never sent.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Button("Save Configuration") {
                        save()
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Test Connection") {
                        save()
                        isTesting = true
                        testResult = nil
                        Task {
                            let res = await appState.testAIConnection(baseURL: baseURL, apiKey: apiKey, model: model)
                            isTesting = false
                            switch res {
                            case .success(let text): testResult = "Connected: \(text)"
                            case .failure(let err): testResult = err.localizedDescription
                            }
                        }
                    }
                    .disabled(isTesting)

                    Spacer()

                    Button("Re-analyze All") {
                        save()
                        Task { await appState.runAIAnalysis(includeLocked: false) }
                    }
                    .disabled(appState.isAnalyzingAI)
                }

                if let testResult {
                    Text(testResult)
                        .font(.caption)
                        .foregroundStyle(testResult.hasPrefix("Connected") ? .green : .red)
                        .textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            baseURL = appState.profile.aiBaseURL
            model = appState.profile.aiModel
            customContext = appState.profile.aiCustomContext
            apiKey = appState.keychain.loadAPIKey() ?? ""
        }
    }

    private func save() {
        appState.profile.aiBaseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        appState.profile.aiModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        appState.profile.aiCustomContext = customContext
        try? appState.keychain.save(apiKey: apiKey)
        appState.saveContext()
        appState.statusMessage = "AI provider settings saved."
    }
}

private struct LearningSettingsTab: View {
    @ObservedObject var appState: AppState

    var body: some View {
        let model = appState.adaptiveLearner
        Form {
            Section("Learned Time Preferences (\(model.totalSignals) signals)") {
                ForEach(model.learnedInsights(), id: \.self) { insight in
                    Label(insight, systemImage: "chart.line.uptrend.xyaxis")
                        .font(.callout)
                }
            }

            Section("History") {
                Button("Reset Adaptive Learning History", role: .destructive) {
                    appState.resetAdaptiveLearning()
                }
            }
        }
        .formStyle(.grouped)
    }
}
