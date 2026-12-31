import AppKit
import SwiftUI

enum CalendarViewMode: String, CaseIterable, Identifiable {
    case day
    case threeDays
    case workWeek
    case week
    case month
    case agenda

    var id: String { rawValue }

    var label: String {
        switch self {
        case .day: "Day"
        case .threeDays: "3 Days"
        case .workWeek: "5 Days"
        case .week: "Week"
        case .month: "Month"
        case .agenda: "Agenda"
        }
    }

    var timelineDayCount: Int {
        switch self {
        case .day: 1
        case .threeDays: 3
        case .workWeek: 5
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
        case .workWeek:
            return calendar.date(byAdding: .day, value: direction * 5, to: date) ?? date
        case .week:
            return calendar.date(byAdding: .day, value: direction * 7, to: date) ?? date
        case .month:
            return calendar.date(byAdding: .month, value: direction, to: date) ?? date
        case .agenda:
            return calendar.date(byAdding: .day, value: direction * 7, to: date) ?? date
        }
    }
}

/// Multi-view calendar container supporting Day, 3-Day, 5-Day, 7-Day Week, Month Grid, and 30-Day Agenda,
/// plus horizontal trackpad/Magic Mouse swipe gestures to step forward and backward in time.
struct CalendarWorkspaceView: View {
    @ObservedObject var appState: AppState
    @Binding var anchorDate: Date
    @Binding var viewMode: CalendarViewMode

    var body: some View {
        ZStack {
            switch viewMode {
            case .day, .threeDays, .workWeek, .week:
                CalendarTimelineView(appState: appState, anchorDate: $anchorDate, dayCount: viewMode.timelineDayCount)
            case .month:
                MonthGridCalendarView(appState: appState, anchorDate: $anchorDate) { tappedDay in
                    anchorDate = tappedDay
                    viewMode = .day
                }
            case .agenda:
                AgendaListCalendarView(appState: appState, anchorDate: $anchorDate)
            }
        }
        .background(
            HorizontalScrollSwipeDetector(
                onStepForward: {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        anchorDate = viewMode.stepDate(anchorDate, direction: 1)
                    }
                    appState.ensureEventsLoaded(covering: anchorDate)
                },
                onStepBackward: {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        anchorDate = viewMode.stepDate(anchorDate, direction: -1)
                    }
                    appState.ensureEventsLoaded(covering: anchorDate)
                }
            )
        )
        .onChange(of: anchorDate) { _, newDate in
            appState.ensureEventsLoaded(covering: newDate)
        }
    }
}

// MARK: - Horizontal Trackpad / Mouse Gesture Monitor

private struct HorizontalScrollSwipeDetector: NSViewRepresentable {
    let onStepForward: () -> Void
    let onStepBackward: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onStepForward: onStepForward, onStepBackward: onStepBackward)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onStepForward = onStepForward
        context.coordinator.onStepBackward = onStepBackward
        context.coordinator.targetView = nsView
    }

    @MainActor
    final class Coordinator {
        var onStepForward: () -> Void
        var onStepBackward: () -> Void
        weak var targetView: NSView?

        private nonisolated(unsafe) var monitor: Any?
        private var accumulatedX: CGFloat = 0
        private var lastTriggerTime: Date = .distantPast

        init(onStepForward: @escaping () -> Void, onStepBackward: @escaping () -> Void) {
            self.onStepForward = onStepForward
            self.onStepBackward = onStepBackward
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }

        func attach(to view: NSView) {
            targetView = view
            if monitor != nil { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let view = self.targetView, let window = view.window, event.window === window else {
                    return event
                }
                let localPoint = view.convert(event.locationInWindow, from: nil)
                guard view.bounds.contains(localPoint) else { return event }

                // Ignore momentum tail after a swipe has already fired
                if event.momentumPhase != [] { return event }

                let dx = event.scrollingDeltaX
                let dy = event.scrollingDeltaY

                if event.phase == .began || event.phase == .ended || event.phase == .cancelled {
                    self.accumulatedX = 0
                }

                // Only trigger on clearly horizontal gestures so vertical scrolling stays untouched
                guard abs(dx) > abs(dy) * 1.35, abs(dx) > 1.5 else { return event }

                self.accumulatedX += dx
                let now = Date()
                if abs(self.accumulatedX) >= 48 && now.timeIntervalSince(self.lastTriggerTime) >= 0.35 {
                    self.lastTriggerTime = now
                    let delta = self.accumulatedX
                    self.accumulatedX = 0
                    if delta < 0 {
                        // Swipe left -> move forward in time
                        self.onStepForward()
                    } else {
                        // Swipe right -> move backward in time
                        self.onStepBackward()
                    }
                    return nil
                }
                return event
            }
        }
    }
}

