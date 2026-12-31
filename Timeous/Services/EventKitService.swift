import CoreGraphics
@preconcurrency import EventKit
import Foundation

public enum EventKitServiceError: LocalizedError, Sendable, Equatable {
    case calendarAccessDenied
    case remindersAccessDenied
    case writableSourceUnavailable
    case calendarNotFound
    case reminderNotFound
    case eventNotFound
    case protectedCalendarWriteBlocked(calendarTitle: String)
    case readOnlyRemindersEnabled

    public var errorDescription: String? {
        switch self {
        case .calendarAccessDenied:
            return "Calendar access has not been granted. Enable it in System Settings → Privacy & Security → Calendars."
        case .remindersAccessDenied:
            return "Reminders access has not been granted. Enable it in System Settings → Privacy & Security → Reminders."
        case .writableSourceUnavailable:
            return "No writable Calendar account (iCloud, CalDAV, or Local) was found to create the Timeous calendar."
        case .calendarNotFound:
            return "The Timeous calendar could not be found."
        case .reminderNotFound:
            return "The linked Apple Reminder could not be found."
        case .eventNotFound:
            return "The linked Calendar event could not be found."
        case .protectedCalendarWriteBlocked(let title):
            return "Blocked write to read-only calendar \"\(title)\". Timeous is restricted to modifying only its dedicated Timeous calendar."
        case .readOnlyRemindersEnabled:
            return "Strict Read-Only Reminders mode is enabled. Check off reminders directly in Apple Reminders."
        }
    }
}

private struct UncheckedSendableBox<Value>: @unchecked Sendable {
    let value: Value
}

public struct DeepLinkTarget: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case task(reminderExternalID: String)
        case habit(habitID: UUID)
    }

    public let kind: Kind
    public let slotID: UUID?

    public static func makeURL(reminderExternalID: String, slotID: UUID) -> URL? {
        var components = URLComponents()
        components.scheme = "timeous"
        components.host = "task"
        components.queryItems = [
            URLQueryItem(name: "rid", value: reminderExternalID),
            URLQueryItem(name: "slot", value: slotID.uuidString)
        ]
        return components.url
    }

    public static func makeURL(habitID: UUID, slotID: UUID) -> URL? {
        var components = URLComponents()
        components.scheme = "timeous"
        components.host = "habit"
        components.queryItems = [
            URLQueryItem(name: "hid", value: habitID.uuidString),
            URLQueryItem(name: "slot", value: slotID.uuidString)
        ]
        return components.url
    }

    public static func parse(url: URL) -> DeepLinkTarget? {
        guard url.scheme?.lowercased() == "timeous",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let items = components.queryItems ?? []
        let slotID = items.first(where: { $0.name == "slot" })?.value.flatMap(UUID.init(uuidString:))

        switch components.host?.lowercased() {
        case "task":
            if let rid = items.first(where: { $0.name == "rid" })?.value, !rid.isEmpty {
                return DeepLinkTarget(kind: .task(reminderExternalID: rid), slotID: slotID)
            }
        case "habit":
            if let hidStr = items.first(where: { $0.name == "hid" })?.value,
               let hid = UUID(uuidString: hidStr) {
                return DeepLinkTarget(kind: .habit(habitID: hid), slotID: slotID)
            }
        default:
            break
        }
        return nil
    }
}

public struct HydratedRemoteSlot: Sendable, Equatable {
    public let slotID: UUID
    public let calendarEventIdentifier: String
    public let calendarEventExternalID: String
    public let reminderExternalID: String?
    public let habitID: UUID?
    public let title: String
    public let chunkIndex: Int
    public let totalChunks: Int
    public let startDate: Date
    public let endDate: Date
}

public struct ReconciliationReport: Sendable {
    public var movedSlotIDs: [UUID] = []
    public var deletedSlotIDs: [UUID] = []
    public var completedReminderExternalIDs: [String] = []
    public var autoCleanedFutureEventCount: Int = 0
    public var hydratedRemoteSlots: [HydratedRemoteSlot] = []
}

@MainActor
public final class EventKitService: ObservableObject {
    public let store: EKEventStore

    @Published public private(set) var calendarAuthorization: EKAuthorizationStatus
    @Published public private(set) var remindersAuthorization: EKAuthorizationStatus

    public var onStoreChanged: (() -> Void)?

    private nonisolated(unsafe) var storeObserver: NSObjectProtocol?
    private var debounceTask: Task<Void, Never>?

