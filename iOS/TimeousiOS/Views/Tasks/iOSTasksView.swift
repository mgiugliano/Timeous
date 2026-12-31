import SwiftUI

struct iOSTasksView: View {
    @ObservedObject var appState: iOSAppState
    var embeddedInSplit: Bool = false

    @State private var searchText: String = ""
    @State private var sortOption: TaskSortOption = .urgency

    private var filteredAndSorted: [ReminderSnapshot] {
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

    private var groupedByList: [(listTitle: String, items: [ReminderSnapshot])] {
        let dict = Dictionary(grouping: filteredAndSorted, by: \.listTitle)
        return dict.keys.sorted().map { ($0, dict[$0] ?? []) }
    }

    var body: some View {
        Group {
            if !appState.eventKit.hasRemindersAccess {
                ContentUnavailableView {
                    Label("Reminders Access Needed", systemImage: "checklist")
                } description: {
                    Text("Grant Reminders access so Timeous can analyze and schedule your tasks without deleting them.")
                } actions: {
                    Button("Grant Access") {
                        Task { await appState.requestCalendarAndRemindersPermissions() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if filteredAndSorted.isEmpty {
                ContentUnavailableView(
                    appState.reminders.isEmpty ? "All Clear" : "No Matches",
                    systemImage: "checkmark.seal",
                    description: Text(appState.reminders.isEmpty ? "No incomplete reminders in your watched lists." : "Try a different search filter.")
                )
            } else {
                List {
                    if sortOption == .list {
                        ForEach(groupedByList, id: \.listTitle) { group in
                            Section("\(group.listTitle) (\(group.items.count))") {
                                ForEach(group.items) { rem in
                                    rowButton(for: rem, showList: false)
                                }
                            }
                        }
                    } else {
                        Section("Sorted by \(sortOption.displayName) • \(filteredAndSorted.count)") {
                            ForEach(filteredAndSorted) { rem in
                                rowButton(for: rem, showList: true)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .refreshable {
                    await appState.refreshAll(triggerAI: false, showSyncReport: true)
                }
            }
        }
        .searchable(text: $searchText, prompt: "Filter reminders")
        .navigationTitle("Tasks")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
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
                }

                Button {
                    Task { await appState.runAIAnalysis(includeLocked: false) }
                } label: {
                    if appState.isAnalyzingAI {
                        ProgressView()
                    } else {
                        Image(systemName: "sparkles")
                    }
                }
                .disabled(appState.isAnalyzingAI)
            }
        }
    }

    private func rowButton(for rem: ReminderSnapshot, showList: Bool) -> some View {
        let meta = appState.taskMetadataByExternalID[rem.externalID]
        let est = meta?.estimatedMinutes ?? 45
        let scheduled = appState.scheduledMinutes(for: rem.externalID)
        let progress = min(1.0, Double(scheduled) / Double(max(1, est)))
        let energy = meta?.energy ?? .medium

        return Button {
            appState.selectedTaskExternalID = rem.externalID
            appState.inspectedReminder = rem
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 8) {
                    Circle()
                        .fill(Color(hex: rem.listColorHex))
                        .frame(width: 8, height: 8)
                        .padding(.top, 5)
                    Text(rem.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Spacer()
                    Text(formatDuration(est))
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(energy.tintColor.opacity(0.16), in: Capsule())
                        .foregroundStyle(energy.tintColor)
                }

                HStack(spacing: 8) {
                    Label(energy.displayName, systemImage: energy.symbolName)
                        .font(.caption2)
                        .foregroundStyle(energy.tintColor)
                    if let meta {
                        Text("P\(meta.priorityScore)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(meta.priorityScore >= 80 ? .red : .secondary)
                    }
                    if showList {
                        Text(rem.listTitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let due = rem.dueDate {
                        Text(due.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption2)
                            .foregroundStyle(due < Date() ? .red : .secondary)
                    }
                    Spacer()
                    if scheduled > 0 {
                        Text("\(formatDuration(scheduled))/\(formatDuration(est))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(progress >= 1.0 ? .green : .secondary)
                    }
                }

                if scheduled > 0 {
                    ProgressView(value: progress)
                        .tint(progress >= 1.0 ? .green : energy.tintColor)
                }
            }
            .padding(.vertical, 2)
        }
    }
}

// MARK: - Task Inspector Sheet

struct iOSTaskInspectorView: View {
    @ObservedObject var appState: iOSAppState
    let reminder: ReminderSnapshot
    @Environment(\.dismiss) private var dismiss

    @State private var splitCount: Int = 2
    @State private var manualStartDate: Date = Date().addingTimeInterval(900)
    @State private var newTag: String = ""

    private var metadata: TaskMetadata? {
        appState.taskMetadataByExternalID[reminder.externalID]
    }

    private var linkedSlots: [ScheduledSlot] {
        appState.scheduledSlots.filter { $0.reminderExternalID == reminder.externalID && $0.status != .detached }
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Circle().fill(Color(hex: reminder.listColorHex)).frame(width: 9, height: 9)
                        Text(reminder.listTitle).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if metadata?.isAIAnalyzed == true {
                            Label("AI Assessed", systemImage: "sparkles")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    Text(reminder.title).font(.headline)
                    if let due = reminder.dueDate {
                        Label("Due \(due.formatted(date: .abbreviated, time: .shortened))", systemImage: "calendar.badge.clock")
                            .font(.caption)
                            .foregroundStyle(due < Date() ? .red : .secondary)
                    }
                    if let notes = reminder.notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(notes)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                    }
                }
            }

            if let meta = metadata {
                Section("Scheduling Attributes") {
                    if !meta.aiRationale.isEmpty {
                        Text(meta.aiRationale)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Stepper("Duration: \(formatDuration(meta.estimatedMinutes))", value: Binding(
                        get: { meta.estimatedMinutes },
                        set: {
                            meta.estimatedMinutes = max(15, min(480, $0))
                            meta.isUserLocked = true
                            appState.saveContext()
                            appState.objectWillChange.send()
                        }
                    ), in: 15...480, step: 5)

                    Toggle("Allow splitting across slots", isOn: Binding(
                        get: { meta.isSplittable },
                        set: {
                            meta.isSplittable = $0
                            meta.isUserLocked = true
                            appState.saveContext()
                            appState.objectWillChange.send()
                        }
                    ))

                    if meta.isSplittable {
                        Stepper("Preferred chunk: \(meta.preferredChunkMinutes)m", value: Binding(
                            get: { meta.preferredChunkMinutes },
                            set: {
                                meta.preferredChunkMinutes = max(meta.minChunkMinutes, min(meta.estimatedMinutes, $0))
                                meta.isUserLocked = true
                                appState.saveContext()
                                appState.objectWillChange.send()
                            }
                        ), in: 15...180, step: 5)
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Priority")
                            Spacer()
                            Text("\(meta.priorityScore) / 100").foregroundStyle(.secondary)
                        }
                        Slider(value: Binding(
                            get: { Double(meta.priorityScore) },
                            set: {
                                meta.priorityScore = Int($0)
                                meta.isUserLocked = true
                                appState.saveContext()
                                appState.objectWillChange.send()
                            }
                        ), in: 1...100, step: 1)
                    }

                    Picker("Energy", selection: Binding(
                        get: { meta.energy },
                        set: {
                            meta.energy = $0
                            meta.isUserLocked = true
                            appState.saveContext()
                            appState.objectWillChange.send()
                        }
                    )) {
                        ForEach(EnergyLevel.allCases) { level in
                            Text(level.displayName).tag(level)
                        }
                    }

                    Picker("Preferred Time", selection: Binding(
                        get: { meta.preferredTime },
                        set: {
                            meta.preferredTime = $0
                            meta.isUserLocked = true
                            appState.saveContext()
                            appState.objectWillChange.send()
                        }
                    )) {
                        ForEach(TimeOfDayPreference.allCases) { pref in
                            Text(pref.displayName).tag(pref)
                        }
                    }

                    HStack {
                        TextField("Add tag (e.g. sports)", text: $newTag)
                        Button("Add") {
                            let cleaned = newTag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            if !cleaned.isEmpty && !meta.tags.contains(cleaned) {
                                meta.tags = (meta.tags + [cleaned]).sorted()
                                meta.isUserLocked = true
                                appState.saveContext()
                                appState.objectWillChange.send()
                            }
                            newTag = ""
                        }
                    }
                    if !meta.tags.isEmpty {
                        Text(meta.tags.map { "#\($0)" }.joined(separator: "  "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Toggle("Lock manual edits", isOn: Binding(
                        get: { meta.isUserLocked },
                        set: {
                            meta.isUserLocked = $0
                            appState.saveContext()
                            appState.objectWillChange.send()
                        }
                    ))

                    Button {
                        Task { await appState.runAIAnalysis(for: [reminder], includeLocked: true) }
                    } label: {
                        Label("Re-analyze with AI", systemImage: "sparkles")
                    }
                    .disabled(appState.isAnalyzingAI)
                }

                Section("Schedule / Split onto Calendar") {
                    DatePicker("First slot start", selection: $manualStartDate)
                    Picker("Subdivide into", selection: $splitCount) {
                        Text("1 slot").tag(1)
                        Text("2 slots").tag(2)
                        Text("3 slots").tag(3)
                        Text("4 slots").tag(4)
                    }
                    .pickerStyle(.segmented)

                    let remaining = max(0, meta.estimatedMinutes - appState.scheduledMinutes(for: reminder.externalID))
                    Button {
                        appState.scheduleTaskManually(
                            reminderExternalID: reminder.externalID,
                            startDate: manualStartDate,
                            totalMinutes: remaining > 0 ? remaining : meta.estimatedMinutes,
                            splitCount: splitCount
                        )
                        dismiss()
                    } label: {
                        Label("Schedule on \(appState.profile.timeousCalendarName) Calendar", systemImage: "calendar.badge.plus")
                    }
                }
            }

            Section("Linked Calendar Blocks (\(linkedSlots.count))") {
                if linkedSlots.isEmpty {
                    Text("Not scheduled yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(linkedSlots) { slot in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(slot.startDate.formatted(date: .abbreviated, time: .shortened))
                                    .font(.subheadline.weight(.medium))
                                Text("\(formatDuration(slot.durationMinutes)) • \(slot.totalChunks > 1 ? "Part \(slot.chunkIndex)/\(slot.totalChunks) • " : "")\(slot.status.rawValue.capitalized)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if slot.status == .scheduled {
                                Button {
                                    appState.startFocus(on: slot)
                                    dismiss()
                                } label: {
                                    Image(systemName: "play.circle.fill")
                                        .font(.title3)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                appState.unscheduleSlot(slot)
                            } label: {
                                Label("Unschedule", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Task Inspector")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { dismiss() }
            }
        }
    }
}