// MARK: - Hourly Multi-Day Timeline View

struct CalendarTimelineView: View {
    @ObservedObject var appState: AppState
    @Binding var anchorDate: Date
    let dayCount: Int

    private let hourHeight: CGFloat = 62
    private let timeGutterWidth: CGFloat = 52

    private var startHour: Int {
        max(5, (appState.profile.wakeMinutes / 60) - 1)
    }

    private var endHour: Int {
        min(24, ((appState.profile.sleepMinutes + 59) / 60) + 1)
    }

    private var displayedDays: [Date] {
        let cal = Calendar.current
        let base = cal.startOfDay(for: anchorDate)
        return (0..<dayCount).compactMap { cal.date(byAdding: .day, value: $0, to: base) }
    }

    var body: some View {
        VStack(spacing: 0) {
            dayHeaderRow
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            ScrollView([.vertical]) {
                HStack(alignment: .top, spacing: 0) {
                    timeAxisColumn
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
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var dayHeaderRow: some View {
        HStack(spacing: 0) {
            // Fixed height prevents Color.clear from expanding vertically!
            Text(anchorDate.formatted(.dateTime.month(.abbreviated)))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: timeGutterWidth, height: 42)
            ForEach(displayedDays, id: \.self) { day in
                let isToday = Calendar.current.isDateInToday(day)
                VStack(spacing: 2) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isToday ? Color.accentColor : .secondary)
                    Text(day.formatted(.dateTime.day()))
                        .font(.callout.weight(isToday ? .bold : .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(isToday ? Color.accentColor.opacity(0.16) : Color.clear, in: Capsule())
                        .foregroundStyle(isToday ? Color.accentColor : .primary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var timeAxisColumn: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
                .frame(width: timeGutterWidth, height: CGFloat(endHour - startHour) * hourHeight)
            ForEach(startHour..<endHour, id: \.self) { hour in
                Text(String(format: "%02d:00", hour))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 8)
                    .offset(y: CGFloat(hour - startHour) * hourHeight - 6)
            }
        }
    }

    private func dayColumn(for day: Date) -> some View {
        let cal = Calendar.current
        let totalHeight = CGFloat(endHour - startHour) * hourHeight
        let weekday = cal.component(.weekday, from: day)

        let dayEvents = appState.events.filter {
            !$0.isAllDay && cal.isDate($0.startDate, inSameDayAs: day) && !$0.isTimeousManaged
        }
        let daySlots = appState.scheduledSlots.filter {
            ($0.status == .scheduled || $0.status == .inProgress || $0.status == .completed) &&
            cal.isDate($0.startDate, inSameDayAs: day)
        }
        let dayGhosts = appState.ghostProposals.filter {
            cal.isDate($0.startDate, inSameDayAs: day)
        }
        let protectedForDay = appState.profile.protectedBlocks.filter {
            $0.isEnabled && $0.weekdays.contains(weekday)
        }

        return GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(startHour..<endHour, id: \.self) { hour in
                    Rectangle()
                        .fill(Color.secondary.opacity(0.14))
                        .frame(height: 0.75)
                        .offset(y: CGFloat(hour - startHour) * hourHeight)
                }

                ForEach(protectedForDay) { block in
                    let top = yOffset(minutesOfDay: block.startMinutes)
                    let h = max(16, CGFloat(block.endMinutes - block.startMinutes) / 60.0 * hourHeight)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.08))
                        .overlay(alignment: .topLeading) {
                            Text(block.name)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 6)
                                .padding(.top, 3)
                        }
                        .frame(width: max(0, geo.size.width - 6), height: h)
                        .offset(x: 3, y: top)
                }

                ForEach(dayEvents) { event in
                    let top = yOffset(for: event.startDate)
                    let h = max(20, CGFloat(event.durationMinutes) / 60.0 * hourHeight)
                    EventBlockCard(event: event)
                        .frame(width: max(0, geo.size.width - 8), height: h)
                        .offset(x: 4, y: top)
                }

                ForEach(daySlots) { slot in
                    let top = yOffset(for: slot.startDate)
                    let h = max(24, CGFloat(slot.durationMinutes) / 60.0 * hourHeight)
                    TimeousSlotCard(appState: appState, slot: slot, hourHeight: hourHeight)
                        .frame(width: max(0, geo.size.width - 8), height: h)
                        .offset(x: 4, y: top)
                }

                ForEach(dayGhosts) { proposal in
                    let top = yOffset(for: proposal.startDate)
                    let h = max(26, CGFloat(proposal.durationMinutes) / 60.0 * hourHeight)
                    GhostProposalCard(appState: appState, proposal: proposal)
                        .frame(width: max(0, geo.size.width - 8), height: h)
                        .offset(x: 4, y: top)
                }

                if cal.isDateInToday(day) {
                    let nowY = yOffset(for: Date())
                    HStack(spacing: 0) {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 7, height: 7)
                        Rectangle()
                            .fill(Color.red)
                            .frame(height: 1.5)
                    }
                    .offset(y: nowY - 3.5)
                }
            }
            .contentShape(Rectangle())
            .dropDestination(for: String.self) { items, location in
                guard let reminderExternalID = items.first else { return false }
                let droppedDate = date(forY: location.y, onDay: day)
                appState.scheduleTaskManually(
                    reminderExternalID: reminderExternalID,
                    startDate: droppedDate,
                    totalMinutes: nil,
                    splitCount: 1
                )
                return true
            }
        }
        .frame(height: totalHeight)
    }

    private func yOffset(for date: Date) -> CGFloat {
        let cal = Calendar.current
        let mins = cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
        return yOffset(minutesOfDay: mins)
    }

    private func yOffset(minutesOfDay: Int) -> CGFloat {
        let relativeMinutes = CGFloat(minutesOfDay - startHour * 60)
        return max(0, (relativeMinutes / 60.0) * hourHeight)
    }

    private func date(forY y: CGFloat, onDay day: Date) -> Date {
        let rawMinutes = Int(round((y / hourHeight) * 60.0))
        let snapped = ((rawMinutes + 7) / 15) * 15
        let totalMinutes = max(startHour * 60, min(endHour * 60 - 15, startHour * 60 + snapped))
        return Calendar.current.date(byAdding: .minute, value: totalMinutes, to: day) ?? day
    }
}

