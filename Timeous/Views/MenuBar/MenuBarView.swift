import SwiftUI

struct MenuBarView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var focusManager: FocusSessionManager
    let openPlanner: () -> Void
    let openSettings: () -> Void

    private var todaysSlots: [ScheduledSlot] {
        let cal = Calendar.current
        let now = Date()
        return appState.scheduledSlots.filter {
            ($0.status == .scheduled || $0.status == .inProgress) &&
            cal.isDate($0.startDate, inSameDayAs: now) &&
            $0.endDate > now
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar

            if let active = focusManager.activeSession {
                activeFocusSection(active)
            } else {
                freeStatusAndSuggestionSection
            }

            if !todaysSlots.isEmpty {
                Divider()
                upcomingSlotsSection
            }

            Divider()
            footerActions
        }
        .padding(14)
        .frame(width: 330)
        .preferredColorScheme(appState.profile.appTheme.colorScheme)
    }

    private var headerBar: some View {
        HStack {
            Label("Timeous", systemImage: "clock.badge.checkmark.fill")
                .font(.headline)
                .foregroundStyle(Color.accentColor)
            Spacer()
            if appState.isSyncing || appState.isAnalyzingAI {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button {
                    Task { await appState.refreshAll(triggerAI: false) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Sync Calendars & Reminders")
            }
        }
    }

    private func activeFocusSection(_ session: ActiveFocusSession) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(session.isPaused ? "Paused" : "In Focus", systemImage: session.isPaused ? "pause.circle.fill" : "flame.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(session.isPaused ? .orange : Color.accentColor)
                Spacer()
                Text(session.formattedRemaining(at: focusManager.nowTick))
                    .font(.title2.monospacedDigit().weight(.bold))
            }

            Text(session.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)

            HStack(spacing: 6) {
                Button {
                    focusManager.togglePause()
                } label: {
                    Label(session.isPaused ? "Resume" : "Pause", systemImage: session.isPaused ? "play.fill" : "pause.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("+15m") {
                    appState.extendActiveFocus(minutes: 15)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Reschedule Rest") {
                    appState.rescheduleRemainderOfActiveFocus()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 6) {
                if !appState.profile.strictReadOnlyReminders && session.reminderExternalID != nil {
                    Button {
                        appState.finishActiveFocus(completeLinkedReminder: true)
                    } label: {
                        Label("Complete Task", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button("Block Done") {
                        appState.finishActiveFocus(completeLinkedReminder: false)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Finish this calendar block while keeping the Reminder open")
                } else {
                    Button {
                        appState.finishActiveFocus(completeLinkedReminder: false)
                    } label: {
                        Label("Finish Block", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .help("Finish this Timeous calendar block (Reminders are kept strictly read-only)")
                }
            }
        }
        .padding(11)
        .background(Color.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
    }

    private var freeStatusAndSuggestionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let gap = appState.currentFreeGap {
                HStack(spacing: 6) {
                    Circle().fill(Color.green).frame(width: 8, height: 8)
                    Text("Free for \(formatDuration(gap.durationMinutes)) until \(gap.end.formatted(date: .omitted, time: .shortened))")
                        .font(.caption.weight(.semibold))
                }

                if let top = appState.nudgeProposals.first {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: top.energy.symbolName)
                                .font(.caption)
                                .foregroundStyle(top.energy.tintColor)
                            Text(top.title)
                                .font(.callout.weight(.semibold))
                                .lineLimit(2)
                            Spacer()
                            Text(formatDuration(top.durationMinutes))
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text(top.reason)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            Button {
                                appState.startFocus(on: top)
                            } label: {
                                Label("Start Now", systemImage: "play.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)

                            if appState.nudgeProposals.count > 1 {
                                Button("Next") {
                                    appState.cycleNudgeProposal()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                    .padding(10)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
                } else {
                    Text("No unscheduled tasks fit this gap.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 6) {
                    Circle().fill(Color.orange).frame(width: 8, height: 8)
                    Text("Busy right now or outside awake hours")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var upcomingSlotsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Up Next Today")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ForEach(todaysSlots.prefix(4)) { slot in
                HStack(spacing: 8) {
                    Text(slot.startDate.formatted(date: .omitted, time: .shortened))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .leading)
                    Text(slot.title)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Button {
                        appState.startFocus(on: slot)
                    } label: {
                        Image(systemName: "play.circle.fill")
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .help("Start Focus Timer")
                }
            }
        }
    }

    private var footerActions: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    openPlanner()
                } label: {
                    Label("Open Planner", systemImage: "calendar")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    openPlanner()
                    appState.generateAheadPlan()
                } label: {
                    Label("Plan Ahead", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack {
                if let pausedUntil = appState.nudgesPausedUntil, pausedUntil > Date() {
                    Button("Resume Nudges") {
                        appState.nudgesPausedUntil = nil
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                } else {
                    Menu("Snooze Nudges") {
                        Button("5 minutes") { appState.snoozeNudges(minutes: 5) }
                        Button("10 minutes") { appState.snoozeNudges(minutes: 10) }
                        Button("15 minutes") { appState.snoozeNudges(minutes: 15) }
                        Button("30 minutes") { appState.snoozeNudges(minutes: 30) }
                        Button("1 hour") { appState.snoozeNudges(minutes: 60) }
                    }
                    .menuStyle(.borderlessButton)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                }

                Spacer()

                Button("Settings…") {
                    openSettings()
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)

                Text("•").foregroundStyle(.tertiary)

                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.top, 2)
        }
    }
}
