import SwiftUI

struct iOSOnboardingView: View {
    @ObservedObject var appState: iOSAppState
    @State private var step: Int = 0

    @State private var apiBaseURL: String = ""
    @State private var apiModel: String = ""
    @State private var apiKeyInput: String = ""
    @State private var testStatus: String?
    @State private var isTestingAPI: Bool = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    ForEach(0..<4, id: \.self) { idx in
                        Capsule()
                            .fill(idx <= step ? Color.accentColor : Color.secondary.opacity(0.25))
                            .frame(height: 4)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                Form {
                    switch step {
                    case 0: permissionsSection
                    case 1: sourcesSection
                    case 2: rhythmSection
                    default: aiSection
                    }
                }

                HStack {
                    if step > 0 {
                        Button("Back") { step -= 1 }
                            .buttonStyle(.bordered)
                    }
                    Spacer()
                    if step < 3 {
                        Button("Continue") { step += 1 }
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button("Finish & Start") {
                            persistAISettings()
                            appState.completeOnboarding()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(16)
                .background(.bar)
            }
            .navigationTitle("Welcome to Timeous")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear {
            apiBaseURL = appState.profile.aiBaseURL
            apiModel = appState.profile.aiModel
            apiKeyInput = appState.keychain.loadAPIKey() ?? ""
        }
    }

    @ViewBuilder
    private var permissionsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label("Works Harmoniously With Timeous for Mac", systemImage: "laptopcomputer.and.iphone")
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)
                Text("Timeous on iPhone & iPad shares your iCloud \"Timeous\" calendar with your Mac and automatically adopts blocks scheduled on either device—so tasks are never double-booked.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 6) {
                Text("Why iOS asks for Full Access")
                    .font(.subheadline.weight(.semibold))
                Text("Apple's EventKit does not offer a read-only or per-calendar tier. In code, Timeous enforces a hard calendar-ID write guard so it never modifies any calendar except \"Timeous\", and never alters your Apple Reminder notes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }

        Section("Permissions") {
            HStack {
                Label("Calendars", systemImage: appState.eventKit.hasCalendarAccess ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(appState.eventKit.hasCalendarAccess ? .green : .secondary)
                Spacer()
                Label("Reminders", systemImage: appState.eventKit.hasRemindersAccess ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(appState.eventKit.hasRemindersAccess ? .green : .secondary)
            }

            Button {
                Task { await appState.requestCalendarAndRemindersPermissions() }
            } label: {
                Label("Grant Calendar & Reminders Access", systemImage: "lock.open.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    private var sourcesSection: some View {
        Section("Busy Calendars to Consolidate") {
            ForEach(appState.calendars) { cal in
                Toggle(isOn: Binding(
                    get: { appState.profile.busyCalendarIDs.contains(cal.id) },
                    set: { on in
                        var set = appState.profile.busyCalendarIDs
                        if on { set.insert(cal.id) } else { set.remove(cal.id) }
                        appState.profile.busyCalendarIDs = set
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                )) {
                    HStack {
                        Circle().fill(Color(hex: cal.colorHex)).frame(width: 9, height: 9)
                        Text(cal.title)
                        Spacer()
                        Text(cal.sourceTitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }

        Section("Watched Apple Reminders Lists") {
            ForEach(appState.reminderLists) { list in
                Toggle(isOn: Binding(
                    get: { appState.profile.watchedReminderListIDs.contains(list.id) },
                    set: { on in
                        var set = appState.profile.watchedReminderListIDs
                        if on { set.insert(list.id) } else { set.remove(list.id) }
                        appState.profile.watchedReminderListIDs = set
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                )) {
                    HStack {
                        Circle().fill(Color(hex: list.colorHex)).frame(width: 9, height: 9)
                        Text(list.title)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var rhythmSection: some View {
        Section("Your Daily Rhythm") {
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
                    ForEach(Chronotype.allCases) { type in Text(type.displayName).tag(type) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                Text(appState.profile.chronotype.descriptionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Stepper("Day starts: \(formatMinutesOfDay(appState.profile.wakeMinutes))", value: Binding(
                get: { appState.profile.wakeMinutes },
                set: {
                    appState.profile.wakeMinutes = $0
                    appState.saveContext()
                    appState.objectWillChange.send()
                }
            ), in: 240...720, step: 30)

            Stepper("Day ends: \(formatMinutesOfDay(appState.profile.sleepMinutes))", value: Binding(
                get: { appState.profile.sleepMinutes },
                set: {
                    appState.profile.sleepMinutes = $0
                    appState.saveContext()
                    appState.objectWillChange.send()
                }
            ), in: 1080...1410, step: 30)

            Toggle("Auto-delete remaining future blocks when a Reminder is checked off early", isOn: Binding(
                get: { appState.profile.autoDeleteFutureSlotsOnReminderCompletion },
                set: {
                    appState.profile.autoDeleteFutureSlotsOnReminderCompletion = $0
                    appState.saveContext()
                    appState.objectWillChange.send()
                }
            ))
        }
    }

    @ViewBuilder
    private var aiSection: some View {
        Section("OpenAI-Compatible AI Provider (Optional)") {
            Text("Works with OpenAI, OpenRouter, Ollama, LM Studio, or Tailscale/LAN endpoints (http://100.x.x.x:port/v1). Calendar event titles are never sent.")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField("Base URL", text: $apiBaseURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField("Model Name", text: $apiModel)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("API Key (stored in iOS Keychain)", text: $apiKeyInput)

            Button {
                persistAISettings()
                isTestingAPI = true
                testStatus = nil
                Task {
                    let res = await appState.testAIConnection(baseURL: apiBaseURL, apiKey: apiKeyInput, model: apiModel)
                    isTestingAPI = false
                    switch res {
                    case .success(let reply): testStatus = "Connected: \(reply)"
                    case .failure(let err): testStatus = err.localizedDescription
                    }
                }
            } label: {
                if isTestingAPI { ProgressView() } else { Label("Test Connection", systemImage: "network") }
            }
            .disabled(isTestingAPI)

            if let testStatus {
                Text(testStatus)
                    .font(.caption)
                    .foregroundStyle(testStatus.hasPrefix("Connected") ? .green : .red)
            }
        }
    }

    private func persistAISettings() {
        appState.profile.aiBaseURL = apiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        appState.profile.aiModel = apiModel.trimmingCharacters(in: .whitespacesAndNewlines)
        try? appState.keychain.save(apiKey: apiKeyInput)
        appState.saveContext()
    }
}
