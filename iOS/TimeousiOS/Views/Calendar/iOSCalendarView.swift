import SwiftUI

enum iOSCalendarViewMode: String, CaseIterable, Identifiable {
    case day
    case threeDays
    case week
    case month
    case agenda

    var id: String { rawValue }

    var label: String {
        switch self {
        case .day: "Day"
        case .threeDays: "3D"
        case .week: "Week"
        case .month: "Month"
        case .agenda: "Agenda"
        }
    }

    var timelineDayCount: Int {
        switch self {
        case .day: 1
        case .threeDays: 3
        case .week: 7
        case .month: 30
        case .agenda: 30
        }
    }

    func stepDate(_ date: Date, direction: Int, calendar: Calendar = .current) -> Date {
        switch self {
        case .day:
            return calendar.date(byAdding: .day, value: direction, to: date) ?? date
        case .threeDays:
            return calendar.date(byAdding: .day, value: direction * 3, to: date) ?? date
        case .week:
            return calendar.date(byAdding: .day, value: direction * 7, to: date) ?? date
        case .month:
            return calendar.date(byAdding: .month, value: direction, to: date) ?? date
        case .agenda:
            return calendar.date(byAdding: .day, value: direction * 7, to: date) ?? date
        }
    }
}

struct iOSCalendarView: View {
    @ObservedObject var appState: iOSAppState
    @Binding var anchorDate: Date
    @Binding var viewMode: iOSCalendarViewMode

    @State private var selectedSlotForSheet: ScheduledSlot?

    var body: some View {
        VStack(spacing: 0) {
            // Compact view-mode & date controls bar
            HStack(spacing: 8) {
                Button {
                    step(-1)
                } label: {
                    Image(systemName: "chevron.left")
                }

                Button("Today") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        anchorDate = Calendar.current.startOfDay(for: Date())
                    }
                }
                .font(.caption.weight(.semibold))

                Button {
                    step(1)
                } label: {
                    Image(systemName: "chevron.right")
                }

                Spacer(minLength: 4)

                Picker("View", selection: $viewMode) {
                    ForEach(iOSCalendarViewMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 260)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(uiColor: .secondarySystemBackground))

            // Ghost proposal review bar
            if !appState.ghostProposals.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "wand.and.stars")
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(appState.ghostProposals.count) proposed block\(appState.ghostProposals.count == 1 ? "" : "s")")
                            .font(.caption.weight(.semibold))
                        Text("Tap ✓ individually or Commit All")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Discard") { appState.clearGhostProposals() }
                        .font(.caption)
                    Button("Commit All") { appState.commitAllGhostProposals() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.accentColor.opacity(0.12))
            }

            if let error = appState.errorMessage {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(error).font(.caption2)
                    Spacer()
                    Button("Dismiss") { appState.errorMessage = nil }.font(.caption2)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.12))
            } else if let status = appState.statusMessage {
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                    Text(status).font(.caption2)
                    Spacer()
                    Button { appState.statusMessage = nil } label: {
                        Image(systemName: "xmark").font(.caption2)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.accentColor.opacity(0.08))
            }

            Divider()

            // Main Calendar Canvas with horizontal swipe navigation
            Group {
                switch viewMode {
                case .day, .threeDays, .week:
                    iOSTimelineGridView(
                        appState: appState,
                        anchorDate: anchorDate,
                        dayCount: viewMode.timelineDayCount,
                        onSelectSlot: { selectedSlotForSheet = $0 }
                    )
                case .month:
                    iOSMonthGridView(appState: appState, anchorDate: anchorDate) { tappedDay in
                        anchorDate = tappedDay
                        viewMode = .day
                    }
                case .agenda:
                    iOSAgendaListView(appState: appState, anchorDate: anchorDate, onSelectSlot: { selectedSlotForSheet = $0 })
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 36)
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        guard abs(dx) > abs(dy) * 1.6, abs(dx) > 55 else { return }
                        if dx < 0 {
                            step(1)
                        } else {
                            step(-1)
                        }
                    }
            )
        }
        .navigationTitle(anchorDate.formatted(.dateTime.month(.abbreviated).year()))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Button("Plan Today (1d)") { appState.generateAheadPlan(horizonDays: 1) }
                    Button("Plan Next 3 Days") { appState.generateAheadPlan(horizonDays: 3) }
                    Button("Plan Work Week (5d)") { appState.generateAheadPlan(horizonDays: 5) }
                    Button("Plan Full Week (7d)") { appState.generateAheadPlan(horizonDays: 7) }
                    Divider()
                    Button("Plan Next 14 Days") { appState.generateAheadPlan(horizonDays: 14) }
                    Button("Plan Next 30 Days") { appState.generateAheadPlan(horizonDays: 30) }
                } label: {
                    Image(systemName: "wand.and.stars")
                }

                Button {
                    Task { await appState.refreshAll(triggerAI: false, showSyncReport: true) }
                } label: {
                    if appState.isSyncing {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(appState.isSyncing)
            }
        }
        .onChange(of: anchorDate) { _, newDate in
            appState.ensureEventsLoaded(covering: newDate)
        }
        .sheet(item: $selectedSlotForSheet) { slot in
            iOSSlotActionSheet(appState: appState, slot: slot)
                .presentationDetents([.medium])
        }
    }

    private func step(_ direction: Int) {
        withAnimation(.easeInOut(duration: 0.16)) {
            anchorDate = viewMode.stepDate(anchorDate, direction: direction)
        }
        appState.ensureEventsLoaded(covering: anchorDate)
    }
}

