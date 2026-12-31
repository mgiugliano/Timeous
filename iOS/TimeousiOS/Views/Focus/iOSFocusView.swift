import SwiftUI

struct iOSFocusView: View {
    @ObservedObject var appState: iOSAppState
    @ObservedObject var focusManager: FocusSessionManager
    var embeddedInSplit: Bool = false

    private var todaysSlots: [ScheduledSlot] {
        let cal = Calendar.current
        let now = Date()
        return appState.scheduledSlots.filter {
            ($0.status == .scheduled || $0.status == .inProgress) &&
            cal.isDate($0.startDate, inSameDayAs: now) &&
            $0.endDate > now
        }
    }

    private var currentProposal: ScheduleProposal? {
        guard !appState.nudgeProposals.isEmpty else { return nil }
        return appState.nudgeProposals[min(appState.activeNudgeIndex, appState.nudgeProposals.count - 1)]
    }

    var body: some View {
        List {
            if let session = focusManager.activeSession {
                Section("Active Focus Session") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label(session.isPaused ? "Paused" : "In Focus", systemImage: session.isPaused ? "pause.circle.fill" : "flame.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(session.isPaused ? .orange : Color.accentColor)
                            Spacer()
                            Text(session.formattedRemaining(at: focusManager.nowTick))
                                .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                        }

                        Text(session.title)
                            .font(.headline)

                        HStack(spacing: 8) {
                            Button {
                                focusManager.togglePause()
                            } label: {
                                Label(session.isPaused ? "Resume" : "Pause", systemImage: session.isPaused ? "play.fill" : "pause.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)

                            Button("+15m") {
                                appState.extendActiveFocus(minutes: 15)
                            }
                            .buttonStyle(.bordered)
                        }

                        if !appState.profile.strictReadOnlyReminders && session.reminderExternalID != nil {
                            Button {
                                appState.finishActiveFocus(completeLinkedReminder: true)
                            } label: {
                                Label("Complete Task (Checks Off Reminder)", systemImage: "checkmark.circle.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)

                            HStack(spacing: 8) {
                                Button("Block Done") {
                                    appState.finishActiveFocus(completeLinkedReminder: false)
                                }
                                .buttonStyle(.bordered)
                                .frame(maxWidth: .infinity)

                                Button("Reschedule Rest") {
                                    appState.rescheduleRemainderOfActiveFocus()
                                }
                                .buttonStyle(.bordered)
                                .frame(maxWidth: .infinity)
                            }
                        } else {
                            Button {
                                appState.finishActiveFocus(completeLinkedReminder: false)
                            } label: {
                                Label("Finish Block", systemImage: "checkmark.circle.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)

                            Button("Reschedule Remainder") {
                                appState.rescheduleRemainderOfActiveFocus()
                            }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.vertical, 6)
                }
            } else {
                Section("Open Slot Right Now") {
                    if let paused = appState.nudgesPausedUntil, paused > Date() {
                        HStack {
                            Text("Suggestions snoozed until \(paused.formatted(date: .omitted, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Resume") {
                                appState.nudgesPausedUntil = nil
                                appState.refreshCurrentFreeGap()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    } else if let gap = appState.currentFreeGap, let proposal = currentProposal {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Circle().fill(Color.green).frame(width: 8, height: 8)
                                Text("\(formatDuration(gap.durationMinutes)) free until \(gap.end.formatted(date: .omitted, time: .shortened))")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.green)
                                Spacer()
                                Text(formatDuration(proposal.durationMinutes))
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(proposal.energy.tintColor.opacity(0.16), in: Capsule())
                                    .foregroundStyle(proposal.energy.tintColor)
                            }

                            Text(proposal.title)
                                .font(.headline)

                            Text("\(proposal.listTitle) • \(proposal.reason)")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            HStack(spacing: 8) {
                                Button {
                                    appState.startFocus(on: proposal)
                                } label: {
                                    Label("Start Now", systemImage: "play.fill")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)

                                if appState.nudgeProposals.count > 1 {
                                    Button("Next") {
                                        appState.cycleNudgeProposal()
                                    }
                                    .buttonStyle(.bordered)
                                }

                                Menu("Snooze") {
                                    Button("5 minutes") { appState.snoozeNudges(minutes: 5) }
                                    Button("10 minutes") { appState.snoozeNudges(minutes: 10) }
                                    Button("15 minutes") { appState.snoozeNudges(minutes: 15) }
                                    Button("30 minutes") { appState.snoozeNudges(minutes: 30) }
                                    Button("1 hour") { appState.snoozeNudges(minutes: 60) }
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 4)
                    } else {
                        Label("Currently busy or no matching tasks for this gap.", systemImage: "clock")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !todaysSlots.isEmpty {
                Section("Up Next Today") {
                    ForEach(todaysSlots) { slot in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(slot.title).font(.subheadline.weight(.semibold))
                                Text("\(slot.startDate.formatted(date: .omitted, time: .shortened))–\(slot.endDate.formatted(date: .omitted, time: .shortened)) • \(formatDuration(slot.durationMinutes))")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                appState.startFocus(on: slot)
                            } label: {
                                Image(systemName: "play.circle.fill").font(.title2)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }

            Section("Adaptive Learning Insights") {
                ForEach(appState.adaptiveLearner.learnedInsights(), id: \.self) { insight in
                    Label(insight, systemImage: "brain.head.profile")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Focus")
        .refreshable {
            await appState.refreshAll(triggerAI: false, showSyncReport: true)
        }
    }
}
