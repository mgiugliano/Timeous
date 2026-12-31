import AppKit
import EventKit
import Foundation
import ServiceManagement
import SwiftData
import SwiftUI

@MainActor
public final class AppState: ObservableObject {
    public let modelContext: ModelContext
    public let eventKit: EventKitService
    public let keychain: KeychainService
    public let aiAnalyzer: AITaskAnalyzer
    public let schedulingEngine: SchedulingEngine
    public let presenceMonitor: PresenceMonitor
    public let focusManager: FocusSessionManager

    @Published public var profile: RoutineProfile
    @Published public var calendars: [CalendarSourceInfo] = []
    @Published public var reminderLists: [ReminderListInfo] = []
    @Published public var events: [CalendarEventSnapshot] = []
    @Published public var reminders: [ReminderSnapshot] = []
    @Published public var taskMetadataByExternalID: [String: TaskMetadata] = [:]
    @Published public var scheduledSlots: [ScheduledSlot] = []
    @Published public var habits: [Habit] = []
    @Published public var feedbackEvents: [FeedbackEvent] = []

    @Published public var ghostProposals: [ScheduleProposal] = []
    @Published public var nudgeProposals: [ScheduleProposal] = []
    @Published public var activeNudgeIndex: Int = 0
    @Published public var currentFreeGap: TimeIntervalSlot?
    @Published public var nudgesPausedUntil: Date?
    @Published public var lastNudgeShownAt: Date?

    @Published public var selectedTaskExternalID: String?
    @Published public var isSyncing: Bool = false
    @Published public var isAnalyzingAI: Bool = false
    @Published public var statusMessage: String?
    @Published public var errorMessage: String?
    @Published public var showOnboarding: Bool = false

    private var fetchedEventWindow: DateInterval?

    // UI callbacks wired by the App / Scene layer
    public var onShowNudgeHUD: (() -> Void)?
    public var onHideNudgeHUD: (() -> Void)?
    public var onOpenPlannerWindow: (() -> Void)?

    public init(modelContext: ModelContext) {
        self.modelContext = modelContext
        self.eventKit = EventKitService()
        self.keychain = KeychainService()
        self.aiAnalyzer = AITaskAnalyzer()
        self.schedulingEngine = SchedulingEngine()
        self.presenceMonitor = PresenceMonitor()
        self.focusManager = FocusSessionManager()
        self.profile = Self.loadOrCreateProfile(in: modelContext)
        self.showOnboarding = !profile.hasCompletedOnboarding

        loadLocalStore()
        wireCallbacks()
    }

    private static func loadOrCreateProfile(in context: ModelContext) -> RoutineProfile {
        let descriptor = FetchDescriptor<RoutineProfile>()
        if let existing = (try? context.fetch(descriptor))?.first {
            return existing
        }
        let created = RoutineProfile()
        context.insert(created)
        try? context.save()
        return created
    }

    private func wireCallbacks() {
        eventKit.onStoreChanged = { [weak self] in
            Task { @MainActor [weak self] in
                await self?.refreshAll(triggerAI: true)
            }
        }

        presenceMonitor.onPresenceTick = { [weak self] in
            Task { @MainActor [weak self] in
                self?.evaluateProactiveNudge(force: false)
            }
        }

        focusManager.onSessionReachedZero = { [weak self] session in
            Task { @MainActor [weak self] in
                self?.statusMessage = "Time block finished for \"\(session.title)\". Mark done or extend +15m from the menu bar."
            }
        }
    }

    public func bootstrap() async {
        loadLocalStore()
        eventKit.refreshAuthorizationStatuses()
        presenceMonitor.startMonitoring(intervalSeconds: 60)

        if eventKit.hasCalendarAccess || eventKit.hasRemindersAccess {
            await refreshAll(triggerAI: true)
        }
    }

    // MARK: - Local SwiftData Loading

