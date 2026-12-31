import SwiftUI

struct iOSSettingsView: View {
    @ObservedObject var appState: iOSAppState
    var embeddedInSplit: Bool = false

    @State private var apiBaseURL: String = ""
    @State private var apiModel: String = ""
    @State private var apiKey: String = ""
    @State private var customContext: String = ""
    @State private var testResult: String?
    @State private var isTesting: Bool = false

    @State private var editingBlock: ProtectedBlock?
    @State private var isAddingBlock: Bool = false

    var body: some View {
        Form {
            Section("Appearance") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Theme").font(.subheadline.weight(.medium))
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

            Section("Mac + iOS Coexistence & Alerts") {
                Toggle("Enable local iOS notifications for upcoming Timeous blocks", isOn: Binding(
                    get: { appState.profile.iosLocalNotificationsEnabled },
                    set: { enabled in
                        appState.profile.iosLocalNotificationsEnabled = enabled
                        appState.saveContext()
                        appState.objectWillChange.send()
                        Task {
                            if enabled {
                                _ = await appState.notifications.requestAuthorization()
                            }
                            await appState.notifications.syncUpcomingSlotAlerts(
                                slots: appState.scheduledSlots,
                                enabled: enabled
                            )
                        }
                    }
                ))
                Text("Leave OFF if you actively use Timeous on your Mac to avoid duplicate alerts. Timeous on iOS still shows live Open Slot suggestions inside the Focus tab and syncs all Mac-scheduled blocks via your shared iCloud \"\(appState.profile.timeousCalendarName)\" calendar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Sync & Safety Guards") {
                HStack {
                    Text("Dedicated Calendar")
                    Spacer()
                    TextField("Timeous", text: Binding(
                        get: { appState.profile.timeousCalendarName },
                        set: {
                            appState.profile.timeousCalendarName = $0
                            appState.saveContext()
                        }
                    ))
                    .multilineTextAlignment(.trailing)
                }

                Toggle("Auto-delete future unstarted blocks when a Reminder is checked off early", isOn: Binding(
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

                Stepper("Default Plan-Ahead: \(appState.profile.defaultPlanningHorizonDays) days", value: Binding(
                    get: { appState.profile.defaultPlanningHorizonDays },
                    set: {
                        appState.profile.defaultPlanningHorizonDays = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ), in: 1...30)

                Text("iOS EventKit requires Full Access to read calendars and Reminders. Timeous enforces a hard calendar-ID guard in code so it can never alter or delete events outside \"\(appState.profile.timeousCalendarName)\".")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Section("Calendars & Reminders Sources") {
                NavigationLink("Busy Calendars (\(appState.profile.busyCalendarIDs.count))") {
                    iOSCalendarsPickerView(appState: appState)
                }
                NavigationLink("Watched Reminders Lists (\(appState.profile.watchedReminderListIDs.count))") {
                    iOSReminderListsPickerView(appState: appState)
                }
            }

            Section("Daily Rhythm & Protected Windows") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Peak Focus Style").font(.subheadline.weight(.medium))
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

                Stepper("Meeting buffer: \(appState.profile.bufferMinutes)m", value: Binding(
                    get: { appState.profile.bufferMinutes },
                    set: {
                        appState.profile.bufferMinutes = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ), in: 0...30, step: 5)

                Stepper("Min free slot: \(appState.profile.minimumSlotMinutes)m", value: Binding(
                    get: { appState.profile.minimumSlotMinutes },
                    set: {
                        appState.profile.minimumSlotMinutes = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ), in: 15...60, step: 5)

                NavigationLink("Work Hours (Mon–Sun)") {
                    iOSWorkHoursView(appState: appState)
                }

                ForEach(appState.profile.protectedBlocks) { block in
                    HStack {
                        Button {
                            editingBlock = block
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(block.name).foregroundStyle(.primary)
                                Text("\(formatMinutesOfDay(block.startMinutes))–\(formatMinutesOfDay(block.endMinutes))\(block.allowedCategoryTag.isEmpty ? "" : " • #\(block.allowedCategoryTag)")")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { block.isEnabled },
                            set: { on in
                                var updated = appState.profile.protectedBlocks
                                if let i = updated.firstIndex(where: { $0.id == block.id }) {
                                    updated[i].isEnabled = on
                                    appState.profile.protectedBlocks = updated
                                    appState.saveContext()
                                    appState.objectWillChange.send()
                                }
                            }
                        ))
                        .labelsHidden()
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            appState.profile.protectedBlocks = appState.profile.protectedBlocks.filter { $0.id != block.id }
                            appState.saveContext()
                            appState.objectWillChange.send()
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }

                Button {
                    isAddingBlock = true
                } label: {
                    Label("Add Protected Routine Block…", systemImage: "plus.circle")
                }
            }

            Section("OpenAI-Compatible AI Provider") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button("OpenAI") { baseURLPreset("https://api.openai.com/v1", "gpt-4o-mini") }
                        Button("OpenRouter") { baseURLPreset("https://openrouter.ai/api/v1", "openai/gpt-4o-mini") }
                        Button("Ollama") { baseURLPreset("http://localhost:11434/v1", "llama3.2", clearKey: true) }
                        Button("Tailscale / LAN") { baseURLPreset("http://100.x.x.x:8000/v1", apiModel) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                TextField("Base URL", text: $apiBaseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Model", text: $apiModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("API Key (iOS Keychain)", text: $apiKey)
                TextField("Optional context hint", text: $customContext, axis: .vertical)
                    .lineLimit(2...4)

                Toggle("Auto-analyze new/edited Reminders", isOn: Binding(
                    get: { appState.profile.aiAutoAnalyzeEnabled },
                    set: {
                        appState.profile.aiAutoAnalyzeEnabled = $0
                        appState.saveContext()
                    }
                ))

                HStack {
                    Button("Save") { saveAI() }
                        .buttonStyle(.borderedProminent)
                    Button("Test Connection") {
                        saveAI()
                        isTesting = true
                        testResult = nil
                        Task {
                            let res = await appState.testAIConnection(baseURL: apiBaseURL, apiKey: apiKey, model: apiModel)
                            isTesting = false
                            switch res {
                            case .success(let reply): testResult = "Connected: \(reply)"
                            case .failure(let err): testResult = err.localizedDescription
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isTesting)
                }

                if let testResult {
                    Text(testResult)
                        .font(.caption)
                        .foregroundStyle(testResult.hasPrefix("Connected") ? .green : .red)
                }
            }

            Section("Adaptive Learning") {
                Button("Reset Adaptive Learning History", role: .destructive) {
                    appState.resetAdaptiveLearning()
                }
                Button("Show Onboarding Wizard Again") {
                    appState.showOnboarding = true
                }
            }
        }
        .navigationTitle("Settings")
        .onAppear {
            apiBaseURL = appState.profile.aiBaseURL
            apiModel = appState.profile.aiModel
            customContext = appState.profile.aiCustomContext
            apiKey = appState.keychain.loadAPIKey() ?? ""
        }
        .sheet(item: $editingBlock) { block in
            NavigationStack {
                iOSProtectedBlockEditorSheet(block: block, isNew: false) { saved in
                    var updated = appState.profile.protectedBlocks
                    if let idx = updated.firstIndex(where: { $0.id == saved.id }) {
                        updated[idx] = saved
                        appState.profile.protectedBlocks = updated
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                }
            }
        }
        .sheet(isPresented: $isAddingBlock) {
            NavigationStack {
                let fresh = ProtectedBlock(
                    name: "Evening Wind-Down",
                    startMinutes: 20 * 60 + 30,
                    endMinutes: 22 * 60,
                    weekdays: [1, 2, 3, 4, 5, 6, 7],
                    allowedCategoryTag: "reading",
                    isEnabled: true
                )
                iOSProtectedBlockEditorSheet(block: fresh, isNew: true) { saved in
                    var updated = appState.profile.protectedBlocks
                    updated.append(saved)
                    appState.profile.protectedBlocks = updated
                    appState.saveContext()
                    appState.objectWillChange.send()
                }
            }
        }
    }

    private func baseURLPreset(_ url: String, _ model: String, clearKey: Bool = false) {
        apiBaseURL = url
        if !model.isEmpty { apiModel = model }
        if clearKey { apiKey = "" }
    }

    private func saveAI() {
        appState.profile.aiBaseURL = apiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        appState.profile.aiModel = apiModel.trimmingCharacters(in: .whitespacesAndNewlines)
        appState.profile.aiCustomContext = customContext
        try? appState.keychain.save(apiKey: apiKey)
        appState.saveContext()
        appState.statusMessage = "AI provider settings saved."
    }
}

private struct iOSCalendarsPickerView: View {
    @ObservedObject var appState: iOSAppState

    var body: some View {
        List(appState.calendars) { cal in
            Toggle(isOn: Binding(
                get: { appState.profile.busyCalendarIDs.contains(cal.id) },
                set: { on in
                    var set = appState.profile.busyCalendarIDs
                    if on { set.insert(cal.id) } else { set.remove(cal.id) }
                    appState.profile.busyCalendarIDs = set
                    appState.saveContext()
                    Task { await appState.refreshAll(triggerAI: false, showSyncReport: false) }
                }
            )) {
                HStack {
                    Circle().fill(Color(hex: cal.colorHex)).frame(width: 9, height: 9)
                    VStack(alignment: .leading) {
                        Text(cal.title)
                        Text(cal.sourceTitle).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Busy Calendars")
    }
}

private struct iOSReminderListsPickerView: View {
    @ObservedObject var appState: iOSAppState

    var body: some View {
        List(appState.reminderLists) { list in
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: Binding(
                    get: { appState.profile.watchedReminderListIDs.contains(list.id) },
                    set: { on in
                        var set = appState.profile.watchedReminderListIDs
                        if on { set.insert(list.id) } else { set.remove(list.id) }
                        appState.profile.watchedReminderListIDs = set
                        appState.saveContext()
                        Task { await appState.refreshAll(triggerAI: true, showSyncReport: false) }
                    }
                )) {
                    HStack {
                        Circle().fill(Color(hex: list.colorHex)).frame(width: 9, height: 9)
                        Text(list.title)
                    }
                }
                if appState.profile.watchedReminderListIDs.contains(list.id) {
                    Picker("Window", selection: Binding(
                        get: { appState.profile.listDomains[list.id] ?? .anytime },
                        set: { domain in
                            var map = appState.profile.listDomains
                            map[list.id] = domain
                            appState.profile.listDomains = map
                            appState.saveContext()
                            appState.objectWillChange.send()
                        }
                    )) {
                        ForEach(ListScheduleDomain.allCases) { d in Text(d.displayName).tag(d) }
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
        .navigationTitle("Reminders Lists")
    }
}

private struct iOSWorkHoursView: View {
    @ObservedObject var appState: iOSAppState

    var body: some View {
        Form {
            ForEach(appState.profile.weekdaySchedules) { day in
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(day.weekdayName, isOn: Binding(
                        get: { day.isWorkday },
                        set: { enabled in updateWeekday(day.weekday) { $0.isWorkday = enabled } }
                    ))
                    if day.isWorkday {
                        HStack {
                            DatePicker("Start", selection: minuteBinding(
                                get: { day.startMinutes },
                                set: { mins in updateWeekday(day.weekday) { $0.startMinutes = min(mins, $0.endMinutes - 30) } }
                            ), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            Text("to").font(.caption).foregroundStyle(.secondary)
                            DatePicker("End", selection: minuteBinding(
                                get: { day.endMinutes },
                                set: { mins in updateWeekday(day.weekday) { $0.endMinutes = max(mins, $0.startMinutes + 30) } }
                            ), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                        }
                    }
                }
            }
        }
        .navigationTitle("Work Hours")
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
                return cal.date(byAdding: .minute, value: get(), to: cal.startOfDay(for: Date())) ?? Date()
            },
            set: { newDate in
                let cal = Calendar.current
                set(cal.component(.hour, from: newDate) * 60 + cal.component(.minute, from: newDate))
            }
        )
    }
}

private struct iOSProtectedBlockEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var block: ProtectedBlock
    let isNew: Bool
    let onSave: (ProtectedBlock) -> Void

    private let symbols = Calendar.current.shortWeekdaySymbols

    var body: some View {
        Form {
            TextField("Name (e.g., Lunch, Gym)", text: $block.name)
            DatePicker("Starts at", selection: minuteBinding(
                get: { block.startMinutes },
                set: { block.startMinutes = min($0, block.endMinutes - 15) }
            ), displayedComponents: .hourAndMinute)
            DatePicker("Ends at", selection: minuteBinding(
                get: { block.endMinutes },
                set: { block.endMinutes = max($0, block.startMinutes + 15) }
            ), displayedComponents: .hourAndMinute)

            Section("Active Days") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { day in
                            let selected = block.weekdays.contains(day)
                            Button(symbols[day - 1]) {
                                if selected {
                                    block.weekdays.removeAll { $0 == day }
                                } else {
                                    block.weekdays = (block.weekdays + [day]).sorted()
                                }
                            }
                            .buttonStyle(.bordered)
                            .tint(selected ? .accentColor : .secondary)
                        }
                    }
                }
            }

            Section("Allowed Category Tag") {
                TextField("e.g., sports, lunch, reading", text: $block.allowedCategoryTag)
                    .textInputAutocapitalization(.never)
            }
        }
        .navigationTitle(isNew ? "New Protected Block" : "Edit Block")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    block.name = block.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    block.allowedCategoryTag = block.allowedCategoryTag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    onSave(block)
                    dismiss()
                }
                .disabled(block.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || block.weekdays.isEmpty)
            }
        }
    }

    private func minuteBinding(get: @escaping () -> Int, set: @escaping (Int) -> Void) -> Binding<Date> {
        Binding<Date>(
            get: {
                let cal = Calendar.current
                return cal.date(byAdding: .minute, value: get(), to: cal.startOfDay(for: Date())) ?? Date()
            },
            set: { newDate in
                let cal = Calendar.current
                set(cal.component(.hour, from: newDate) * 60 + cal.component(.minute, from: newDate))
            }
        )
    }
}
