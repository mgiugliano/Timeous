import SwiftUI

struct OnboardingView: View {
    @ObservedObject var appState: AppState
    @State private var step: Int = 0

    // Local API editor state
    @State private var apiBaseURL: String = ""
    @State private var apiModel: String = ""
    @State private var apiKeyInput: String = ""
    @State private var testStatus: String?
    @State private var isTestingAPI: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Top step indicator
            HStack(spacing: 12) {
                ForEach(0..<4, id: \.self) { idx in
                    Capsule()
                        .fill(idx <= step ? Color.accentColor : Color.secondary.opacity(0.25))
                        .frame(height: 4)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)

            Group {
                switch step {
                case 0: permissionsStep
                case 1: sourcesStep
                case 2: rhythmStep
                default: aiStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(28)

            Divider()

            HStack {
                if step > 0 {
                    Button("Back") { step -= 1 }
                }
                Spacer()
                if step < 3 {
                    Button("Continue") { step += 1 }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Finish & Open Planner") {
                        persistAISettings()
                        appState.completeOnboarding()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(18)
        }
        .frame(width: 620, height: 520)
        .onAppear {
            apiBaseURL = appState.profile.aiBaseURL
            apiModel = appState.profile.aiModel
            apiKeyInput = appState.keychain.loadAPIKey() ?? ""
        }
    }

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "clock.badge.checkmark.fill")
                    .font(.system(size: 38))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to Timeous")
                        .font(.title.weight(.bold))
                    Text("Your calm, intelligent macOS time-blocker inspired by Timeful.")
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                featureRow(icon: "calendar.badge.clock", title: "Consolidates all your Calendars", detail: "Reads iCloud, Google, Exchange, and local calendars already in macOS Calendar to compute real free slots.")
                featureRow(icon: "checklist", title: "Never deletes your Apple Reminders", detail: "Creates linked blocks in a dedicated \"Timeous\" calendar while keeping your Reminders lists untouched.")
                featureRow(icon: "sparkles", title: "AI-estimated duration, tags & priority", detail: "Uses your own OpenAI-compatible API (or built-in offline estimator) without ever sending calendar event titles.")
            }
            .padding(.top, 6)

            Spacer()

            Text("Why macOS asks for Full Access: Apple's EventKit does not offer a read-only or per-calendar permission tier, so reading existing busy slots and Reminders requires Full Access. In code, Timeous enforces a hard calendar-ID guard that prevents modifying or deleting any event outside its dedicated \"Timeous\" calendar.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            HStack(spacing: 14) {
                statusPill(title: "Calendars", granted: appState.eventKit.hasCalendarAccess)
                statusPill(title: "Reminders", granted: appState.eventKit.hasRemindersAccess)
                Spacer()
                Button {
                    Task { await appState.requestCalendarAndRemindersPermissions() }
                } label: {
                    Label(
                        appState.eventKit.hasCalendarAccess && appState.eventKit.hasRemindersAccess
                            ? "Access Granted"
                            : "Grant Calendar & Reminders Access",
                        systemImage: "lock.open.fill"
                    )
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(14)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var sourcesStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Choose Calendars & Reminder Lists")
                .font(.title2.weight(.semibold))
            Text("Timeous checks all selected calendars for busy time and watches your chosen Reminders lists.")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Calendars (Busy / Free)")
                        .font(.subheadline.weight(.semibold))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(appState.calendars) { cal in
                                Toggle(isOn: Binding(
                                    get: { appState.profile.busyCalendarIDs.contains(cal.id) },
                                    set: { isOn in
                                        var set = appState.profile.busyCalendarIDs
                                        if isOn { set.insert(cal.id) } else { set.remove(cal.id) }
                                        appState.profile.busyCalendarIDs = set
                                        appState.saveContext()
                                        appState.objectWillChange.send()
                                    }
                                )) {
                                    HStack(spacing: 6) {
                                        Circle().fill(Color(hex: cal.colorHex)).frame(width: 8, height: 8)
                                        Text(cal.title)
                                        Text("(\(cal.sourceTitle))").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                .font(.caption)
                            }
                        }
                    }
                    .padding(10)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Reminders Lists to Watch")
                        .font(.subheadline.weight(.semibold))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(appState.reminderLists) { list in
                                Toggle(isOn: Binding(
                                    get: { appState.profile.watchedReminderListIDs.contains(list.id) },
                                    set: { isOn in
                                        var set = appState.profile.watchedReminderListIDs
                                        if isOn { set.insert(list.id) } else { set.remove(list.id) }
                                        appState.profile.watchedReminderListIDs = set
                                        appState.saveContext()
                                        appState.objectWillChange.send()
                                    }
                                )) {
                                    HStack(spacing: 6) {
                                        Circle().fill(Color(hex: list.colorHex)).frame(width: 8, height: 8)
                                        Text(list.title)
                                        Text("(\(list.sourceTitle))").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                .font(.caption)
                            }
                        }
                    }
                    .padding(10)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
    }

    private var rhythmStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your Daily Rhythm")
                .font(.title2.weight(.semibold))
            Text("Just like Timeful, tell Timeous when you do your best work and when to protect breaks.")
                .font(.callout)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                Text("Peak Focus Style")
                    .font(.subheadline.weight(.semibold))
                Picker("Peak Focus Style", selection: Binding(
                    get: { appState.profile.chronotype },
                    set: {
                        appState.profile.chronotype = $0
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                )) {
                    ForEach(Chronotype.allCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            Text(appState.profile.chronotype.descriptionText)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 24) {
                Stepper("Day starts: \(formatMinutesOfDay(appState.profile.wakeMinutes))", value: Binding(
                    get: { appState.profile.wakeMinutes },
                    set: {
                        appState.profile.wakeMinutes = max(4 * 60, min(11 * 60, $0))
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ), in: 240...660, step: 30)

                Stepper("Day ends: \(formatMinutesOfDay(appState.profile.sleepMinutes))", value: Binding(
                    get: { appState.profile.sleepMinutes },
                    set: {
                        appState.profile.sleepMinutes = max(18 * 60, min(23 * 60 + 30, $0))
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ), in: 1080...1410, step: 30)
            }
            .font(.callout)

            HStack(spacing: 24) {
                Stepper("Buffer around meetings: \(appState.profile.bufferMinutes)m", value: Binding(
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
            }
            .font(.callout)

            Toggle("Automatically delete remaining future Timeous blocks when I check off a Reminder early", isOn: Binding(
                get: { appState.profile.autoDeleteFutureSlotsOnReminderCompletion },
                set: {
                    appState.profile.autoDeleteFutureSlotsOnReminderCompletion = $0
                    appState.saveContext()
                    appState.objectWillChange.send()
                }
            ))
            .font(.callout)

            Text("Protected windows like Lunch (12:30–13:30) and Sports (18:00–19:15) are pre-configured — you can edit their times, days, or add new blocks anytime in Settings → Routines.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    private var aiStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("AI Task Assessment (Optional)")
                .font(.title2.weight(.semibold))
            Text("Configure any OpenAI-compatible API (cloud, localhost, or Tailscale/LAN http://100.x.x.x:port/v1) to estimate duration, splittability, priority, and tags from your Reminders. Calendar events are never sent.")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button("OpenAI") {
                    apiBaseURL = "https://api.openai.com/v1"
                    apiModel = "gpt-4o-mini"
                }
                Button("OpenRouter") {
                    apiBaseURL = "https://openrouter.ai/api/v1"
                    apiModel = "openai/gpt-4o-mini"
                }
                Button("Ollama (Local)") {
                    apiBaseURL = "http://localhost:11434/v1"
                    apiModel = "llama3.2"
                    apiKeyInput = ""
                }
                Button("LM Studio (Local)") {
                    apiBaseURL = "http://localhost:1234/v1"
                    apiModel = "local-model"
                    apiKeyInput = ""
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Form {
                TextField("API Base URL", text: $apiBaseURL)
                TextField("Model Name", text: $apiModel)
                SecureField("API Key (optional for localhost)", text: $apiKeyInput)
            }
            .formStyle(.grouped)

            HStack {
                Button {
                    persistAISettings()
                    isTestingAPI = true
                    testStatus = nil
                    Task {
                        let res = await appState.testAIConnection(baseURL: apiBaseURL, apiKey: apiKeyInput, model: apiModel)
                        isTestingAPI = false
                        switch res {
                        case .success(let reply):
                            testStatus = "Connected (\(reply))"
                        case .failure(let err):
                            testStatus = err.localizedDescription
                        }
                    }
                } label: {
                    if isTestingAPI {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Test Connection", systemImage: "network")
                    }
                }
                .disabled(isTestingAPI)

                if let testStatus {
                    Text(testStatus)
                        .font(.caption)
                        .foregroundStyle(testStatus.hasPrefix("Connected") ? .green : .red)
                        .lineLimit(2)
                }
                Spacer()
            }
        }
    }

    private func persistAISettings() {
        appState.profile.aiBaseURL = apiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        appState.profile.aiModel = apiModel.trimmingCharacters(in: .whitespacesAndNewlines)
        try? appState.keychain.save(apiKey: apiKeyInput)
        appState.saveContext()
    }

    private func featureRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func statusPill(title: String, granted: Bool) -> some View {
        Label(title, systemImage: granted ? "checkmark.circle.fill" : "circle.dashed")
            .font(.caption.weight(.medium))
            .foregroundStyle(granted ? .green : .secondary)
    }
}