    public func loadLocalStore() {
        if let metas = try? modelContext.fetch(FetchDescriptor<TaskMetadata>()) {
            taskMetadataByExternalID = Dictionary(metas.map { ($0.reminderExternalID, $0) }, uniquingKeysWith: { first, _ in first })
        }
        if let slots = try? modelContext.fetch(FetchDescriptor<ScheduledSlot>(sortBy: [SortDescriptor(\.startDate)])) {
            scheduledSlots = slots
        }
        if let fetchedHabits = try? modelContext.fetch(FetchDescriptor<Habit>(sortBy: [SortDescriptor(\.createdAt)])) {
            habits = fetchedHabits
        }
        if let feedback = try? modelContext.fetch(FetchDescriptor<FeedbackEvent>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])) {
            feedbackEvents = feedback
        }
    }

    public func saveContext() {
        try? modelContext.save()
    }

    // MARK: - Permissions & Onboarding

    public func requestCalendarAndRemindersPermissions() async {
        do {
            if !eventKit.hasCalendarAccess {
                _ = try await eventKit.requestCalendarAccess()
            }
            if !eventKit.hasRemindersAccess {
                _ = try await eventKit.requestRemindersAccess()
            }
            if eventKit.hasCalendarAccess {
                let calID = try eventKit.ensureTimeousCalendar(
                    savedIdentifier: profile.timeousCalendarIdentifier,
                    name: profile.timeousCalendarName
                )
                profile.timeousCalendarIdentifier = calID
                saveContext()
            }
            await refreshAll(triggerAI: true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func completeOnboarding() {
        profile.hasCompletedOnboarding = true
        saveContext()
        showOnboarding = false
        Task { await refreshAll(triggerAI: true) }
    }

    // MARK: - Refresh, Consolidation & Bi-Directional Sync

    public func refreshAll(triggerAI: Bool = true, showSyncReport: Bool = false, horizonDays: Int? = nil) async {
        guard !isSyncing else { return }
        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }

        eventKit.refreshAuthorizationStatuses()
        let calCountBefore = events.count
        let remCountBefore = reminders.count
        var didSyncAnySource = false

        if eventKit.hasCalendarAccess {
            didSyncAnySource = true
            if profile.timeousCalendarIdentifier == nil {
                profile.timeousCalendarIdentifier = try? eventKit.ensureTimeousCalendar(
                    savedIdentifier: nil,
                    name: profile.timeousCalendarName
                )
            }
            calendars = eventKit.fetchEventCalendars(timeousCalendarID: profile.timeousCalendarIdentifier)

            // Default: watch all non-Timeous calendars on first run
            if profile.busyCalendarIDs.isEmpty && !calendars.isEmpty {
                profile.busyCalendarIDs = Set(calendars.map(\.id))
            }

            let now = Date()
            let futureSpan = max(45, (horizonDays ?? profile.defaultPlanningHorizonDays) + 14)
            let windowStart = Calendar.current.date(byAdding: .day, value: -14, to: Calendar.current.startOfDay(for: now)) ?? now
            let windowEnd = Calendar.current.date(byAdding: .day, value: futureSpan, to: Calendar.current.startOfDay(for: now)) ?? now
            fetchedEventWindow = DateInterval(start: windowStart, end: windowEnd)
            events = eventKit.fetchEvents(
                from: windowStart,
                to: windowEnd,
                calendarIDs: profile.busyCalendarIDs,
                timeousCalendarID: profile.timeousCalendarIdentifier
            )
        }

        var allFetchedReminders: [ReminderSnapshot] = []
        if eventKit.hasRemindersAccess {
            didSyncAnySource = true
            reminderLists = eventKit.fetchReminderLists()
            if profile.watchedReminderListIDs.isEmpty && !reminderLists.isEmpty {
                profile.watchedReminderListIDs = Set(reminderLists.map(\.id))
            }

            let cutoff = Calendar.current.date(byAdding: .day, value: -14, to: Date())
            allFetchedReminders = await eventKit.fetchReminders(
                listIDs: profile.watchedReminderListIDs,
                includeCompletedSince: cutoff
            )
            reminders = allFetchedReminders.filter { !$0.isCompleted }
            if selectedTaskExternalID == nil || !reminders.contains(where: { $0.externalID == selectedTaskExternalID }) {
                selectedTaskExternalID = reminders.first?.externalID
            }
        }

        // Bi-directional reconciliation (handles external Calendar edits/deletions AND completed Reminders auto-cleanup)
        let report = eventKit.reconcile(
            slots: scheduledSlots,
            liveEvents: events,
            liveReminders: allFetchedReminders,
            autoDeleteFutureOnCompletion: profile.autoDeleteFutureSlotsOnReminderCompletion,
            timeousCalendarID: profile.timeousCalendarIdentifier,
            now: Date()
        )

        for movedID in report.movedSlotIDs {
            if let slot = scheduledSlots.first(where: { $0.id == movedID }) {
                recordFeedback(action: .moved, at: slot.startDate, energy: slot.energy, listTitle: slot.listTitle, note: "Moved in Apple Calendar")
            }
        }
        for completedExtID in report.completedReminderExternalIDs {
            let meta = taskMetadataByExternalID[completedExtID]
            recordFeedback(
                action: .completed,
                at: Date(),
                energy: meta?.energy ?? .medium,
                listTitle: meta?.lastKnownListTitle ?? "",
                note: "Completed in Apple Reminders"
            )
        }
        for remote in report.hydratedRemoteSlots {
            let meta = remote.reminderExternalID.flatMap { taskMetadataByExternalID[$0] }
            let hydrated = ScheduledSlot(
                id: remote.slotID,
                calendarEventExternalID: remote.calendarEventExternalID,
                calendarEventIdentifier: remote.calendarEventIdentifier,
                reminderExternalID: remote.reminderExternalID,
                habitID: remote.habitID,
                title: remote.title,
                chunkIndex: remote.chunkIndex,
                totalChunks: remote.totalChunks,
                startDate: remote.startDate,
                endDate: remote.endDate,
                status: remote.endDate <= Date() ? .completed : .scheduled,
                listTitle: meta?.lastKnownListTitle ?? (remote.habitID != nil ? "Habits" : ""),
                energy: meta?.energy ?? (remote.habitID != nil ? .errand : .medium)
            )
            modelContext.insert(hydrated)
            scheduledSlots.append(hydrated)
        }
        if report.autoCleanedFutureEventCount > 0 {
            if eventKit.hasCalendarAccess, let win = fetchedEventWindow {
                events = eventKit.fetchEvents(
                    from: win.start,
                    to: win.end,
                    calendarIDs: profile.busyCalendarIDs,
                    timeousCalendarID: profile.timeousCalendarIdentifier
                )
            }
        }

        // Ensure metadata entries exist for every incomplete reminder & collect stale/new ones
        var needsAnalysis: [ReminderSnapshot] = []
        for rem in reminders {
            let fingerprint = rem.contentFingerprint
            if let existing = taskMetadataByExternalID[rem.externalID] {
                existing.reminderIdentifier = rem.id
                existing.lastKnownTitle = rem.title
                existing.lastKnownListID = rem.listID
                existing.lastKnownListTitle = rem.listTitle
                if !existing.isUserLocked && (existing.contentHash != fingerprint || (!existing.isAIAnalyzed && currentAIConfig().isConfigured)) {
                    existing.contentHash = fingerprint
                    needsAnalysis.append(rem)
                }
            } else {
                let local = HeuristicTaskEstimator.estimate(for: rem)
                let meta = TaskMetadata(
                    reminderExternalID: rem.externalID,
                    reminderIdentifier: rem.id,
                    contentHash: fingerprint,
                    lastKnownTitle: rem.title,
                    lastKnownListID: rem.listID,
                    lastKnownListTitle: rem.listTitle,
                    estimatedMinutes: local.estimatedMinutes,
                    isSplittable: local.isSplittable,
                    minChunkMinutes: local.minChunkMinutes,
                    preferredChunkMinutes: local.preferredChunkMinutes,
                    priorityScore: local.priorityScore,
                    energy: local.energy,
                    preferredTime: local.preferredTime,
                    tags: local.tags,
                    aiRationale: local.rationale,
                    isAIAnalyzed: false,
                    isUserLocked: false
                )
                modelContext.insert(meta)
                taskMetadataByExternalID[rem.externalID] = meta
                needsAnalysis.append(rem)
            }
        }

        saveContext()
        loadLocalStore()
        refreshCurrentFreeGap()

        if showSyncReport && didSyncAnySource {
            var parts: [String] = []
            parts.append("\(events.count) events across \(profile.busyCalendarIDs.count) calendar\(profile.busyCalendarIDs.count == 1 ? "" : "s")")
            parts.append("\(reminders.count) reminders from \(profile.watchedReminderListIDs.count) list\(profile.watchedReminderListIDs.count == 1 ? "" : "s")")
            if !report.movedSlotIDs.isEmpty {
                parts.append("\(report.movedSlotIDs.count) moved")
            }
            if !report.deletedSlotIDs.isEmpty {
                parts.append("\(report.deletedSlotIDs.count) unscheduled")
            }
            if !report.hydratedRemoteSlots.isEmpty {
                parts.append("\(report.hydratedRemoteSlots.count) synced from other device(s)")
            }
            if report.autoCleanedFutureEventCount > 0 {
                parts.append("\(report.autoCleanedFutureEventCount) future block(s) cleaned")
            }
            let eventDelta = events.count - calCountBefore
            let remDelta = reminders.count - remCountBefore
            let deltaNote = (eventDelta != 0 || remDelta != 0)
                ? " (\(eventDelta >= 0 ? "+\(eventDelta)" : "\(eventDelta)") events, \(remDelta >= 0 ? "+\(remDelta)" : "\(remDelta)") reminders)"
                : ""
            statusMessage = "Synced \(parts.joined(separator: " • "))\(deltaNote) at \(Date().formatted(date: .omitted, time: .shortened))."
        } else if report.autoCleanedFutureEventCount > 0 {
            statusMessage = "Cleaned up \(report.autoCleanedFutureEventCount) future block\(report.autoCleanedFutureEventCount == 1 ? "" : "s") for completed reminder(s)."
        }

        if triggerAI && profile.aiAutoAnalyzeEnabled && !needsAnalysis.isEmpty && currentAIConfig().isConfigured {
            await runAIAnalysis(for: needsAnalysis)
        }
    }

    /// Ensures calendar events are loaded whenever the user navigates beyond the default fetched window (e.g. Month view).
    public func ensureEventsLoaded(covering targetDate: Date) {
        guard eventKit.hasCalendarAccess else { return }
        if let win = fetchedEventWindow,
           targetDate >= win.start.addingTimeInterval(3 * 86_400) &&
           targetDate <= win.end.addingTimeInterval(-7 * 86_400) {
            return
        }
        let cal = Calendar.current
        let base = cal.startOfDay(for: targetDate)
        let newStart = min(fetchedEventWindow?.start ?? base, cal.date(byAdding: .day, value: -21, to: base) ?? base)
        let newEnd = max(fetchedEventWindow?.end ?? base, cal.date(byAdding: .day, value: 45, to: base) ?? base)
        fetchedEventWindow = DateInterval(start: newStart, end: newEnd)
        events = eventKit.fetchEvents(
            from: newStart,
            to: newEnd,
            calendarIDs: profile.busyCalendarIDs,
            timeousCalendarID: profile.timeousCalendarIdentifier
        )
    }

    /// Sorts reminders for the sidebar according to the selected sort mode.
    public func sortedReminders(_ items: [ReminderSnapshot], by option: TaskSortOption) -> [ReminderSnapshot] {
        Self.sortReminders(items, metadataByID: taskMetadataByExternalID, by: option)
    }

    public static func sortReminders(
        _ items: [ReminderSnapshot],
        metadataByID: [String: TaskMetadata],
        by option: TaskSortOption
    ) -> [ReminderSnapshot] {
        items.sorted { lhs, rhs in
            let lMeta = metadataByID[lhs.externalID]
            let rMeta = metadataByID[rhs.externalID]

            switch option {
            case .urgency:
                let lp = lMeta?.priorityScore ?? 50
                let rp = rMeta?.priorityScore ?? 50
                if lp != rp { return lp > rp }
                return (lhs.dueDate ?? .distantFuture) < (rhs.dueDate ?? .distantFuture)

            case .deadline:
                let ld = lhs.dueDate ?? .distantFuture
                let rd = rhs.dueDate ?? .distantFuture
                if ld != rd { return ld < rd }
                return (lMeta?.priorityScore ?? 50) > (rMeta?.priorityScore ?? 50)

            case .list:
                if lhs.listTitle != rhs.listTitle {
                    return lhs.listTitle.localizedCaseInsensitiveCompare(rhs.listTitle) == .orderedAscending
                }
                return (lMeta?.priorityScore ?? 50) > (rMeta?.priorityScore ?? 50)

            case .durationAscending:
                let ld = lMeta?.estimatedMinutes ?? 45
                let rd = rMeta?.estimatedMinutes ?? 45
                if ld != rd { return ld < rd }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending

            case .durationDescending:
                let ld = lMeta?.estimatedMinutes ?? 45
                let rd = rMeta?.estimatedMinutes ?? 45
                if ld != rd { return ld > rd }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending

            case .title:
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }
    }

    // MARK: - AI Enrichment

    public func currentAIConfig() -> AIConfiguration {
        AIConfiguration(
            baseURL: profile.aiBaseURL,
            apiKey: keychain.loadAPIKey(),
            model: profile.aiModel,
            customContext: profile.aiCustomContext
        )
    }

    public func runAIAnalysis(for subset: [ReminderSnapshot]? = nil, includeLocked: Bool = false) async {
        let targets = (subset ?? reminders).filter { rem in
            if includeLocked { return true }
            return !(taskMetadataByExternalID[rem.externalID]?.isUserLocked ?? false)
        }
        guard !targets.isEmpty else { return }

        isAnalyzingAI = true
        defer { isAnalyzingAI = false }

        do {
            let assessments = try await aiAnalyzer.analyze(reminders: targets, config: currentAIConfig())
            for item in assessments {
                if let meta = taskMetadataByExternalID[item.reminderExternalID] {
                    meta.estimatedMinutes = item.estimatedMinutes
                    meta.isSplittable = item.isSplittable
                    meta.minChunkMinutes = item.minChunkMinutes
                    meta.preferredChunkMinutes = item.preferredChunkMinutes
                    meta.priorityScore = item.priorityScore
                    meta.energy = item.energy
                    meta.preferredTime = item.preferredTime
                    meta.tags = item.tags
                    meta.aiRationale = item.rationale
                    meta.isAIAnalyzed = item.fromAI
                    meta.lastAnalyzedAt = Date()
                    meta.updatedAt = Date()
                }
            }
            saveContext()
            loadLocalStore()
            refreshCurrentFreeGap()
            let aiCount = assessments.filter(\.fromAI).count
            if aiCount > 0 {
                statusMessage = "AI assessed \(aiCount) reminder\(aiCount == 1 ? "" : "s")."
            }
        } catch {
            errorMessage = "AI analysis fallback used: \(error.localizedDescription)"
        }
    }

    public func testAIConnection(baseURL: String, apiKey: String?, model: String) async -> Result<String, Error> {
        let cfg = AIConfiguration(baseURL: baseURL, apiKey: apiKey, model: model)
        do {
            let reply = try await aiAnalyzer.testConnection(config: cfg)
            return .success(reply)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Scheduling & Ahead Planning

    public var adaptiveLearner: AdaptivePreferenceModel {
        AdaptivePreferenceModel(signals: feedbackEvents.map(FeedbackSignal.init(from:)))
    }

    public func scheduledMinutes(for reminderExternalID: String) -> Int {
        scheduledSlots
            .filter { $0.reminderExternalID == reminderExternalID && ($0.status == .scheduled || $0.status == .inProgress || $0.status == .completed) }
            .reduce(0) { $0 + $1.durationMinutes }
    }

    public func buildSchedulableTasks() -> [SchedulableTask] {
        let domains = profile.listDomains
        return reminders.compactMap { rem in
            guard let meta = taskMetadataByExternalID[rem.externalID] else { return nil }
            return SchedulableTask(
                id: rem.externalID,
                title: rem.title,
                listID: rem.listID,
                listTitle: rem.listTitle,
                dueDate: rem.dueDate,
                estimatedMinutes: meta.estimatedMinutes,
                alreadyScheduledMinutes: scheduledMinutes(for: rem.externalID),
                isSplittable: meta.isSplittable,
                minChunkMinutes: meta.minChunkMinutes,
                preferredChunkMinutes: meta.preferredChunkMinutes,
                priorityScore: meta.priorityScore,
                energy: meta.energy,
                preferredTime: meta.preferredTime,
                tags: meta.tags,
                domain: domains[rem.listID] ?? .anytime
            )
        }
    }

    public func buildSchedulableHabits(now: Date = Date()) -> [SchedulableHabit] {
        let cal = Calendar.current
        let weekStart = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? cal.startOfDay(for: now)
        let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) ?? now

        return habits.filter(\.isEnabled).map { habit in
            let thisWeekSlots = scheduledSlots.filter { slot in
                slot.habitID == habit.id &&
                (slot.status == .scheduled || slot.status == .inProgress || slot.status == .completed) &&
                slot.startDate >= weekStart && slot.startDate < weekEnd
            }
            let days = Set(thisWeekSlots.map { cal.startOfDay(for: $0.startDate) })
            return SchedulableHabit(
                id: habit.id,
                title: habit.title,
                durationMinutes: habit.durationMinutes,
                targetCountPerWeek: habit.targetCountPerWeek,
                alreadyCountThisWeek: thisWeekSlots.count,
                scheduledDayStartsThisWeek: days,
                preferredTime: habit.preferredTime,
                energy: habit.energy,
                categoryTag: habit.categoryTag
            )
        }
    }

    public func generateAheadPlan(horizonDays: Int? = nil) {
        let days = max(1, min(60, horizonDays ?? profile.defaultPlanningHorizonDays))
        let now = Date()
        let end = Calendar.current.date(byAdding: .day, value: days, to: Calendar.current.startOfDay(for: now)) ?? now.addingTimeInterval(Double(days) * 86_400)
        ensureEventsLoaded(covering: end)
        let horizon = DateInterval(start: now, end: end)

        let proposals = schedulingEngine.proposeSchedule(
            tasks: buildSchedulableTasks(),
            habits: buildSchedulableHabits(now: now),
            busyEvents: events,
            horizon: horizon,
            config: ScheduleConfig(from: profile),
            learner: adaptiveLearner,
            now: now
        )
        ghostProposals = proposals
        statusMessage = proposals.isEmpty
            ? "No unscheduled tasks fit the selected \(days)-day horizon."
            : "Prepared \(proposals.count) proposed block\(proposals.count == 1 ? "" : "s") across the next \(days) day\(days == 1 ? "" : "s")."
    }

    public func clearGhostProposals() {
        ghostProposals = []
    }

    @discardableResult
    public func commitProposal(_ proposal: ScheduleProposal) -> ScheduledSlot? {
        do {
            let calID = try eventKit.ensureTimeousCalendar(
                savedIdentifier: profile.timeousCalendarIdentifier,
                name: profile.timeousCalendarName
            )
            profile.timeousCalendarIdentifier = calID

            let slot: ScheduledSlot
            switch proposal.kind {
            case .task(let rid):
                slot = ScheduledSlot(
                    reminderExternalID: rid,
                    title: proposal.title,
                    chunkIndex: proposal.chunkIndex,
                    totalChunks: proposal.totalChunks,
                    startDate: proposal.startDate,
                    endDate: proposal.endDate,
                    status: .scheduled,
                    listTitle: proposal.listTitle,
                    energy: proposal.energy
                )
            case .habit(let hid):
                slot = ScheduledSlot(
                    habitID: hid,
                    title: proposal.title,
                    chunkIndex: 1,
                    totalChunks: 1,
                    startDate: proposal.startDate,
                    endDate: proposal.endDate,
                    status: .scheduled,
                    listTitle: "Habits",
                    energy: proposal.energy
                )
            }

            let created = try eventKit.createTimeousEvent(for: slot, timeousCalendarID: calID)
            slot.calendarEventIdentifier = created.identifier
            slot.calendarEventExternalID = created.externalID

            modelContext.insert(slot)
            recordFeedback(action: .accepted, at: slot.startDate, energy: slot.energy, listTitle: slot.listTitle, note: "Committed proposal")
            saveContext()

            ghostProposals.removeAll { $0.id == proposal.id }
            loadLocalStore()
            Task { await refreshAll(triggerAI: false) }
            return slot
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func commitAllGhostProposals() {
        let toCommit = ghostProposals
        for proposal in toCommit {
            _ = commitProposal(proposal)
        }
        statusMessage = "Scheduled \(toCommit.count) block\(toCommit.count == 1 ? "" : "s") onto your \(profile.timeousCalendarName) calendar."
    }

    /// Manually schedules a task at a chosen time, optionally splitting it into multiple chunks.
    public func scheduleTaskManually(
        reminderExternalID: String,
        startDate: Date,
        totalMinutes: Int? = nil,
        splitCount: Int = 1
    ) {
        guard let rem = reminders.first(where: { $0.externalID == reminderExternalID }),
              let meta = taskMetadataByExternalID[reminderExternalID] else { return }

        let minutesToPlace = max(15, totalMinutes ?? max(meta.minChunkMinutes, meta.estimatedMinutes - scheduledMinutes(for: reminderExternalID)))
        let chunks = max(1, min(6, splitCount))

        if chunks == 1 {
            let proposal = ScheduleProposal(
                kind: .task(reminderExternalID: reminderExternalID),
                title: rem.title,
                listTitle: rem.listTitle,
                energy: meta.energy,
                startDate: startDate,
                endDate: startDate.addingTimeInterval(TimeInterval(minutesToPlace * 60)),
                chunkIndex: 1,
                totalChunks: 1,
                score: 100,
                reason: "Manually placed"
            )
            _ = commitProposal(proposal)
            return
        }

        // Multi-chunk manual split: first chunk at startDate, remaining chunks auto-placed in subsequent best free gaps
        let perChunk = max(15, ((minutesToPlace / chunks + 2) / 5) * 5)
        let firstEnd = startDate.addingTimeInterval(TimeInterval(perChunk * 60))

        var manualProposals: [ScheduleProposal] = [
            ScheduleProposal(
                kind: .task(reminderExternalID: reminderExternalID),
                title: rem.title,
                listTitle: rem.listTitle,
                energy: meta.energy,
                startDate: startDate,
                endDate: firstEnd,
                chunkIndex: 1,
                totalChunks: chunks,
                score: 100,
                reason: "Manual split (1/\(chunks))"
            )
        ]

        let remainingMinutes = max(0, minutesToPlace - perChunk)
        if remainingMinutes >= 15 {
            let horizonEnd = Calendar.current.date(byAdding: .day, value: max(5, profile.defaultPlanningHorizonDays), to: firstEnd) ?? firstEnd.addingTimeInterval(5 * 86_400)
            let synthTask = SchedulableTask(
                id: reminderExternalID,
                title: rem.title,
                listID: rem.listID,
                listTitle: rem.listTitle,
                dueDate: rem.dueDate,
                estimatedMinutes: remainingMinutes,
                alreadyScheduledMinutes: 0,
                isSplittable: true,
                minChunkMinutes: min(perChunk, 20),
                preferredChunkMinutes: perChunk,
                priorityScore: meta.priorityScore,
                energy: meta.energy,
                preferredTime: meta.preferredTime,
                tags: meta.tags,
                domain: profile.listDomains[rem.listID] ?? .anytime
            )
            let extraBusy = events + [
                CalendarEventSnapshot(
                    id: "temp-first", externalID: "temp-first", calendarID: "temp", calendarTitle: "Timeous",
                    calendarColorHex: "#257DC7", title: rem.title, startDate: startDate, endDate: firstEnd,
                    isAllDay: false, urlString: nil, notes: nil, isTimeousManaged: true
                )
            ]
            let followUps = schedulingEngine.proposeSchedule(
                tasks: [synthTask],
                habits: [],
                busyEvents: extraBusy,
                horizon: DateInterval(start: firstEnd.addingTimeInterval(300), end: horizonEnd),
                config: ScheduleConfig(from: profile),
                learner: adaptiveLearner,
                now: firstEnd
            )
            manualProposals.append(contentsOf: followUps)
        }

        let total = manualProposals.count
        for idx in manualProposals.indices {
            manualProposals[idx].chunkIndex = idx + 1
            manualProposals[idx].totalChunks = total
            _ = commitProposal(manualProposals[idx])
        }
        recordFeedback(action: .splitAdjusted, at: startDate, energy: meta.energy, listTitle: rem.listTitle, note: "Split into \(total) slots")
    }

    public func moveOrResizeSlot(_ slot: ScheduledSlot, newStart: Date, newEnd: Date) {
        guard newEnd > newStart else { return }
        slot.startDate = newStart
        slot.endDate = newEnd
        slot.updatedAt = Date()
        do {
            try eventKit.updateTimeousEvent(for: slot, timeousCalendarID: profile.timeousCalendarIdentifier)
            recordFeedback(action: .moved, at: newStart, energy: slot.energy, listTitle: slot.listTitle, note: "Adjusted in Timeous Planner")
            saveContext()
            Task { await refreshAll(triggerAI: false) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func unscheduleSlot(_ slot: ScheduledSlot) {
        try? eventKit.deleteTimeousEvent(for: slot, timeousCalendarID: profile.timeousCalendarIdentifier)
        modelContext.delete(slot)
        saveContext()
        loadLocalStore()
        Task { await refreshAll(triggerAI: false) }
    }

    // MARK: - Focus Session Controls

    public func startFocus(on proposal: ScheduleProposal) {
        if let slot = commitProposal(proposal) {
            startFocus(on: slot)
        }
    }

    public func startFocus(on slot: ScheduledSlot) {
        slot.status = .inProgress
        saveContext()
        focusManager.start(slot: slot)
        onHideNudgeHUD?()
    }

    public func extendActiveFocus(minutes: Int = 15) {
        guard let session = focusManager.activeSession else { return }
        focusManager.extend(minutes: minutes)
        if let slot = scheduledSlots.first(where: { $0.id == session.slotID }) {
            slot.endDate = slot.endDate.addingTimeInterval(TimeInterval(minutes * 60))
            try? eventKit.updateTimeousEvent(for: slot, timeousCalendarID: profile.timeousCalendarIdentifier)
            recordFeedback(action: .extended, at: Date(), energy: slot.energy, listTitle: slot.listTitle, note: "+\(minutes)m")
            saveContext()
        }
    }

    public func finishActiveFocus(completeLinkedReminder: Bool) {
        guard let ended = focusManager.stop() else { return }
        if let slot = scheduledSlots.first(where: { $0.id == ended.slotID }) {
            slot.status = .completed
            slot.endDate = max(slot.startDate.addingTimeInterval(300), min(slot.endDate, Date()))
            try? eventKit.updateTimeousEvent(for: slot, timeousCalendarID: profile.timeousCalendarIdentifier)
            recordFeedback(action: .completed, at: ended.startedAt, energy: slot.energy, listTitle: slot.listTitle, note: "Completed focus block")
        }

        if completeLinkedReminder, !profile.strictReadOnlyReminders, let rid = ended.reminderExternalID {
            let meta = taskMetadataByExternalID[rid]
            do {
                try eventKit.completeReminder(
                    externalID: rid,
                    identifier: meta?.reminderIdentifier,
                    strictReadOnly: profile.strictReadOnlyReminders
                )
                // Clean up remaining future unstarted slots immediately if enabled
                if profile.autoDeleteFutureSlotsOnReminderCompletion {
                    let now = Date()
                    for future in scheduledSlots where future.reminderExternalID == rid && future.status == .scheduled && future.startDate > now {
                        try? eventKit.deleteTimeousEvent(for: future, timeousCalendarID: profile.timeousCalendarIdentifier)
                        future.status = .completed
                    }
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        saveContext()
        loadLocalStore()
        Task { await refreshAll(triggerAI: false) }
    }

    public func rescheduleRemainderOfActiveFocus() {
        guard let ended = focusManager.stop() else { return }
        let now = Date()
        let remainingMinutes = max(0, ended.remainingSeconds(at: now) / 60)

        if let slot = scheduledSlots.first(where: { $0.id == ended.slotID }) {
            slot.endDate = max(slot.startDate.addingTimeInterval(300), now)
            slot.status = .completed
            try? eventKit.updateTimeousEvent(for: slot, timeousCalendarID: profile.timeousCalendarIdentifier)
            saveContext()
        }

        if remainingMinutes >= 15, let rid = ended.reminderExternalID {
            let horizonEnd = Calendar.current.date(byAdding: .day, value: 3, to: now) ?? now.addingTimeInterval(3 * 86_400)
            if let meta = taskMetadataByExternalID[rid], let rem = reminders.first(where: { $0.externalID == rid }) {
                let remainderTask = SchedulableTask(
                    id: rid, title: rem.title, listID: rem.listID, listTitle: rem.listTitle,
                    dueDate: rem.dueDate, estimatedMinutes: remainingMinutes, alreadyScheduledMinutes: 0,
                    isSplittable: meta.isSplittable, minChunkMinutes: 15, preferredChunkMinutes: remainingMinutes,
                    priorityScore: min(100, meta.priorityScore + 10), energy: meta.energy,
                    preferredTime: meta.preferredTime, tags: meta.tags,
                    domain: profile.listDomains[rem.listID] ?? .anytime
                )
                let proposals = schedulingEngine.proposeSchedule(
                    tasks: [remainderTask],
                    habits: [],
                    busyEvents: events,
                    horizon: DateInterval(start: now.addingTimeInterval(900), end: horizonEnd),
                    config: ScheduleConfig(from: profile),
                    learner: adaptiveLearner,
                    now: now
                )
                if let first = proposals.first {
                    _ = commitProposal(first)
                    statusMessage = "Rescheduled remaining \(formatDuration(remainingMinutes)) to \(first.startDate.formatted(date: .abbreviated, time: .shortened))."
                }
            }
        }
        Task { await refreshAll(triggerAI: false) }
    }

    // MARK: - Proactive "Free Slot Now" Nudges

    public func refreshCurrentFreeGap(now: Date = Date()) {
        let gap = schedulingEngine.currentFreeGap(
            now: now,
            busyEvents: events,
            config: ScheduleConfig(from: profile)
        )
        currentFreeGap = gap
        if let gap {
            nudgeProposals = schedulingEngine.proposeImmediateTasks(
                now: now,
                freeGap: gap,
                tasks: buildSchedulableTasks(),
                habits: buildSchedulableHabits(now: now),
                config: ScheduleConfig(from: profile),
                learner: adaptiveLearner,
                limit: 5
            )
            if activeNudgeIndex >= nudgeProposals.count { activeNudgeIndex = 0 }
        } else {
            nudgeProposals = []
            activeNudgeIndex = 0
        }
    }

    public func evaluateProactiveNudge(force: Bool) {
        let now = Date()
        refreshCurrentFreeGap(now: now)

        guard !nudgeProposals.isEmpty, currentFreeGap != nil else {
            if force {
                statusMessage = "No open free slot right now (or no matching unscheduled tasks)."
            }
            return
        }

        if !force {
            guard profile.nudgesEnabled else { return }
            guard !focusManager.isActive else { return }
            if let pausedUntil = nudgesPausedUntil, pausedUntil > now { return }
            if let lastShown = lastNudgeShownAt,
               now.timeIntervalSince(lastShown) < TimeInterval(profile.nudgeCooldownMinutes * 60) {
                return
            }
            guard presenceMonitor.isUserEligibleForNudge(
                idleThresholdSeconds: profile.idleThresholdSeconds,
                suppressInFullscreen: profile.suppressNudgesInFullscreen
            ) else {
                return
            }
        }

        activeNudgeIndex = 0
        lastNudgeShownAt = now
        onShowNudgeHUD?()
    }

    public func cycleNudgeProposal() {
        guard !nudgeProposals.isEmpty else { return }
        let skipped = nudgeProposals[activeNudgeIndex]
        recordFeedback(action: .declined, at: Date(), energy: skipped.energy, listTitle: skipped.listTitle, note: "Skipped in nudge")
        activeNudgeIndex = (activeNudgeIndex + 1) % nudgeProposals.count
    }

    public func snoozeNudges(minutes: Int) {
        if activeNudgeIndex < nudgeProposals.count {
            let current = nudgeProposals[activeNudgeIndex]
            recordFeedback(action: .snoozed, at: Date(), energy: current.energy, listTitle: current.listTitle, note: "Snoozed \(minutes)m")
        }
        nudgesPausedUntil = Date().addingTimeInterval(TimeInterval(minutes * 60))
        onHideNudgeHUD?()
    }

    public func dismissCurrentNudge() {
        if activeNudgeIndex < nudgeProposals.count {
            let current = nudgeProposals[activeNudgeIndex]
            recordFeedback(action: .declined, at: Date(), energy: current.energy, listTitle: current.listTitle, note: "Dismissed nudge")
        }
        lastNudgeShownAt = Date()
        onHideNudgeHUD?()
    }

    // MARK: - Habits CRUD

    public func addHabit(
        title: String,
        symbolName: String,
        colorHex: String,
        targetCountPerWeek: Int,
        durationMinutes: Int,
        preferredTime: TimeOfDayPreference,
        energy: EnergyLevel,
        categoryTag: String
    ) {
        let habit = Habit(
            title: title,
            symbolName: symbolName,
            colorHex: colorHex,
            targetCountPerWeek: targetCountPerWeek,
            durationMinutes: durationMinutes,
            preferredTime: preferredTime,
            energy: energy,
            categoryTag: categoryTag
        )
        modelContext.insert(habit)
        saveContext()
        loadLocalStore()
    }

    public func deleteHabit(_ habit: Habit) {
        modelContext.delete(habit)
        saveContext()
        loadLocalStore()
    }

    // MARK: - Adaptive Feedback & Reset

    public func recordFeedback(
        action: FeedbackAction,
        at date: Date,
        energy: EnergyLevel,
        listTitle: String,
        tags: [String] = [],
        note: String = ""
    ) {
        let cal = Calendar.current
        let hour = cal.component(.hour, from: date)
        let weekday = cal.component(.weekday, from: date)
        let event = FeedbackEvent(
            timestamp: Date(),
            action: action,
            hourOfDay: hour,
            isWeekend: weekday == 1 || weekday == 7,
            energy: energy,
            listTitle: listTitle,
            tags: tags,
            note: note
        )
        modelContext.insert(event)
        saveContext()
        feedbackEvents.insert(event, at: 0)
    }

    public func resetAdaptiveLearning() {
        for item in feedbackEvents {
            modelContext.delete(item)
        }
        saveContext()
        feedbackEvents = []
        statusMessage = "Adaptive preference history reset."
    }

    // MARK: - Deep Links (`timeous://`)

    public func handleDeepLink(_ url: URL) {
        guard let target = DeepLinkTarget.parse(url: url) else { return }
        switch target.kind {
        case .task(let rid):
            selectedTaskExternalID = rid
            onOpenPlannerWindow?()
        case .habit:
            onOpenPlannerWindow?()
        }
    }

    // MARK: - Launch at Login (Mac App Store–safe SMAppService)

    public var isLaunchAtLoginEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            errorMessage = "Could not update Launch at Login: \(error.localizedDescription)"
        }
    }
}
