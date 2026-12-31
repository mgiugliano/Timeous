import SwiftUI

struct HabitsView: View {
    @ObservedObject var appState: AppState
    @State private var showingAddSheet = false

    private let suggestedPresets: [(title: String, symbol: String, color: String, count: Int, mins: Int, time: TimeOfDayPreference, tag: String)] = [
        ("Exercise / Run", "figure.run", "#E05263", 3, 45, .evening, "sports"),
        ("Deep Reading", "book.fill", "#4A7BD0", 4, 30, .evening, "reading"),
        ("Mindfulness / Walk", "leaf.fill", "#2E9E76", 5, 20, .midday, "lunch"),
        ("Inbox Zero & Review", "tray.fill", "#D68A27", 3, 25, .afternoon, "admin")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Habits", systemImage: "heart.fill")
                    .font(.headline)
                    .foregroundStyle(Color(hex: "#E05263"))
                Spacer()
                Button {
                    showingAddSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Add recurring habit")
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            if appState.habits.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Timeful-style flexible habits automatically find open slots each week without crowding out your meetings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text("Quick-add starter habits:")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)

                    ForEach(suggestedPresets, id: \.title) { preset in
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
                            HStack {
                                Image(systemName: preset.symbol)
                                    .foregroundStyle(Color(hex: preset.color))
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(preset.title).font(.caption.weight(.medium))
                                    Text("\(preset.count)×/week • \(preset.mins)m • \(preset.time.displayName)")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "plus.circle")
                                    .foregroundStyle(.secondary)
                            }
                            .padding(8)
                            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                Spacer()
            } else {
                let schedulable = Dictionary(uniqueKeysWithValues: appState.buildSchedulableHabits().map { ($0.id, $0) })
                List {
                    ForEach(appState.habits) { habit in
                        let stats = schedulable[habit.id]
                        let doneCount = stats?.alreadyCountThisWeek ?? 0
                        let progress = Double(min(doneCount, habit.targetCountPerWeek)) / Double(max(1, habit.targetCountPerWeek))

                        HStack(spacing: 10) {
                            ZStack {
                                Circle()
                                    .stroke(Color(hex: habit.colorHex).opacity(0.22), lineWidth: 3.5)
                                Circle()
                                    .trim(from: 0, to: progress)
                                    .stroke(Color(hex: habit.colorHex), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                Image(systemName: habit.symbolName)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color(hex: habit.colorHex))
                            }
                            .frame(width: 32, height: 32)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(habit.title)
                                    .font(.subheadline.weight(.medium))
                                    .opacity(habit.isEnabled ? 1.0 : 0.45)
                                Text("\(doneCount)/\(habit.targetCountPerWeek) this week • \(habit.durationMinutes)m • \(habit.preferredTime.displayName)")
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
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                        }
                        .contextMenu {
                            Button(role: .destructive) {
                                appState.deleteHabit(habit)
                            } label: {
                                Label("Delete Habit", systemImage: "trash")
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            AddHabitSheet(appState: appState)
        }
    }
}

private struct AddHabitSheet: View {
    @ObservedObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var title: String = ""
    @State private var symbolName: String = "heart.fill"
    @State private var colorHex: String = "#E05263"
    @State private var targetCount: Int = 3
    @State private var durationMinutes: Int = 45
    @State private var preferredTime: TimeOfDayPreference = .evening
    @State private var energy: EnergyLevel = .errand
    @State private var categoryTag: String = "sports"

    private let symbols = ["heart.fill", "figure.run", "book.fill", "leaf.fill", "dumbbell.fill", "pianokeys", "paintbrush.fill", "cup.and.saucer.fill"]
    private let colors = ["#E05263", "#257DC7", "#2E9E76", "#D68A27", "#8B5CF6", "#EC4899"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New Recurring Habit")
                .font(.title3.weight(.semibold))

            Form {
                TextField("Habit name (e.g., Go for a run)", text: $title)
                Stepper("Frequency: \(targetCount)× per week", value: $targetCount, in: 1...7)
                Stepper("Session duration: \(durationMinutes) min", value: $durationMinutes, in: 15...180, step: 5)

                Picker("Preferred time", selection: $preferredTime) {
                    ForEach(TimeOfDayPreference.allCases) { pref in
                        Text(pref.displayName).tag(pref)
                    }
                }

                Picker("Energy", selection: $energy) {
                    ForEach(EnergyLevel.allCases) { level in
                        Text(level.displayName).tag(level)
                    }
                }

                TextField("Routine window tag (e.g. sports, lunch)", text: $categoryTag)

                HStack(spacing: 8) {
                    Text("Icon:")
                    ForEach(symbols, id: \.self) { sym in
                        Button {
                            symbolName = sym
                        } label: {
                            Image(systemName: sym)
                                .frame(width: 24, height: 24)
                                .background(symbolName == sym ? Color.accentColor.opacity(0.2) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 8) {
                    Text("Color:")
                    ForEach(colors, id: \.self) { hex in
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().stroke(Color.primary, lineWidth: colorHex == hex ? 2 : 0))
                            .onTapGesture { colorHex = hex }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Add Habit") {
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
                .buttonStyle(.borderedProminent)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