    public init(store: EKEventStore = EKEventStore()) {
        self.store = store
        self.calendarAuthorization = EKEventStore.authorizationStatus(for: .event)
        self.remindersAuthorization = EKEventStore.authorizationStatus(for: .reminder)
        observeStoreChanges()
    }

    deinit {
        if let observer = storeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public var hasCalendarAccess: Bool {
        calendarAuthorization == .fullAccess
    }

    public var hasRemindersAccess: Bool {
        remindersAuthorization == .fullAccess
    }

    public func refreshAuthorizationStatuses() {
        calendarAuthorization = EKEventStore.authorizationStatus(for: .event)
        remindersAuthorization = EKEventStore.authorizationStatus(for: .reminder)
    }

    public func requestCalendarAccess() async throws -> Bool {
        let granted = try await store.requestFullAccessToEvents()
        refreshAuthorizationStatuses()
        return granted
    }

    public func requestRemindersAccess() async throws -> Bool {
        let granted = try await store.requestFullAccessToReminders()
        refreshAuthorizationStatuses()
        return granted
    }

    private func observeStoreChanges() {
        storeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.debounceTask?.cancel()
                self.debounceTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(450))
                    guard !Task.isCancelled else { return }
                    self?.onStoreChanged?()
                }
            }
        }
    }

    // MARK: - Calendars & Lists Discovery

    public func fetchEventCalendars(timeousCalendarID: String?) -> [CalendarSourceInfo] {
        guard hasCalendarAccess else { return [] }
        return store.calendars(for: .event)
            .sorted { lhs, rhs in
                if lhs.source.title != rhs.source.title {
                    return lhs.source.title < rhs.source.title
                }
                return lhs.title < rhs.title
            }
            .map { cal in
                CalendarSourceInfo(
                    id: cal.calendarIdentifier,
                    title: cal.title,
                    sourceTitle: cal.source.title,
                    colorHex: Self.hexString(from: cal.cgColor),
                    allowsContentModifications: cal.allowsContentModifications,
                    isTimeousCalendar: cal.calendarIdentifier == timeousCalendarID
                )
            }
    }

    public func fetchReminderLists() -> [ReminderListInfo] {
        guard hasRemindersAccess else { return [] }
        return store.calendars(for: .reminder)
            .sorted { lhs, rhs in
                if lhs.source.title != rhs.source.title {
                    return lhs.source.title < rhs.source.title
                }
                return lhs.title < rhs.title
            }
            .map { list in
                ReminderListInfo(
                    id: list.calendarIdentifier,
                    title: list.title,
                    sourceTitle: list.source.title,
                    colorHex: Self.hexString(from: list.cgColor)
                )
            }
    }

    // MARK: - Dedicated Timeous Calendar

    public func ensureTimeousCalendar(savedIdentifier: String?, name: String = "Timeous") throws -> String {
        guard hasCalendarAccess else { throw EventKitServiceError.calendarAccessDenied }

        if let savedIdentifier, let existing = store.calendar(withIdentifier: savedIdentifier) {
            return existing.calendarIdentifier
        }

        // Prefer existing writable Timeous calendar in iCloud/CalDAV first so Mac, iPhone, and iPad share one calendar.
        let matchingByName = store.calendars(for: .event).filter {
            $0.title.caseInsensitiveCompare(name) == .orderedSame && $0.allowsContentModifications
        }
        if let icloudMatch = matchingByName.first(where: { $0.source.sourceType == .calDAV && $0.source.title.localizedCaseInsensitiveContains("icloud") }) {
            return icloudMatch.calendarIdentifier
        }
        if let caldavMatch = matchingByName.first(where: { $0.source.sourceType == .calDAV }) {
            return caldavMatch.calendarIdentifier
        }
        if let anyMatch = matchingByName.first {
            return anyMatch.calendarIdentifier
        }

        guard let source = preferredWritableEventSource() else {
            throw EventKitServiceError.writableSourceUnavailable
        }

        let newCal = EKCalendar(for: .event, eventStore: store)
        newCal.title = name
        newCal.source = source
        newCal.cgColor = CGColor(srgbRed: 0.145, green: 0.490, blue: 0.780, alpha: 1.0)

        try store.saveCalendar(newCal, commit: true)
        return newCal.calendarIdentifier
    }

    private func preferredWritableEventSource() -> EKSource? {
        // Prefer iCloud / CalDAV source so Timeous blocks sync to iPhone/iPad, then default calendar's source, then Local.
        if let defaultCal = store.defaultCalendarForNewEvents, defaultCal.allowsContentModifications {
            return defaultCal.source
        }
        let sources = store.sources
        if let icloud = sources.first(where: { $0.sourceType == .calDAV && $0.title.localizedCaseInsensitiveContains("icloud") }) {
            return icloud
        }
        if let caldav = sources.first(where: { $0.sourceType == .calDAV }) {
            return caldav
        }
        if let local = sources.first(where: { $0.sourceType == .local }) {
            return local
        }
        return sources.first(where: { $0.sourceType == .exchange })
    }

    // MARK: - Reading Consolidated Events & Reminders

    public func fetchEvents(
        from startDate: Date,
        to endDate: Date,
        calendarIDs: Set<String>,
        timeousCalendarID: String?
    ) -> [CalendarEventSnapshot] {
        guard hasCalendarAccess else { return [] }

        var targetCalendars: [EKCalendar]
        if calendarIDs.isEmpty {
            targetCalendars = store.calendars(for: .event)
        } else {
            var expanded = calendarIDs
            if let timeousCalendarID { expanded.insert(timeousCalendarID) }
            targetCalendars = store.calendars(for: .event).filter { expanded.contains($0.calendarIdentifier) }
        }
        guard !targetCalendars.isEmpty else { return [] }

        let predicate = store.predicateForEvents(withStart: startDate, end: endDate, calendars: targetCalendars)
        return store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .map { event in
                let isManaged = (event.calendar.calendarIdentifier == timeousCalendarID)
                    || (event.url?.scheme?.lowercased() == "timeous")
                return CalendarEventSnapshot(
                    id: event.eventIdentifier ?? UUID().uuidString,
                    externalID: event.calendarItemExternalIdentifier ?? event.calendarItemIdentifier,
                    calendarID: event.calendar.calendarIdentifier,
                    calendarTitle: event.calendar.title,
                    calendarColorHex: Self.hexString(from: event.calendar.cgColor),
                    title: event.title ?? "Untitled Event",
                    startDate: event.startDate,
                    endDate: event.endDate,
                    isAllDay: event.isAllDay,
                    urlString: event.url?.absoluteString,
                    notes: event.notes,
                    isTimeousManaged: isManaged
                )
            }
    }

    public func fetchReminders(
        listIDs: Set<String>,
        includeCompletedSince completedCutoff: Date? = nil
    ) async -> [ReminderSnapshot] {
        guard hasRemindersAccess else { return [] }

        let allLists = store.calendars(for: .reminder)
        let targetLists: [EKCalendar] = listIDs.isEmpty
            ? allLists
            : allLists.filter { listIDs.contains($0.calendarIdentifier) }

        guard !targetLists.isEmpty else { return [] }

        let storeBox = UncheckedSendableBox(value: store)
        let incompletePred = UncheckedSendableBox(value: store.predicateForIncompleteReminders(
            withDueDateStarting: nil,
            ending: nil,
            calendars: targetLists
        ))
        let incomplete = await Self.fetchReminderSnapshots(storeBox: storeBox, predicateBox: incompletePred)

        var combined = incomplete
        if let completedCutoff {
            let completedPred = UncheckedSendableBox(value: store.predicateForCompletedReminders(
                withCompletionDateStarting: completedCutoff,
                ending: Date().addingTimeInterval(3600),
                calendars: targetLists
            ))
            let completed = await Self.fetchReminderSnapshots(storeBox: storeBox, predicateBox: completedPred)
            combined.append(contentsOf: completed)
        }

        return combined
    }

    /// Runs completely nonisolated so EventKit's background callback queue
    /// (`com.apple.eventkit.reminders.search`) never trips Swift 6 `@MainActor` queue assertions.
    private nonisolated static func fetchReminderSnapshots(
        storeBox: UncheckedSendableBox<EKEventStore>,
        predicateBox: UncheckedSendableBox<NSPredicate>
    ) async -> [ReminderSnapshot] {
        await withCheckedContinuation { continuation in
            storeBox.value.fetchReminders(matching: predicateBox.value) { reminders in
                let cal = Calendar.current
                let snapshots = (reminders ?? []).map { reminder in
                    let due = reminder.dueDateComponents.flatMap { cal.date(from: $0) }
                    return ReminderSnapshot(
                        id: reminder.calendarItemIdentifier,
                        externalID: reminder.calendarItemExternalIdentifier ?? reminder.calendarItemIdentifier,
                        listID: reminder.calendar.calendarIdentifier,
                        listTitle: reminder.calendar.title,
                        listColorHex: Self.hexString(from: reminder.calendar.cgColor),
                        title: reminder.title ?? "Untitled Reminder",
                        notes: reminder.notes,
                        dueDate: due,
                        applePriority: reminder.priority,
                        isCompleted: reminder.isCompleted,
                        completionDate: reminder.completionDate
                    )
                }
                continuation.resume(returning: snapshots)
            }
        }
    }

    // MARK: - Hard Calendar-ID Write Guard & Scheduled Timeous Blocks

    /// Hard structural guard ensuring Timeous can NEVER modify or delete an event
    /// belonging to any calendar other than its dedicated Timeous calendar.
    public nonisolated static func verifyCalendarWriteAllowed(
        eventCalendarID: String,
        eventCalendarTitle: String,
        allowedTimeousCalendarID: String?
    ) throws {
        guard let allowed = allowedTimeousCalendarID, !allowed.isEmpty else {
            throw EventKitServiceError.calendarNotFound
        }
        guard eventCalendarID == allowed else {
            throw EventKitServiceError.protectedCalendarWriteBlocked(calendarTitle: eventCalendarTitle)
        }
    }

    /// Creates a Timeous calendar event without modifying the linked Apple Reminder.
    public func createTimeousEvent(
        for slot: ScheduledSlot,
        timeousCalendarID: String
    ) throws -> (identifier: String, externalID: String) {
        guard hasCalendarAccess else { throw EventKitServiceError.calendarAccessDenied }
        guard let calendar = store.calendar(withIdentifier: timeousCalendarID) else {
            throw EventKitServiceError.calendarNotFound
        }
        try Self.verifyCalendarWriteAllowed(
            eventCalendarID: calendar.calendarIdentifier,
            eventCalendarTitle: calendar.title,
            allowedTimeousCalendarID: timeousCalendarID
        )

        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = Self.formattedEventTitle(for: slot)
        event.startDate = slot.startDate
        event.endDate = slot.endDate

        if let rid = slot.reminderExternalID {
            event.url = DeepLinkTarget.makeURL(reminderExternalID: rid, slotID: slot.id)
        } else if let hid = slot.habitID {
            event.url = DeepLinkTarget.makeURL(habitID: hid, slotID: slot.id)
        }

        let partInfo = slot.totalChunks > 1 ? "Part \(slot.chunkIndex) of \(slot.totalChunks) • " : ""
        let origin = slot.isHabitSlot ? "Habit" : "Reminders list '\(slot.listTitle)'"
        event.notes = "\(partInfo)\(origin)\nManaged by Timeous (your original Reminder remains untouched)."

        try store.save(event, span: .thisEvent, commit: true)

        let id = event.eventIdentifier ?? event.calendarItemIdentifier
        let ext = event.calendarItemExternalIdentifier ?? id
        return (id, ext)
    }

    public func updateTimeousEvent(for slot: ScheduledSlot, timeousCalendarID: String?) throws {
        guard hasCalendarAccess else { throw EventKitServiceError.calendarAccessDenied }
        guard let event = findEvent(for: slot) else {
            throw EventKitServiceError.eventNotFound
        }
        try Self.verifyCalendarWriteAllowed(
            eventCalendarID: event.calendar.calendarIdentifier,
            eventCalendarTitle: event.calendar.title,
            allowedTimeousCalendarID: timeousCalendarID
        )
        event.title = Self.formattedEventTitle(for: slot)
        event.startDate = slot.startDate
        event.endDate = slot.endDate
        try store.save(event, span: .thisEvent, commit: true)
    }

    public func deleteTimeousEvent(for slot: ScheduledSlot, timeousCalendarID: String?) throws {
        guard hasCalendarAccess else { throw EventKitServiceError.calendarAccessDenied }
        guard let event = findEvent(for: slot) else { return }
        try Self.verifyCalendarWriteAllowed(
            eventCalendarID: event.calendar.calendarIdentifier,
            eventCalendarTitle: event.calendar.title,
            allowedTimeousCalendarID: timeousCalendarID
        )
        try store.remove(event, span: .thisEvent, commit: true)
    }

    public func completeReminder(externalID: String, identifier: String?, strictReadOnly: Bool = false) throws {
        if strictReadOnly {
            throw EventKitServiceError.readOnlyRemindersEnabled
        }
        guard hasRemindersAccess else { throw EventKitServiceError.remindersAccessDenied }
        let item: EKCalendarItem?
        if let identifier, let found = store.calendarItem(withIdentifier: identifier) {
            item = found
        } else {
            item = store.calendarItems(withExternalIdentifier: externalID).first { $0 is EKReminder }
        }
        guard let reminder = item as? EKReminder else {
            throw EventKitServiceError.reminderNotFound
        }
        reminder.isCompleted = true
        reminder.completionDate = Date()
        try store.save(reminder, commit: true)
    }

    /// Finds an EKEvent linked to a ScheduledSlot, trying identifier first then external identifier.
    public func findEvent(for slot: ScheduledSlot) -> EKEvent? {
        if let identifier = slot.calendarEventIdentifier,
           let event = store.event(withIdentifier: identifier) {
            return event
        }
        if let extID = slot.calendarEventExternalID {
            return store.calendarItems(withExternalIdentifier: extID)
                .compactMap { $0 as? EKEvent }
                .first
        }
        return nil
    }

    // MARK: - Bi-Directional Reconciliation Logic (Pure & Testable Helper)

    public static func formattedEventTitle(for slot: ScheduledSlot) -> String {
        if slot.isHabitSlot {
            return "♥ \(slot.title)"
        }
        if slot.totalChunks > 1 {
            return "\(slot.title) (\(slot.chunkIndex)/\(slot.totalChunks))"
        }
        return slot.title
    }

    /// Reconciles local ScheduledSlots against live Calendar events and Reminders snapshots.
    /// Returns a report of external edits and deletions, and optionally deletes future unstarted calendar blocks
    /// for reminders that were checked off early in Apple Reminders.
    public func reconcile(
        slots: [ScheduledSlot],
        liveEvents: [CalendarEventSnapshot],
        liveReminders: [ReminderSnapshot],
        autoDeleteFutureOnCompletion: Bool,
        timeousCalendarID: String?,
        now: Date = Date()
    ) -> ReconciliationReport {
        Self.reconcile(
            slots: slots,
            liveEvents: liveEvents,
            liveReminders: liveReminders,
            autoDeleteFutureOnCompletion: autoDeleteFutureOnCompletion,
            now: now,
            eventExistsInStore: { [weak self] slot in
                self?.findEvent(for: slot) != nil
            },
            deleteEventInStore: { [weak self] slot in
                try? self?.deleteTimeousEvent(for: slot, timeousCalendarID: timeousCalendarID)
            }
        )
    }

    /// Pure, testable reconciliation core with injectable store callbacks.
    public static func reconcile(
        slots: [ScheduledSlot],
        liveEvents: [CalendarEventSnapshot],
        liveReminders: [ReminderSnapshot],
        autoDeleteFutureOnCompletion: Bool,
        now: Date = Date(),
        eventExistsInStore: (ScheduledSlot) -> Bool,
        deleteEventInStore: (ScheduledSlot) -> Void
    ) -> ReconciliationReport {
        var report = ReconciliationReport()
        let eventByID = Dictionary(liveEvents.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let eventByExt = Dictionary(liveEvents.map { ($0.externalID, $0) }, uniquingKeysWith: { first, _ in first })
        let reminderByExt = Dictionary(liveReminders.map { ($0.externalID, $0) }, uniquingKeysWith: { first, _ in first })

        // 1. Check completed reminders -> auto-delete remaining future unstarted slots if enabled
        let completedExternalIDs = Set(liveReminders.filter(\.isCompleted).map(\.externalID))
        for extID in completedExternalIDs {
            let matchingFutureSlots = slots.filter { slot in
                slot.reminderExternalID == extID &&
                slot.status == .scheduled &&
                slot.startDate > now
            }
            if !matchingFutureSlots.isEmpty {
                report.completedReminderExternalIDs.append(extID)
                if autoDeleteFutureOnCompletion {
                    for futureSlot in matchingFutureSlots {
                        deleteEventInStore(futureSlot)
                        futureSlot.status = .completed
                        report.autoCleanedFutureEventCount += 1
                    }
                }
            }
        }

        // 2. Check for external calendar moves/resizes or deletions on active scheduled slots
        for slot in slots where slot.status == .scheduled || slot.status == .inProgress {
            let matchedEvent: CalendarEventSnapshot? =
                slot.calendarEventIdentifier.flatMap { eventByID[$0] }
                ?? slot.calendarEventExternalID.flatMap { eventByExt[$0] }

            if let live = matchedEvent {
                let startDiff = abs(live.startDate.timeIntervalSince(slot.startDate))
                let endDiff = abs(live.endDate.timeIntervalSince(slot.endDate))
                if startDiff > 59 || endDiff > 59 {
                    slot.startDate = live.startDate
                    slot.endDate = live.endDate
                    slot.updatedAt = now
                    report.movedSlotIDs.append(slot.id)
                }
            } else if !eventExistsInStore(slot) {
                // Event was deleted externally in Apple Calendar
                slot.status = .detached
                slot.updatedAt = now
                report.deletedSlotIDs.append(slot.id)
            }

            // Refresh title if reminder was renamed in Apple Reminders
            if let rid = slot.reminderExternalID, let liveRem = reminderByExt[rid], liveRem.title != slot.title {
                slot.title = liveRem.title
            }
        }

        // 3. Cross-device hydration: adopt Timeous events created on another device (Mac <-> iPhone/iPad)
        // so neither device ever double-schedules a reminder already placed in iCloud Calendar.
        var knownSlotIDs = Set(slots.map(\.id))
        var knownEventIDs = Set(slots.compactMap(\.calendarEventIdentifier))
        var knownEventExtIDs = Set(slots.compactMap(\.calendarEventExternalID))

        for live in liveEvents where live.isTimeousManaged && !live.isAllDay {
            if knownEventIDs.contains(live.id) || knownEventExtIDs.contains(live.externalID) {
                continue
            }
            guard let urlStr = live.urlString,
                  let url = URL(string: urlStr),
                  let target = DeepLinkTarget.parse(url: url) else {
                continue
            }
            let slotID = target.slotID ?? UUID()
            if knownSlotIDs.contains(slotID) {
                continue
            }

            let parsedTitle = parseFormattedTitle(live.title)
            let reminderExtID: String?
            let habitID: UUID?
            switch target.kind {
            case .task(let rid):
                // Skip hydrating future events belonging to an already-completed reminder
                if completedExternalIDs.contains(rid) && live.startDate > now {
                    continue
                }
                reminderExtID = rid
                habitID = nil
            case .habit(let hid):
                reminderExtID = nil
                habitID = hid
            }

            let resolvedTitle = reminderExtID.flatMap { reminderByExt[$0]?.title } ?? parsedTitle.cleanTitle
            report.hydratedRemoteSlots.append(HydratedRemoteSlot(
                slotID: slotID,
                calendarEventIdentifier: live.id,
                calendarEventExternalID: live.externalID,
                reminderExternalID: reminderExtID,
                habitID: habitID,
                title: resolvedTitle,
                chunkIndex: parsedTitle.chunkIndex,
                totalChunks: parsedTitle.totalChunks,
                startDate: live.startDate,
                endDate: live.endDate
            ))
            knownSlotIDs.insert(slotID)
            knownEventIDs.insert(live.id)
            knownEventExtIDs.insert(live.externalID)
        }

        return report
    }

    /// Extracts clean title and optional "(chunk/total)" suffix from a Timeous event title.
    public nonisolated static func parseFormattedTitle(_ raw: String) -> (cleanTitle: String, chunkIndex: Int, totalChunks: Int) {
        var title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.hasPrefix("♥ ") {
            title = String(title.dropFirst(2))
        }
        let pattern = #"^(.*?)\s*\((\d+)/(\d+)\)$"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
           let tRange = Range(match.range(at: 1), in: title),
           let cRange = Range(match.range(at: 2), in: title),
           let totRange = Range(match.range(at: 3), in: title),
           let chunk = Int(title[cRange]),
           let total = Int(title[totRange]),
           chunk >= 1, total >= chunk {
            return (String(title[tRange]).trimmingCharacters(in: .whitespaces), chunk, total)
        }
        return (title, 1, 1)
    }

    // MARK: - Thread-Safe Color Helper

    public nonisolated static func hexString(from cgColor: CGColor?) -> String {
        guard let cgColor,
              let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = cgColor.converted(to: sRGB, intent: .defaultIntent, options: nil),
              let comps = converted.components,
              comps.count >= 3 else {
            return "#257DC7"
        }
        let r = Int(round(max(0, min(1, comps[0])) * 255))
        let g = Int(round(max(0, min(1, comps[1])) * 255))
        let b = Int(round(max(0, min(1, comps[2])) * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
