import SwiftUI

struct iOSHabitsView: View {
    @ObservedObject var appState: iOSAppState
    var embeddedInSplit: Bool = false

    @State private var showAddSheet = false

    private let presets: [(title: String, symbol: String, color: String, count: Int, mins: Int, time: TimeOfDayPreference, tag: String)] = [
        ("Exercise / Run", "figure.run", "#E05263", 3, 45, .evening, "sports"),
        ("Deep Reading", "book.fill", "#4A7BD0", 4, 30, .evening, "reading"),
        ("Mindfulness / Walk", "leaf.fill", "#2E9E76", 5, 20, .midday, "lunch"),
        ("Inbox Zero & Review", "tray.fill", "#D68A27", 3, 25, .afternoon, "admin")
    ]

    var body: some View {
        List {
            if appState.habits.isEmpty {
                Section("Quick-Add Starter Habits") {
                    ForEach(presets, id: \.title) { preset in
                        Button {
                            appState.addHabit(
                                title: preset.title,
                                symbolName: preset.symbol,
                                colorHex: preset.color,
                                targetCountPerWeek: preset.count,
                                durationMinutes: preset.mins,
                                preferredTime: preset.time,
                                energy: .errand,
                                categoryTag: preset.tag
                            )
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: preset.symbol)
                                    .foregroundStyle(Color(hex: preset.color))
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(preset.title).foregroundStyle(.primary).font(.subheadline.weight(.medium))
                                    Text("\(preset.count)×/week • \(preset.mins)m • \(preset.time.displayName)")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "plus.circle.fill").foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            } else {
                let statsMap = Dictionary(uniqueKeysWithValues: appState.buildSchedulableHabits().map { ($0.id, $0) })
                Section("Weekly Habits") {
                    ForEach(appState.habits) { habit in
                        let done = statsMap[habit.id]?.alreadyCountThisWeek ?? 0
                        let progress = Double(min(done, habit.targetCountPerWeek)) / Double(max(1, habit.targetCountPerWeek))

                        HStack(spacing: 12) {
                            ZStack {
                                Circle().stroke(Color(hex: habit.colorHex).opacity(0.22), lineWidth: 3.5)
                                Circle()
                                    .trim(from: 0, to: progress)
                                    .stroke(Color(hex: habit.colorHex), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                Image(systemName: habit.symbolName)
                                    .font(.caption)
                                    .foregroundStyle(Color(hex: habit.colorHex))
                            }
                            .frame(width: 34, height: 34)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(habit.title)
                                    .font(.subheadline.weight(.semibold))
                                    .opacity(habit.isEnabled ? 1 : 0.45)
                                Text("\(done)/\(habit.targetCountPerWeek) this week • \(habit.durationMinutes)m • \(habit.preferredTime.displayName)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { habit.isEnabled },
                                set: {
                                    habit.isEnabled = $0
                                    appState.saveContext()
                                    appState.objectWillChange.send()
                                }
                            ))
                            .labelsHidden()
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                appState.deleteHabit(habit)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Habits")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            NavigationStack {
                iOSAddHabitSheet(appState: appState)
            }
        }
    }
}

private struct iOSAddHabitSheet: View {
    @ObservedObject var appState: iOSAppState
    @Environment(\.dismiss) private var dismiss

    @State private var title: String = ""
    @State private var symbolName: String = "heart.fill"
    @State private var colorHex: String = "#E05263"
    @State private var targetCount: Int = 3
    @State private var durationMinutes: Int = 45
    @State private var preferredTime: TimeOfDayPreference = .evening
    @State private var energy: EnergyLevel = .errand
    @State private var categoryTag: String = "sports"

    private let colors = ["#E05263", "#257DC7", "#2E9E76", "#D68A27", "#8B5CF6", "#EC4899"]

    var body: some View {
        Form {
            TextField("Habit name (e.g., Evening Run)", text: $title)
            Stepper("Frequency: \(targetCount)× / week", value: $targetCount, in: 1...7)
            Stepper("Duration: \(durationMinutes) min", value: $durationMinutes, in: 15...180, step: 5)
            Picker("Preferred time", selection: $preferredTime) {
                ForEach(TimeOfDayPreference.allCases) { p in Text(p.displayName).tag(p) }
            }
            Picker("Energy", selection: $energy) {
                ForEach(EnergyLevel.allCases) { e in Text(e.displayName).tag(e) }
            }
            TextField("Routine window tag (e.g. sports, lunch)", text: $categoryTag)

            HStack(spacing: 12) {
                Text("Color")
                Spacer()
                ForEach(colors, id: \.self) { hex in
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: 24, height: 24)
                        .overlay(Circle().stroke(Color.primary, lineWidth: colorHex == hex ? 2.5 : 0))
                        .onTapGesture { colorHex = hex }
                }
            }
        }
        .navigationTitle("New Habit")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") {
                    appState.addHabit(
                        title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                        symbolName: symbolName,
                        colorHex: colorHex,
                        targetCountPerWeek: targetCount,
                        durationMinutes: durationMinutes,
                        preferredTime: preferredTime,
                        energy: energy,
                        categoryTag: categoryTag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    )
                    dismiss()
                }
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