// MARK: - Hourly Multi-Day Timeline

private struct iOSTimelineGridView: View {
    @ObservedObject var appState: iOSAppState
    let anchorDate: Date
    let dayCount: Int
    let onSelectSlot: (ScheduledSlot) -> Void

    private let hourHeight: CGFloat = 58
    private let gutterWidth: CGFloat = 44

    private var startHour: Int { max(5, (appState.profile.wakeMinutes / 60) - 1) }
    private var endHour: Int { min(24, ((appState.profile.sleepMinutes + 59) / 60) + 1) }

    private var displayedDays: [Date] {
        let cal = Calendar.current
        let base = cal.startOfDay(for: anchorDate)
        return (0..<dayCount).compactMap { cal.date(byAdding: .day, value: $0, to: base) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Compact date header row (fixed height!)
            HStack(spacing: 0) {
                Color.clear.frame(width: gutterWidth, height: 1)
                ForEach(displayedDays, id: \.self) { day in
                    let isToday = Calendar.current.isDateInToday(day)
                    VStack(spacing: 2) {
                        Text(day.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(isToday ? Color.accentColor : .secondary)
                        Text(day.formatted(.dateTime.day()))
                            .font(.subheadline.weight(isToday ? .bold : .medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(isToday ? Color.accentColor.opacity(0.18) : Color.clear, in: Capsule())
                            .foregroundStyle(isToday ? Color.accentColor : .primary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .background(Color(uiColor: .secondarySystemBackground))

            Divider()

            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    ZStack(alignment: .topTrailing) {
                        Color.clear.frame(width: gutterWidth, height: CGFloat(endHour - startHour) * hourHeight)
                        ForEach(startHour..<endHour, id: \.self) { hour in
                            Text(String(format: "%02d", hour))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .padding(.trailing, 6)
                                .offset(y: CGFloat(hour - startHour) * hourHeight - 6)
                        }
                    }

                    ForEach(displayedDays, id: \.self) { day in
                        dayColumn(for: day)
                            .frame(maxWidth: .infinity)
                        if day != displayedDays.last {
                            Divider()
                        }
                    }
                }
                .padding(.vertical, 8)
            }
        }
        .background(Color(uiColor: .systemBackground))
    }

    private func dayColumn(for day: Date) -> some View {
        let cal = Calendar.current
        let totalHeight = CGFloat(endHour - startHour) * hourHeight
        let weekday = cal.component(.weekday, from: day)

        let dayEvents = appState.events.filter { !$0.isAllDay && !$0.isTimeousManaged && cal.isDate($0.startDate, inSameDayAs: day) }
        let daySlots = appState.scheduledSlots.filter {
            ($0.status == .scheduled || $0.status == .inProgress || $0.status == .completed) &&
            cal.isDate($0.startDate, inSameDayAs: day)
        }
        let dayGhosts = appState.ghostProposals.filter { cal.isDate($0.startDate, inSameDayAs: day) }
        let protectedForDay = appState.profile.protectedBlocks.filter { $0.isEnabled && $0.weekdays.contains(weekday) }

        return GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(startHour..<endHour, id: \.self) { hour in
                    Rectangle()
                        .fill(Color.secondary.opacity(0.15))
                        .frame(height: 0.75)
                        .offset(y: CGFloat(hour - startHour) * hourHeight)
                }

                ForEach(protectedForDay) { block in
                    let top = yOffset(minutesOfDay: block.startMinutes)
                    let h = max(16, CGFloat(block.endMinutes - block.startMinutes) / 60.0 * hourHeight)
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.secondary.opacity(0.09))
                        .overlay(alignment: .topLeading) {
                            Text(block.name)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.tertiary)
                                .padding(3)
                        }
                        .frame(width: max(0, geo.size.width - 4), height: h)
                        .offset(x: 2, y: top)
                }

                ForEach(dayEvents) { ev in
                    let top = yOffset(for: ev.startDate)
                    let h = max(18, CGFloat(ev.durationMinutes) / 60.0 * hourHeight)
                    HStack(spacing: 0) {
                        Rectangle().fill(Color(hex: ev.calendarColorHex)).frame(width: 3)
                        Text(ev.title)
                            .font(.system(size: 10.5, weight: .medium))
                            .lineLimit(2)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                        Spacer(minLength: 0)
                    }
                    .frame(width: max(0, geo.size.width - 4), height: h, alignment: .topLeading)
                    .background(Color(hex: ev.calendarColorHex).opacity(0.16), in: RoundedRectangle(cornerRadius: 5))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .offset(x: 2, y: top)
                }

                ForEach(daySlots) { slot in
                    let accent = slot.isHabitSlot ? Color(hex: "#E05263") : slot.energy.tintColor
                    let top = yOffset(for: slot.startDate)
                    let h = max(24, CGFloat(slot.durationMinutes) / 60.0 * hourHeight)
                    Button {
                        onSelectSlot(slot)
                    } label: {
                        HStack(spacing: 0) {
                            Rectangle().fill(accent).frame(width: 3.5)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(slot.totalChunks > 1 ? "\(slot.title) (\(slot.chunkIndex)/\(slot.totalChunks))" : slot.title)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                if slot.durationMinutes >= 40 {
                                    Text(slot.startDate.formatted(date: .omitted, time: .shortened))
                                        .font(.system(size: 9).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            Spacer(minLength: 0)
                        }
                        .frame(width: max(0, geo.size.width - 4), height: h, alignment: .topLeading)
                        .background(accent.opacity(slot.status == .completed ? 0.14 : 0.26), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(accent.opacity(0.7), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 2, y: top)
                }

                ForEach(dayGhosts) { ghost in
                    let accent = ghost.energy.tintColor
                    let top = yOffset(for: ghost.startDate)
                    let h = max(26, CGFloat(ghost.durationMinutes) / 60.0 * hourHeight)
                    HStack(spacing: 2) {
                        Text(ghost.title)
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Button { _ = appState.commitProposal(ghost) } label: {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.caption)
                        }
                        Button { appState.ghostProposals.removeAll { $0.id == ghost.id } } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).font(.caption)
                        }
                    }
                    .padding(.horizontal, 4)
                    .frame(width: max(0, geo.size.width - 4), height: h, alignment: .center)
                    .background(accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(accent.opacity(0.85), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    .offset(x: 2, y: top)
                }

                if cal.isDateInToday(day) {
                    let nowY = yOffset(for: Date())
                    HStack(spacing: 0) {
                        Circle().fill(Color.red).frame(width: 6, height: 6)
                        Rectangle().fill(Color.red).frame(height: 1.5)
                    }
                    .offset(y: nowY - 3)
                }
            }
        }
        .frame(height: totalHeight)
    }

    private func yOffset(for date: Date) -> CGFloat {
        let cal = Calendar.current
        return yOffset(minutesOfDay: cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date))
    }

    private func yOffset(minutesOfDay: Int) -> CGFloat {
        max(0, (CGFloat(minutesOfDay - startHour * 60) / 60.0) * hourHeight)
    }
}

// MARK: - Month Grid View

private struct iOSMonthGridView: View {
    @ObservedObject var appState: iOSAppState
    let anchorDate: Date
    let onSelectDay: (Date) -> Void

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 1), count: 7)

    private var monthDays: [Date] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: anchorDate) else { return [] }
        let firstWeekday = calendar.component(.weekday, from: monthInterval.start)
        let leadingOffset = (firstWeekday - calendar.firstWeekday + 7) % 7
        guard let gridStart = calendar.date(byAdding: .day, value: -leadingOffset, to: monthInterval.start) else { return [] }
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0, to: gridStart) }
    }

    var body: some View {
        let symbols = calendar.veryShortWeekdaySymbols
        let startIdx = calendar.firstWeekday - 1

        VStack(spacing: 0) {
            HStack(spacing: 1) {
                ForEach(0..<7, id: \.self) { offset in
                    Text(symbols[(startIdx + offset) % 7])
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                }
            }
            .background(Color(uiColor: .secondarySystemBackground))

            Divider()

            ScrollView {
                LazyVGrid(columns: columns, spacing: 1) {
                    ForEach(monthDays, id: \.self) { day in
                        let isSameMonth = calendar.isDate(day, equalTo: anchorDate, toGranularity: .month)
                        let isToday = calendar.isDateInToday(day)
                        let slots = appState.scheduledSlots.filter {
                            ($0.status == .scheduled || $0.status == .inProgress) && calendar.isDate($0.startDate, inSameDayAs: day)
                        }
                        let ghosts = appState.ghostProposals.filter { calendar.isDate($0.startDate, inSameDayAs: day) }
                        let events = appState.events.filter { !$0.isTimeousManaged && calendar.isDate($0.startDate, inSameDayAs: day) }

                        VStack(alignment: .leading, spacing: 3) {
                            Text(day.formatted(.dateTime.day()))
                                .font(.caption2.weight(isToday ? .bold : .medium))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(isToday ? Color.accentColor : Color.clear, in: Capsule())
                                .foregroundStyle(isToday ? Color.white : (isSameMonth ? Color.primary : Color.secondary.opacity(0.5)))

                            ForEach(slots.prefix(2)) { slot in
                                Text(slot.title)
                                    .font(.system(size: 9, weight: .medium))
                                    .lineLimit(1)
                                    .padding(.horizontal, 3)
                                    .padding(.vertical, 1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(slot.energy.tintColor.opacity(0.24), in: RoundedRectangle(cornerRadius: 3))
                            }
                            if !ghosts.isEmpty {
                                Text("✦ \(ghosts.count) proposed")
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(Color.accentColor)
                                    .lineLimit(1)
                            }
                            if !events.isEmpty && slots.count < 2 {
                                Text("\(events.count) event\(events.count == 1 ? "" : "s")")
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(4)
                        .frame(minHeight: 74, alignment: .topLeading)
                        .background(Color(uiColor: .systemBackground).opacity(isSameMonth ? 1 : 0.6))
                        .onTapGesture { onSelectDay(day) }
                    }
                }
                .background(Color.secondary.opacity(0.2))
            }
        }
    }
}

// MARK: - 30-Day Agenda View

private struct iOSAgendaListView: View {
    @ObservedObject var appState: iOSAppState
    let anchorDate: Date
    let onSelectSlot: (ScheduledSlot) -> Void

    private let calendar = Calendar.current

    private var days: [Date] {
        let base = calendar.startOfDay(for: anchorDate)
        return (0..<30).compactMap { calendar.date(byAdding: .day, value: $0, to: base) }
    }

    var body: some View {
        List {
            ForEach(days, id: \.self) { day in
                let dayEvents = appState.events.filter { !$0.isTimeousManaged && calendar.isDate($0.startDate, inSameDayAs: day) }
                let daySlots = appState.scheduledSlots.filter {
                    ($0.status == .scheduled || $0.status == .inProgress || $0.status == .completed) &&
                    calendar.isDate($0.startDate, inSameDayAs: day)
                }
                let dayGhosts = appState.ghostProposals.filter { calendar.isDate($0.startDate, inSameDayAs: day) }

                if !dayEvents.isEmpty || !daySlots.isEmpty || !dayGhosts.isEmpty {
                    Section(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())) {
                        ForEach(dayEvents) { ev in
                            HStack {
                                Circle().fill(Color(hex: ev.calendarColorHex)).frame(width: 8, height: 8)
                                VStack(alignment: .leading) {
                                    Text(ev.title).font(.subheadline)
                                    Text(ev.isAllDay ? "All day" : "\(ev.startDate.formatted(date: .omitted, time: .shortened))–\(ev.endDate.formatted(date: .omitted, time: .shortened)) • \(ev.calendarTitle)")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                        ForEach(daySlots) { slot in
                            Button {
                                onSelectSlot(slot)
                            } label: {
                                HStack {
                                    Image(systemName: slot.isHabitSlot ? "heart.fill" : "clock.fill")
                                        .foregroundStyle(slot.isHabitSlot ? Color(hex: "#E05263") : slot.energy.tintColor)
                                    VStack(alignment: .leading) {
                                        Text(slot.totalChunks > 1 ? "\(slot.title) (\(slot.chunkIndex)/\(slot.totalChunks))" : slot.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text("\(slot.startDate.formatted(date: .omitted, time: .shortened))–\(slot.endDate.formatted(date: .omitted, time: .shortened))")
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                                }
                            }
                        }
                        ForEach(dayGhosts) { ghost in
                            HStack {
                                Image(systemName: "sparkles").foregroundStyle(ghost.energy.tintColor)
                                VStack(alignment: .leading) {
                                    Text(ghost.title).font(.subheadline.weight(.medium))
                                    Text("\(ghost.startDate.formatted(date: .omitted, time: .shortened)) • \(ghost.reason)")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Commit") { _ = appState.commitProposal(ghost) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}

// MARK: - Slot Quick Actions Sheet

private struct iOSSlotActionSheet: View {
    @ObservedObject var appState: iOSAppState
    let slot: ScheduledSlot
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(slot.title).font(.headline)
                        Text("\(slot.startDate.formatted(date: .abbreviated, time: .shortened)) – \(slot.endDate.formatted(date: .omitted, time: .shortened)) (\(formatDuration(slot.durationMinutes)))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if slot.totalChunks > 1 {
                            Text("Part \(slot.chunkIndex) of \(slot.totalChunks)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }

                Section("Actions") {
                    Button {
                        appState.startFocus(on: slot)
                        dismiss()
                    } label: {
                        Label("Start Focus Timer", systemImage: "play.fill")
                    }

                    Button {
                        appState.moveOrResizeSlot(slot, newStart: slot.startDate.addingTimeInterval(30 * 60), newEnd: slot.endDate.addingTimeInterval(30 * 60))
                        dismiss()
                    } label: {
                        Label("Move +30 Minutes Later", systemImage: "clock.arrow.circlepath")
                    }

                    Button {
                        appState.moveOrResizeSlot(slot, newStart: slot.startDate, newEnd: slot.endDate.addingTimeInterval(15 * 60))
                        dismiss()
                    } label: {
                        Label("Extend Duration +15m", systemImage: "plus.circle")
                    }

                    if let rid = slot.reminderExternalID,
                       let rem = appState.reminders.first(where: { $0.externalID == rid }) {
                        Button {
                            dismiss()
                            appState.inspectedReminder = rem
                        } label: {
                            Label("Open Task Inspector", systemImage: "slider.horizontal.3")
                        }
                    }

                    Button(role: .destructive) {
                        appState.unscheduleSlot(slot)
                        dismiss()
                    } label: {
                        Label("Unschedule (Keep Reminder)", systemImage: "calendar.badge.minus")
                    }
                }
            }
            .navigationTitle("Timeous Block")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
