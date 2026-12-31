import SwiftUI

struct TaskInspectorView: View {
    @ObservedObject var appState: AppState
    let reminder: ReminderSnapshot

    @State private var splitCount: Int = 2
    @State private var manualStartDate: Date = Date()
    @State private var newTagText: String = ""

    private var metadata: TaskMetadata? {
        appState.taskMetadataByExternalID[reminder.externalID]
    }

    private var linkedSlots: [ScheduledSlot] {
        appState.scheduledSlots.filter {
            $0.reminderExternalID == reminder.externalID && $0.status != .detached
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerSection
                Divider()
                if let meta = metadata {
                    estimationSection(meta: meta)
                    Divider()
                    splitScheduleSection(meta: meta)
                    Divider()
                    linkedSlotsSection
                }
            }
            .padding(16)
        }
        .frame(minWidth: 280, idealWidth: 310, maxWidth: 360)
        .background(Color(nsColor: .controlBackgroundColor))
        .onAppear {
            manualStartDate = nextQuarterHour(from: Date())
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color(hex: reminder.listColorHex))
                    .frame(width: 9, height: 9)
                Text(reminder.listTitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if let meta = metadata, meta.isAIAnalyzed {
                    Label("AI Assessed", systemImage: "sparkles")
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
            }

            Text(reminder.title)
                .font(.headline)
                .textSelection(.enabled)

            if let due = reminder.dueDate {
                Label("Due \(due.formatted(date: .abbreviated, time: .shortened))", systemImage: "calendar.badge.clock")
                    .font(.caption)
                    .foregroundStyle(due < Date() ? .red : .secondary)
            }

            if let notes = reminder.notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Apple Reminder Notes (kept untouched)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                    Text(notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(5)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func estimationSection(meta: TaskMetadata) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Scheduling Attributes")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    Task {
                        await appState.runAIAnalysis(for: [reminder], includeLocked: true)
                    }
                } label: {
                    Label("Re-analyze", systemImage: "sparkles")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(appState.isAnalyzingAI)
            }

            if !meta.aiRationale.isEmpty {
                Text(meta.aiRationale)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }

            // Duration
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Estimated Duration")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Text(formatDuration(meta.estimatedMinutes))
                        .font(.caption.monospacedDigit().weight(.semibold))
                }
                HStack(spacing: 4) {
                    ForEach([25, 45, 60, 90, 120, 180], id: \.self) { mins in
                        Button(formatDuration(mins)) {
                            meta.estimatedMinutes = mins
                            meta.isUserLocked = true
                            appState.saveContext()
                            appState.objectWillChange.send()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(meta.estimatedMinutes == mins ? .accentColor : .secondary)
                    }
                }
                Stepper("Fine tune: \(meta.estimatedMinutes) min", value: Binding(
                    get: { meta.estimatedMinutes },
                    set: {
                        meta.estimatedMinutes = max(15, min(480, $0))
                        meta.isUserLocked = true
                        appState.saveContext()
                        appState.objectWillChange.send()
                    }
                ), in: 15...480, step: 5)
                .font(.caption)
            }

            // Splittable controls
            Toggle("Allow splitting across multiple slots", isOn: Binding(
                get: { meta.isSplittable },
                set: {
                    meta.isSplittable = $0
                    meta.isUserLocked = true
                    appState.saveContext()
                    appState.objectWillChange.send()
                }
            ))
            .font(.caption)

            if meta.isSplittable {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Preferred chunk")
                            .font(.caption2).foregroundStyle(.secondary)
                        Stepper("\(meta.preferredChunkMinutes)m", value: Binding(
                            get: { meta.preferredChunkMinutes },
                            set: {
                                meta.preferredChunkMinutes = max(meta.minChunkMinutes, min(meta.estimatedMinutes, $0))
                                meta.isUserLocked = true
                                appState.saveContext()
                                appState.objectWillChange.send()
                            }
                        ), in: 15...180, step: 5)
                        .font(.caption)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Min chunk")
                            .font(.caption2).foregroundStyle(.secondary)
                        Stepper("\(meta.minChunkMinutes)m", value: Binding(
                            get: { meta.minChunkMinutes },
                            set: {
                                meta.minChunkMinutes = max(15, min(meta.preferredChunkMinutes, $0))
                                meta.isUserLocked = true
                                appState.saveContext()
                                appState.objectWillChange.send()
                            }
                        ), in: 15...120, step: 5)
                        .font(.caption)
                    }
                }
            }

            // Priority
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Priority Score")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Text("\(meta.priorityScore) / 100")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(meta.priorityScore >= 80 ? .red : .secondary)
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

            // Energy & Preferred Time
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
                    Label(level.displayName, systemImage: level.symbolName).tag(level)
                }
            }
            .font(.caption)

            Picker("Best Time", selection: Binding(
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
            .font(.caption)

            // Tags
            VStack(alignment: .leading, spacing: 6) {
                Text("Tags")
                    .font(.caption.weight(.medium))
                FlowTagRow(tags: meta.tags) { tagToRemove in
                    meta.tags = meta.tags.filter { $0 != tagToRemove }
                    meta.isUserLocked = true
                    appState.saveContext()
                    appState.objectWillChange.send()
                }
                HStack {
                    TextField("Add tag (e.g. sports, deep-work)", text: $newTagText)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                        .onSubmit { appendTag(to: meta) }
                    Button("Add") { appendTag(to: meta) }
                        .controlSize(.small)
                }
            }

            Toggle("Lock manual edits (skip auto AI overwrite)", isOn: Binding(
                get: { meta.isUserLocked },
                set: {
                    meta.isUserLocked = $0
                    appState.saveContext()
                    appState.objectWillChange.send()
                }
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    private func splitScheduleSection(meta: TaskMetadata) -> some View {
        let scheduled = appState.scheduledMinutes(for: reminder.externalID)
        let remaining = max(0, meta.estimatedMinutes - scheduled)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Quick Schedule / Split")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(formatDuration(remaining)) left")
                    .font(.caption)
                    .foregroundStyle(remaining == 0 ? .green : .secondary)
            }

            DatePicker("First slot start", selection: $manualStartDate, displayedComponents: [.date, .hourAndMinute])
                .font(.caption)

            HStack {
                Text("Subdivide into")
                    .font(.caption)
                Picker("", selection: $splitCount) {
                    Text("1 slot").tag(1)
                    Text("2 slots").tag(2)
                    Text("3 slots").tag(3)
                    Text("4 slots").tag(4)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            let perChunk = max(15, (max(meta.minChunkMinutes, remaining > 0 ? remaining : meta.estimatedMinutes)) / max(1, splitCount))
            Button {
                appState.scheduleTaskManually(
                    reminderExternalID: reminder.externalID,
                    startDate: manualStartDate,
                    totalMinutes: remaining > 0 ? remaining : meta.estimatedMinutes,
                    splitCount: splitCount
                )
            } label: {
                Label(
                    splitCount == 1
                        ? "Schedule \(formatDuration(perChunk)) Block"
                        : "Split into \(splitCount) × ~\(formatDuration(perChunk))",
                    systemImage: "calendar.badge.plus"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
    }

    private var linkedSlotsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Linked Calendar Blocks (\(linkedSlots.count))")
                .font(.subheadline.weight(.semibold))

            if linkedSlots.isEmpty {
                Text("Not scheduled on your \(appState.profile.timeousCalendarName) calendar yet. Drag this task onto the timeline or click Plan Ahead.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(linkedSlots) { slot in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                if slot.totalChunks > 1 {
                                    Text("Part \(slot.chunkIndex)/\(slot.totalChunks)")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                                }
                                Text(slot.startDate.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption.weight(.medium))
                            }
                            Text("\(formatDuration(slot.durationMinutes)) • \(slot.status.rawValue.capitalized)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if slot.status == .scheduled {
                            Button {
                                appState.startFocus(on: slot)
                            } label: {
                                Image(systemName: "play.fill")
                            }
                            .buttonStyle(.borderless)
                            .help("Start Focus Timer")
                        }
                        Button(role: .destructive) {
                            appState.unscheduleSlot(slot)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove from Calendar (Reminder stays intact)")
                    }
                    .padding(8)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private func appendTag(to meta: TaskMetadata) {
        let cleaned = newTagText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty else { return }
        if !meta.tags.contains(cleaned) {
            meta.tags = (meta.tags + [cleaned]).sorted()
            meta.isUserLocked = true
            appState.saveContext()
            appState.objectWillChange.send()
        }
        newTagText = ""
    }

    private func nextQuarterHour(from date: Date) -> Date {
        let secs = date.timeIntervalSinceReferenceDate
        let step: TimeInterval = 900
        return Date(timeIntervalSinceReferenceDate: ceil(secs / step) * step)
    }
}

struct FlowTagRow: View {
    let tags: [String]
    let onRemove: (String) -> Void

    var body: some View {
        if tags.isEmpty {
            Text("No tags yet")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(tags, id: \.self) { tag in
                    HStack(spacing: 4) {
                        Text("#\(tag)")
                            .font(.caption2)
                            .lineLimit(1)
                        Button {
                            onRemove(tag)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                }
            }
        }
    }
}