// MARK: - Month Grid Calendar View

private struct MonthGridCalendarView: View {
    @ObservedObject var appState: AppState
    @Binding var anchorDate: Date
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

    private var weekdayHeaders: [String] {
        let symbols = calendar.shortWeekdaySymbols
        let startIdx = calendar.firstWeekday - 1
        return (0..<7).map { symbols[(startIdx + $0) % 7] }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(anchorDate.formatted(.dateTime.month(.wide).year()))
                    .font(.headline)
                Spacer()
                Text("Swipe horizontally to change month • Click any day to zoom in")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor))

            HStack(spacing: 1) {
                ForEach(weekdayHeaders, id: \.self) { label in
                    Text(label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            ScrollView {
                LazyVGrid(columns: columns, spacing: 1) {
                    ForEach(monthDays, id: \.self) { day in
                        monthCell(for: day)
                    }
                }
                .background(Color.secondary.opacity(0.18))
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func monthCell(for day: Date) -> some View {
        let isSameMonth = calendar.isDate(day, equalTo: anchorDate, toGranularity: .month)
        let isToday = calendar.isDateInToday(day)

        let dayEvents = appState.events.filter { !$0.isTimeousManaged && calendar.isDate($0.startDate, inSameDayAs: day) }
        let daySlots = appState.scheduledSlots.filter {
            ($0.status == .scheduled || $0.status == .inProgress || $0.status == .completed) &&
            calendar.isDate($0.startDate, inSameDayAs: day)
        }
        let dayGhosts = appState.ghostProposals.filter { calendar.isDate($0.startDate, inSameDayAs: day) }

        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(day.formatted(.dateTime.day()))
                    .font(.caption.weight(isToday ? .bold : .medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(isToday ? Color.accentColor : Color.clear, in: Capsule())
                    .foregroundStyle(isToday ? Color.white : (isSameMonth ? Color.primary : Color.secondary.opacity(0.55)))
                Spacer()
                let totalCount = dayEvents.count + daySlots.count + dayGhosts.count
                if totalCount > 3 {
                    Text("+\(totalCount - 3)")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(daySlots.prefix(2)) { slot in
                let accent = slot.isHabitSlot ? Color(hex: "#E05263") : slot.energy.tintColor
                Text("\(slot.startDate.formatted(date: .omitted, time: .shortened)) \(slot.title)")
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(accent.opacity(0.22), in: RoundedRectangle(cornerRadius: 4))
            }

            ForEach(dayGhosts.prefix(2)) { ghost in
                Text("✦ \(ghost.title)")
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ghost.energy.tintColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(ghost.energy.tintColor.opacity(0.6), style: StrokeStyle(lineWidth: 0.8, dash: [3, 2])))
            }

            ForEach(dayEvents.prefix(max(0, 3 - daySlots.count - dayGhosts.count))) { ev in
                Text(ev.title)
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: ev.calendarColorHex).opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
            }

            Spacer(minLength: 0)
        }
        .padding(6)
        .frame(minHeight: 94, alignment: .topLeading)
        .background(Color(nsColor: .textBackgroundColor).opacity(isSameMonth ? 1.0 : 0.65))
        .contentShape(Rectangle())
        .onTapGesture { onSelectDay(day) }
        .dropDestination(for: String.self) { items, _ in
            guard let rid = items.first else { return false }
            let defaultStart = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: day) ?? day
            appState.scheduleTaskManually(reminderExternalID: rid, startDate: defaultStart, totalMinutes: nil, splitCount: 1)
            return true
        }
    }
}

// MARK: - 30-Day Chronological Agenda List View

private struct AgendaListCalendarView: View {
    @ObservedObject var appState: AppState
    @Binding var anchorDate: Date

    private let calendar = Calendar.current

    private var horizonDays: [Date] {
        let base = calendar.startOfDay(for: anchorDate)
        return (0..<30).compactMap { calendar.date(byAdding: .day, value: $0, to: base) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("30-Day Agenda from \(anchorDate.formatted(date: .abbreviated, time: .omitted))")
                    .font(.headline)
                Spacer()
                Text("Swipe horizontally to shift by week")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            List {
                ForEach(horizonDays, id: \.self) { day in
                    let dayEvents = appState.events.filter { !$0.isTimeousManaged && calendar.isDate($0.startDate, inSameDayAs: day) }
                    let daySlots = appState.scheduledSlots.filter {
                        ($0.status == .scheduled || $0.status == .inProgress || $0.status == .completed) &&
                        calendar.isDate($0.startDate, inSameDayAs: day)
                    }
                    let dayGhosts = appState.ghostProposals.filter { calendar.isDate($0.startDate, inSameDayAs: day) }

                    if !dayEvents.isEmpty || !daySlots.isEmpty || !dayGhosts.isEmpty {
                        Section(header: HStack {
                            Text(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(calendar.isDateInToday(day) ? Color.accentColor : .primary)
                            if calendar.isDateInToday(day) {
                                Text("Today")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Color.accentColor.opacity(0.16), in: Capsule())
                                    .foregroundStyle(Color.accentColor)
                            }
                        }) {
                            ForEach(dayEvents) { ev in
                                HStack {
                                    Circle().fill(Color(hex: ev.calendarColorHex)).frame(width: 8, height: 8)
                                    Text(ev.isAllDay ? "All day" : "\(ev.startDate.formatted(date: .omitted, time: .shortened))–\(ev.endDate.formatted(date: .omitted, time: .shortened))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 105, alignment: .leading)
                                    Text(ev.title).font(.callout)
                                    Spacer()
                                    Text(ev.calendarTitle).font(.caption2).foregroundStyle(.tertiary)
                                }
                            }

                            ForEach(daySlots) { slot in
                                HStack {
                                    Image(systemName: slot.isHabitSlot ? "heart.fill" : "clock.fill")
                                        .font(.caption)
                                        .foregroundStyle(slot.isHabitSlot ? Color(hex: "#E05263") : slot.energy.tintColor)
                                    Text("\(slot.startDate.formatted(date: .omitted, time: .shortened))–\(slot.endDate.formatted(date: .omitted, time: .shortened))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 105, alignment: .leading)
                                    Text(slot.title).font(.callout.weight(.semibold))
                                    if slot.totalChunks > 1 {
                                        Text("\(slot.chunkIndex)/\(slot.totalChunks)")
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(slot.energy.tintColor.opacity(0.16), in: Capsule())
                                    }
                                    Spacer()
                                    Button {
                                        appState.startFocus(on: slot)
                                    } label: {
                                        Image(systemName: "play.fill")
                                    }
                                    .buttonStyle(.borderless)
                                    Button(role: .destructive) {
                                        appState.unscheduleSlot(slot)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if let rid = slot.reminderExternalID {
                                        appState.selectedTaskExternalID = rid
                                    }
                                }
                            }

                            ForEach(dayGhosts) { ghost in
                                HStack {
                                    Image(systemName: "sparkles")
                                        .font(.caption)
                                        .foregroundStyle(ghost.energy.tintColor)
                                    Text("\(ghost.startDate.formatted(date: .omitted, time: .shortened))–\(ghost.endDate.formatted(date: .omitted, time: .shortened))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 105, alignment: .leading)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("\(ghost.title) \(ghost.totalChunks > 1 ? "(\(ghost.chunkIndex)/\(ghost.totalChunks))" : "")")
                                            .font(.callout.weight(.medium))
                                        Text(ghost.reason).font(.caption2).foregroundStyle(.secondary)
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
            .listStyle(.inset)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}

// MARK: - Timeline Block Cards

private struct EventBlockCard: View {
    let event: CalendarEventSnapshot

    var body: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(Color(hex: event.calendarColorHex))
                .frame(width: 3.5)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                if event.durationMinutes >= 35 {
                    Text("\(event.startDate.formatted(date: .omitted, time: .shortened)) • \(event.calendarTitle)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(hex: event.calendarColorHex).opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

private struct TimeousSlotCard: View {
    @ObservedObject var appState: AppState
    let slot: ScheduledSlot
    let hourHeight: CGFloat

    @State private var dragOffsetY: CGFloat = 0

    private var accent: Color {
        slot.isHabitSlot ? Color(hex: "#E05263") : slot.energy.tintColor
    }

    var body: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(accent)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: slot.isHabitSlot ? "heart.fill" : (slot.status == .completed ? "checkmark.circle.fill" : "clock.fill"))
                        .font(.system(size: 10))
                        .foregroundStyle(accent)
                    Text(slot.title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    if slot.totalChunks > 1 {
                        Text("\(slot.chunkIndex)/\(slot.totalChunks)")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(accent.opacity(0.22), in: Capsule())
                    }
                    Spacer(minLength: 0)
                }
                if slot.durationMinutes >= 35 {
                    Text("\(slot.startDate.formatted(date: .omitted, time: .shortened))–\(slot.endDate.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(accent.opacity(slot.status == .completed ? 0.12 : 0.24), in: RoundedRectangle(cornerRadius: 7))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(accent.opacity(0.65), lineWidth: 1)
        )
        .offset(y: dragOffsetY)
        .onTapGesture {
            if let rid = slot.reminderExternalID {
                appState.selectedTaskExternalID = rid
            }
        }
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    dragOffsetY = value.translation.height
                }
                .onEnded { value in
                    let deltaMins = Int(round((value.translation.height / hourHeight) * 60.0))
                    let snappedDelta = ((deltaMins + (deltaMins >= 0 ? 7 : -7)) / 15) * 15
                    dragOffsetY = 0
                    if snappedDelta != 0 {
                        let shift = TimeInterval(snappedDelta * 60)
                        appState.moveOrResizeSlot(
                            slot,
                            newStart: slot.startDate.addingTimeInterval(shift),
                            newEnd: slot.endDate.addingTimeInterval(shift)
                        )
                    }
                }
        )
        .contextMenu {
            Button {
                appState.startFocus(on: slot)
            } label: {
                Label("Start Focus Timer", systemImage: "play.fill")
            }
            Button {
                appState.moveOrResizeSlot(slot, newStart: slot.startDate, newEnd: slot.endDate.addingTimeInterval(15 * 60))
            } label: {
                Label("Extend +15 min", systemImage: "plus.circle")
            }
            if slot.durationMinutes > 25 {
                Button {
                    appState.moveOrResizeSlot(slot, newStart: slot.startDate, newEnd: slot.endDate.addingTimeInterval(-15 * 60))
                } label: {
                    Label("Shorten -15 min", systemImage: "minus.circle")
                }
            }
            Divider()
            Button(role: .destructive) {
                appState.unscheduleSlot(slot)
            } label: {
                Label("Unschedule (Keep Reminder)", systemImage: "calendar.badge.minus")
            }
        }
    }
}

private struct GhostProposalCard: View {
    @ObservedObject var appState: AppState
    let proposal: ScheduleProposal

    private var accent: Color {
        if case .habit = proposal.kind { return Color(hex: "#E05263") }
        return proposal.energy.tintColor
    }

    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 9))
                        .foregroundStyle(accent)
                    Text(proposal.title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    if proposal.totalChunks > 1 {
                        Text("\(proposal.chunkIndex)/\(proposal.totalChunks)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(accent)
                    }
                }
                if proposal.durationMinutes >= 35 {
                    Text(proposal.reason)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 2)
            HStack(spacing: 3) {
                Button {
                    _ = appState.commitProposal(proposal)
                } label: {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                .buttonStyle(.plain)
                .help("Accept & write to Calendar")

                Button {
                    appState.ghostProposals.removeAll { $0.id == proposal.id }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Dismiss proposal")
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(accent.opacity(0.85), style: StrokeStyle(lineWidth: 1.25, dash: [5, 3]))
        )
    }
}
