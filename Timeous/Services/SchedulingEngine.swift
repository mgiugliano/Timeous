import Foundation

public struct TimeIntervalSlot: Hashable, Sendable, Identifiable {
    public let start: Date
    public let end: Date

    public var id: String { "\(start.timeIntervalSince1970)-\(end.timeIntervalSince1970)" }

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    public var durationMinutes: Int {
        max(0, Int(end.timeIntervalSince(start) / 60))
    }
}

public struct ScheduleConfig: Sendable {
    public var chronotype: Chronotype
    public var wakeMinutes: Int
    public var sleepMinutes: Int
    public var weekdaySchedules: [WeekdaySchedule]
    public var protectedBlocks: [ProtectedBlock]
    public var bufferMinutes: Int
    public var minimumSlotMinutes: Int

    public init(
        chronotype: Chronotype = .balanced,
        wakeMinutes: Int = 7 * 60,
        sleepMinutes: Int = 22 * 60 + 30,
        weekdaySchedules: [WeekdaySchedule] = WeekdaySchedule.defaultWeek,
        protectedBlocks: [ProtectedBlock] = ProtectedBlock.defaults,
        bufferMinutes: Int = 10,
        minimumSlotMinutes: Int = 25
    ) {
        self.chronotype = chronotype
        self.wakeMinutes = wakeMinutes
        self.sleepMinutes = sleepMinutes
        self.weekdaySchedules = weekdaySchedules
        self.protectedBlocks = protectedBlocks
        self.bufferMinutes = bufferMinutes
        self.minimumSlotMinutes = minimumSlotMinutes
    }

    public init(from profile: RoutineProfile) {
        self.chronotype = profile.chronotype
        self.wakeMinutes = profile.wakeMinutes
        self.sleepMinutes = profile.sleepMinutes
        self.weekdaySchedules = profile.weekdaySchedules
        self.protectedBlocks = profile.protectedBlocks
        self.bufferMinutes = profile.bufferMinutes
        self.minimumSlotMinutes = profile.minimumSlotMinutes
    }
}

public struct SchedulableTask: Sendable, Identifiable {
    public let id: String               // reminderExternalID
    public let title: String
    public let listID: String
    public let listTitle: String
    public let dueDate: Date?
    public let estimatedMinutes: Int
    public let alreadyScheduledMinutes: Int
    public let isSplittable: Bool
    public let minChunkMinutes: Int
    public let preferredChunkMinutes: Int
    public let priorityScore: Int
    public let energy: EnergyLevel
    public let preferredTime: TimeOfDayPreference
    public let tags: [String]
    public let domain: ListScheduleDomain

    public init(
        id: String,
        title: String,
        listID: String,
        listTitle: String,
        dueDate: Date?,
        estimatedMinutes: Int,
        alreadyScheduledMinutes: Int,
        isSplittable: Bool,
        minChunkMinutes: Int,
        preferredChunkMinutes: Int,
        priorityScore: Int,
        energy: EnergyLevel,
        preferredTime: TimeOfDayPreference,
        tags: [String],
        domain: ListScheduleDomain = .anytime
    ) {
        self.id = id
        self.title = title
        self.listID = listID
        self.listTitle = listTitle
        self.dueDate = dueDate
        self.estimatedMinutes = estimatedMinutes
        self.alreadyScheduledMinutes = alreadyScheduledMinutes
        self.isSplittable = isSplittable
        self.minChunkMinutes = minChunkMinutes
        self.preferredChunkMinutes = preferredChunkMinutes
        self.priorityScore = priorityScore
        self.energy = energy
        self.preferredTime = preferredTime
        self.tags = tags
        self.domain = domain
    }

    public var remainingMinutes: Int {
        max(0, estimatedMinutes - alreadyScheduledMinutes)
    }
}

public struct SchedulableHabit: Sendable, Identifiable {
    public let id: UUID
    public let title: String
    public let durationMinutes: Int
    public let targetCountPerWeek: Int
    public let alreadyCountThisWeek: Int
    public let scheduledDayStartsThisWeek: Set<Date>
    public let preferredTime: TimeOfDayPreference
    public let energy: EnergyLevel
    public let categoryTag: String

    public init(
        id: UUID,
        title: String,
        durationMinutes: Int,
        targetCountPerWeek: Int,
        alreadyCountThisWeek: Int,
        scheduledDayStartsThisWeek: Set<Date>,
        preferredTime: TimeOfDayPreference,
        energy: EnergyLevel,
        categoryTag: String
    ) {
        self.id = id
        self.title = title
        self.durationMinutes = durationMinutes
        self.targetCountPerWeek = targetCountPerWeek
        self.alreadyCountThisWeek = alreadyCountThisWeek
        self.scheduledDayStartsThisWeek = scheduledDayStartsThisWeek
        self.preferredTime = preferredTime
        self.energy = energy
        self.categoryTag = categoryTag
    }

    public var remainingSessionsThisWeek: Int {
        max(0, targetCountPerWeek - alreadyCountThisWeek)
    }
}

public struct ScheduleProposal: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case task(reminderExternalID: String)
        case habit(habitID: UUID)
    }

    public let id: UUID
    public let kind: Kind
    public let title: String
    public let listTitle: String
    public let energy: EnergyLevel
    public var startDate: Date
    public var endDate: Date
    public var chunkIndex: Int
    public var totalChunks: Int
    public let score: Double
    public let reason: String

    public init(
        id: UUID = UUID(),
        kind: Kind,
        title: String,
        listTitle: String,
        energy: EnergyLevel,
        startDate: Date,
        endDate: Date,
        chunkIndex: Int = 1,
        totalChunks: Int = 1,
        score: Double,
        reason: String
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.listTitle = listTitle
        self.energy = energy
        self.startDate = startDate
        self.endDate = endDate
        self.chunkIndex = chunkIndex
        self.totalChunks = totalChunks
        self.score = score
        self.reason = reason
    }

    public var durationMinutes: Int {
        max(0, Int(endDate.timeIntervalSince(startDate) / 60))
    }
}

public struct SchedulingEngine: Sendable {
    public let calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    // MARK: - 1. Consolidated Free Slot Discovery

    /// Consolidates all busy calendar events across multiple calendars, applies buffers and protected routines,
    /// and returns clean free time slots within `range`.
    public func computeFreeSlots(
        in range: DateInterval,
        busyEvents: [CalendarEventSnapshot],
        additionalBusy: [TimeIntervalSlot] = [],
        config: ScheduleConfig,
        allowedTags: Set<String> = [],
        domain: ListScheduleDomain = .anytime,
        minDurationMinutes: Int? = nil
    ) -> [TimeIntervalSlot] {
        guard range.end > range.start else { return [] }
        let minDur = minDurationMinutes ?? config.minimumSlotMinutes
        let normalizedAllowed = Set(allowedTags.map { $0.lowercased() })

        // Merge raw busy intervals (events + buffer + additionalBusy)
        var rawBusy: [TimeIntervalSlot] = []
        let bufferSec = TimeInterval(max(0, config.bufferMinutes) * 60)

        for event in busyEvents where !event.isAllDay && event.endDate > event.startDate {
            let bufferedStart = event.startDate.addingTimeInterval(-bufferSec)
            let bufferedEnd = event.endDate.addingTimeInterval(bufferSec)
            if bufferedEnd > range.start && bufferedStart < range.end {
                rawBusy.append(TimeIntervalSlot(start: bufferedStart, end: bufferedEnd))
            }
        }

        for extra in additionalBusy where extra.end > extra.start {
            // Apply half-buffer (or 5 min breathing room) around newly proposed Timeous blocks
            let gap = TimeInterval(min(5, config.bufferMinutes) * 60)
            rawBusy.append(TimeIntervalSlot(
                start: extra.start.addingTimeInterval(-gap),
                end: extra.end.addingTimeInterval(gap)
            ))
        }

        // Enumerate calendar days intersecting range
        var dayStart = calendar.startOfDay(for: range.start)
        var availableWindows: [TimeIntervalSlot] = []

        while dayStart < range.end {
            let weekday = calendar.component(.weekday, from: dayStart)
            let dayRule = config.weekdaySchedules.first(where: { $0.weekday == weekday })
                ?? WeekdaySchedule(weekday: weekday, isWorkday: (2...6).contains(weekday), startMinutes: 9 * 60, endMinutes: 18 * 60)

            // Determine base windows for this day according to task domain
            let dayWindows = baseWindowsForDay(
                dayStart: dayStart,
                dayRule: dayRule,
                config: config,
                domain: domain
            )

            // Add protected blocks for this day unless the task/habit explicitly matches the protected category tag
            for block in config.protectedBlocks where block.isEnabled && block.weekdays.contains(weekday) {
                let tag = block.allowedCategoryTag.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                if !tag.isEmpty && normalizedAllowed.contains(tag) {
                    continue
                }
                if let bStart = calendar.date(byAdding: .minute, value: block.startMinutes, to: dayStart),
                   let bEnd = calendar.date(byAdding: .minute, value: block.endMinutes, to: dayStart),
                   bEnd > bStart {
                    rawBusy.append(TimeIntervalSlot(start: bStart, end: bEnd))
                }
            }

            for window in dayWindows {
                let clippedStart = max(window.start, range.start)
                let clippedEnd = min(window.end, range.end)
                if clippedEnd > clippedStart {
                    availableWindows.append(TimeIntervalSlot(start: clippedStart, end: clippedEnd))
                }
            }

            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) else { break }
            dayStart = nextDay
        }

        let mergedBusy = mergeIntervals(rawBusy)

        // Subtract mergedBusy from availableWindows
        var freeSlots: [TimeIntervalSlot] = []
        for window in availableWindows {
            var cursor = roundUpToFiveMinutes(window.start)
            for busy in mergedBusy {
                if busy.end <= cursor { continue }
                if busy.start >= window.end { break }
                if busy.start > cursor {
                    let slot = TimeIntervalSlot(start: cursor, end: min(busy.start, window.end))
                    if slot.durationMinutes >= minDur {
                        freeSlots.append(slot)
                    }
                }
                cursor = max(cursor, roundUpToFiveMinutes(busy.end))
                if cursor >= window.end { break }
            }
            if cursor < window.end {
                let slot = TimeIntervalSlot(start: cursor, end: window.end)
                if slot.durationMinutes >= minDur {
                    freeSlots.append(slot)
                }
            }
        }

        return freeSlots
    }

    /// Computes the live uninterrupted free gap starting right now (used by the Proactive Nudge monitor).
    public func currentFreeGap(
        now: Date,
        busyEvents: [CalendarEventSnapshot],
        config: ScheduleConfig
    ) -> TimeIntervalSlot? {
        let dayStart = calendar.startOfDay(for: now)
        guard let sleepEnd = calendar.date(byAdding: .minute, value: config.sleepMinutes, to: dayStart),
              let wakeStart = calendar.date(byAdding: .minute, value: config.wakeMinutes, to: dayStart) else {
            return nil
        }

        // Outside awake window -> never nudge
        guard now >= wakeStart && now < sleepEnd else { return nil }

        // Check if currently inside an active non-all-day event
        let activeEvent = busyEvents.first { !$0.isAllDay && $0.startDate <= now && $0.endDate > now }
        if activeEvent != nil { return nil }

        // Find next event start today (respecting buffer)
        let bufferSec = TimeInterval(max(0, config.bufferMinutes) * 60)
        let nextEventStart = busyEvents
            .filter { !$0.isAllDay && $0.startDate > now }
            .map { $0.startDate.addingTimeInterval(-bufferSec) }
            .min()

        let gapEnd = min(sleepEnd, nextEventStart ?? sleepEnd)
        let slot = TimeIntervalSlot(start: now, end: gapEnd)
        return slot.durationMinutes >= config.minimumSlotMinutes ? slot : nil
    }

    // MARK: - 2. Ahead-of-Time Smart Planner & Multi-Slot Splitting

    public func proposeSchedule(
        tasks: [SchedulableTask],
        habits: [SchedulableHabit],
        busyEvents: [CalendarEventSnapshot],
        horizon: DateInterval,
        config: ScheduleConfig,
        learner: AdaptivePreferenceModel = .empty,
        now: Date = Date()
    ) -> [ScheduleProposal] {
        var proposals: [ScheduleProposal] = []
        var reservedBlocks: [TimeIntervalSlot] = []

        let effectiveHorizon = DateInterval(
            start: max(horizon.start, roundUpToFiveMinutes(now)),
            end: horizon.end
        )
        guard effectiveHorizon.end > effectiveHorizon.start else { return [] }

        // Sort tasks: overdue / imminent deadlines first, then highest priority, then deeper tasks
        let orderedTasks = tasks
            .filter { $0.remainingMinutes >= min(15, config.minimumSlotMinutes) }
            .sorted { lhs, rhs in
                let lUrg = taskOrderingScore(lhs, now: now)
                let rUrg = taskOrderingScore(rhs, now: now)
                if abs(lUrg - rUrg) > 0.01 { return lUrg > rUrg }
                return lhs.title < rhs.title
            }

        for task in orderedTasks {
            let taskProposals = allocateTask(
                task,
                horizon: effectiveHorizon,
                busyEvents: busyEvents,
                reservedBlocks: &reservedBlocks,
                config: config,
                learner: learner,
                now: now
            )
            proposals.append(contentsOf: taskProposals)
        }

        // Schedule recurring Habits into remaining gaps
        for habit in habits where habit.remainingSessionsThisWeek > 0 {
            let habitProposals = allocateHabit(
                habit,
                horizon: effectiveHorizon,
                busyEvents: busyEvents,
                reservedBlocks: &reservedBlocks,
                config: config,
                learner: learner,
                now: now
            )
            proposals.append(contentsOf: habitProposals)
        }

        return proposals.sorted { $0.startDate < $1.startDate }
    }

    // MARK: - 3. Proactive "Free Slot Now" Ranked Suggestions

    public func proposeImmediateTasks(
        now: Date,
        freeGap: TimeIntervalSlot,
        tasks: [SchedulableTask],
        habits: [SchedulableHabit],
        config: ScheduleConfig,
        learner: AdaptivePreferenceModel = .empty,
        limit: Int = 4
    ) -> [ScheduleProposal] {
        let gapMinutes = freeGap.durationMinutes
        guard gapMinutes >= config.minimumSlotMinutes else { return [] }

        let start = roundUpToFiveMinutes(now)
        let availableFromStart = max(0, Int(freeGap.end.timeIntervalSince(start) / 60))
        guard availableFromStart >= config.minimumSlotMinutes else { return [] }

        var candidates: [ScheduleProposal] = []

        for task in tasks where task.remainingMinutes > 0 {
            let duration: Int
            let totalChunksEstimate: Int
            if task.remainingMinutes <= availableFromStart {
                duration = max(15, task.remainingMinutes)
                totalChunksEstimate = 1
            } else if task.isSplittable && availableFromStart >= task.minChunkMinutes {
                duration = min(availableFromStart, max(task.minChunkMinutes, task.preferredChunkMinutes))
                totalChunksEstimate = Int(ceil(Double(task.remainingMinutes) / Double(max(15, duration))))
            } else {
                continue
            }

            let end = start.addingTimeInterval(TimeInterval(duration * 60))
            let (score, reason) = scoreTaskSlot(
                task: task,
                start: start,
                durationMinutes: duration,
                config: config,
                learner: learner,
                now: now
            )

            candidates.append(ScheduleProposal(
                kind: .task(reminderExternalID: task.id),
                title: task.title,
                listTitle: task.listTitle,
                energy: task.energy,
                startDate: start,
                endDate: end,
                chunkIndex: 1,
                totalChunks: totalChunksEstimate,
                score: score,
                reason: reason
            ))
        }

        let todayStart = calendar.startOfDay(for: now)
        for habit in habits where habit.remainingSessionsThisWeek > 0 && !habit.scheduledDayStartsThisWeek.contains(todayStart) {
            guard habit.durationMinutes <= availableFromStart else { continue }
            let end = start.addingTimeInterval(TimeInterval(habit.durationMinutes * 60))
            let (score, reason) = scoreHabitSlot(
                habit: habit,
                start: start,
                config: config,
                learner: learner
            )
            candidates.append(ScheduleProposal(
                kind: .habit(habitID: habit.id),
                title: habit.title,
                listTitle: "Habits",
                energy: habit.energy,
                startDate: start,
                endDate: end,
                chunkIndex: 1,
                totalChunks: 1,
                score: score,
                reason: reason
            ))
        }

        return Array(candidates.sorted { $0.score > $1.score }.prefix(limit))
    }

    // MARK: - Internal Task & Habit Allocation

    private func allocateTask(
        _ task: SchedulableTask,
        horizon: DateInterval,
        busyEvents: [CalendarEventSnapshot],
        reservedBlocks: inout [TimeIntervalSlot],
        config: ScheduleConfig,
        learner: AdaptivePreferenceModel,
        now: Date
    ) -> [ScheduleProposal] {
        let totalNeeded = task.remainingMinutes
        let allowedTags = Set(task.tags)

        // Respect hard deadline if inside horizon (fallback to full horizon if already past due)
        let preferredEnd: Date
        if let due = task.dueDate, due > horizon.start, due < horizon.end {
            preferredEnd = due
        } else {
            preferredEnd = horizon.end
        }
        let searchRange = DateInterval(start: horizon.start, end: preferredEnd)

        let minChunk = task.isSplittable
            ? max(15, min(task.minChunkMinutes, totalNeeded))
            : totalNeeded
        let targetChunk = task.isSplittable
            ? max(minChunk, min(task.preferredChunkMinutes, totalNeeded))
            : totalNeeded

        var remaining = totalNeeded
        var chosen: [ScheduleProposal] = []
        var usedDays: Set<Date> = []

        // First try searching before deadline; if still remaining and deadline was tight, spill into full horizon
        let rangesToTry: [DateInterval] = preferredEnd < horizon.end
            ? [searchRange, DateInterval(start: preferredEnd, end: horizon.end)]
            : [searchRange]

        for activeRange in rangesToTry {
            guard remaining >= minChunk else { break }
            var safetyCounter = 0

            while remaining >= minChunk && safetyCounter < 12 {
                safetyCounter += 1
                let freeSlots = computeFreeSlots(
                    in: activeRange,
                    busyEvents: busyEvents,
                    additionalBusy: reservedBlocks,
                    config: config,
                    allowedTags: allowedTags,
                    domain: task.domain,
                    minDurationMinutes: minChunk
                )
                guard !freeSlots.isEmpty else { break }

                // Determine ideal chunk size for this iteration
                let desiredLen: Int
                if !task.isSplittable || remaining <= targetChunk {
                    desiredLen = remaining
                } else {
                    // Avoid leaving a tiny unusable sliver smaller than minChunk
                    let leftover = remaining - targetChunk
                    if leftover > 0 && leftover < minChunk {
                        desiredLen = max(minChunk, remaining / 2)
                    } else {
                        desiredLen = targetChunk
                    }
                }

                // Evaluate candidate placements across free slots (prefer unfragmented gaps >= desiredLen when available)
                let fullGaps = freeSlots.filter { $0.durationMinutes >= desiredLen }
                let gapsToEvaluate = fullGaps.isEmpty ? freeSlots : fullGaps
                var bestPlacement: (start: Date, duration: Int, score: Double, reason: String)?

                for gap in gapsToEvaluate {
                    let candidateDuration: Int
                    if gap.durationMinutes >= desiredLen {
                        candidateDuration = desiredLen
                    } else if task.isSplittable && gap.durationMinutes >= minChunk {
                        candidateDuration = (gap.durationMinutes / 5) * 5
                    } else {
                        continue
                    }

                    // Sample up to 3 start offsets within large gaps (start, mid, aligned to preferred hour)
                    let candidateStarts = sampleStartTimes(in: gap, durationMinutes: candidateDuration, preferred: task.preferredTime)
                    for candStart in candidateStarts {
                        var (score, reason) = scoreTaskSlot(
                            task: task,
                            start: candStart,
                            durationMinutes: candidateDuration,
                            config: config,
                            learner: learner,
                            now: now
                        )
                        // Strongly prefer unfragmented chunks matching desiredLen over partial slivers
                        if candidateDuration == desiredLen {
                            score += 18.0
                        } else {
                            let fillRatio = Double(candidateDuration) / Double(max(1, desiredLen))
                            score -= (1.0 - fillRatio) * 35.0
                        }
                        // Gentle spacing bonus when splitting across days if deadline allows
                        let dayKey = calendar.startOfDay(for: candStart)
                        if usedDays.contains(dayKey) && totalNeeded > targetChunk {
                            score -= 4.0
                        }

                        if bestPlacement == nil || score > bestPlacement!.score {
                            bestPlacement = (candStart, candidateDuration, score, reason)
                        }
                    }
                }

                guard let picked = bestPlacement else { break }

                let blockEnd = picked.start.addingTimeInterval(TimeInterval(picked.duration * 60))
                reservedBlocks.append(TimeIntervalSlot(start: picked.start, end: blockEnd))
                usedDays.insert(calendar.startOfDay(for: picked.start))

                chosen.append(ScheduleProposal(
                    kind: .task(reminderExternalID: task.id),
                    title: task.title,
                    listTitle: task.listTitle,
                    energy: task.energy,
                    startDate: picked.start,
                    endDate: blockEnd,
                    chunkIndex: 1,
                    totalChunks: 1,
                    score: picked.score,
                    reason: picked.reason
                ))

                remaining -= picked.duration
                if !task.isSplittable { break }
            }
        }

        // Order chunks chronologically and stamp chunkIndex / totalChunks
        chosen.sort { $0.startDate < $1.startDate }
        let total = chosen.count
        for idx in chosen.indices {
            chosen[idx].chunkIndex = idx + 1
            chosen[idx].totalChunks = total
        }
        return chosen
    }

    private func allocateHabit(
        _ habit: SchedulableHabit,
        horizon: DateInterval,
        busyEvents: [CalendarEventSnapshot],
        reservedBlocks: inout [TimeIntervalSlot],
        config: ScheduleConfig,
        learner: AdaptivePreferenceModel,
        now: Date
    ) -> [ScheduleProposal] {
        var placed: [ScheduleProposal] = []
        var usedDays = habit.scheduledDayStartsThisWeek
        let allowedTags: Set<String> = habit.categoryTag.isEmpty ? [] : [habit.categoryTag.lowercased()]

        for _ in 0..<habit.remainingSessionsThisWeek {
            let freeSlots = computeFreeSlots(
                in: horizon,
                busyEvents: busyEvents,
                additionalBusy: reservedBlocks,
                config: config,
                allowedTags: allowedTags,
                domain: .anytime,
                minDurationMinutes: habit.durationMinutes
            )

            var best: (start: Date, score: Double, reason: String)?
            for gap in freeSlots {
                let dayKey = calendar.startOfDay(for: gap.start)
                if usedDays.contains(dayKey) { continue }

                let starts = sampleStartTimes(in: gap, durationMinutes: habit.durationMinutes, preferred: habit.preferredTime)
                for candStart in starts {
                    let (score, reason) = scoreHabitSlot(
                        habit: habit,
                        start: candStart,
                        config: config,
                        learner: learner
                    )
                    if best == nil || score > best!.score {
                        best = (candStart, score, reason)
                    }
                }
            }

            guard let picked = best else { break }
            let end = picked.start.addingTimeInterval(TimeInterval(habit.durationMinutes * 60))
            reservedBlocks.append(TimeIntervalSlot(start: picked.start, end: end))
            usedDays.insert(calendar.startOfDay(for: picked.start))

            placed.append(ScheduleProposal(
                kind: .habit(habitID: habit.id),
                title: habit.title,
                listTitle: "Habits",
                energy: habit.energy,
                startDate: picked.start,
                endDate: end,
                chunkIndex: 1,
                totalChunks: 1,
                score: picked.score,
                reason: picked.reason
            ))
        }

        return placed
    }

    // MARK: - Scoring & Helpers

    private func taskOrderingScore(_ task: SchedulableTask, now: Date) -> Double {
        var score = Double(task.priorityScore)
        if let due = task.dueDate {
            let hoursLeft = due.timeIntervalSince(now) / 3600.0
            if hoursLeft <= 0 {
                score += 80.0
            } else if hoursLeft <= 24 {
                score += 55.0
            } else if hoursLeft <= 72 {
                score += 30.0
            } else if hoursLeft <= 168 {
                score += 12.0
            }
        }
        return score
    }

    private func scoreTaskSlot(
        task: SchedulableTask,
        start: Date,
        durationMinutes: Int,
        config: ScheduleConfig,
        learner: AdaptivePreferenceModel,
        now: Date
    ) -> (Double, String) {
        let hour = calendar.component(.hour, from: start)
        let weekday = calendar.component(.weekday, from: start)
        let isWeekend = (weekday == 1 || weekday == 7)

        var score = Double(task.priorityScore) * 0.6
        var reasons: [String] = []

        // 1. Chronotype / energy alignment
        let chronoBonus = config.chronotype.alignmentScore(hour: hour, energy: task.energy)
        score += chronoBonus
        if chronoBonus >= 14 {
            reasons.append("matches your \(config.chronotype.displayName.lowercased()) peak")
        }

        // 2. Task preferred time-of-day
        if task.preferredTime != .anytime {
            if task.preferredTime.preferredHours.contains(hour) {
                score += 14.0
                reasons.append("fits \(task.preferredTime.displayName.lowercased()) window")
            } else {
                score -= 6.0
            }
        }

        // 3. Deadline urgency & timeliness (prefer earlier slots for urgent tasks)
        let hoursFromNow = max(0.0, start.timeIntervalSince(now) / 3600.0)
        if let due = task.dueDate {
            let hoursUntilDue = due.timeIntervalSince(now) / 3600.0
            if hoursUntilDue <= 24 {
                score += 35.0 - min(20.0, hoursFromNow * 0.8)
                reasons.append(hoursUntilDue <= 0 ? "overdue" : "due within 24h")
            } else if hoursUntilDue <= 72 {
                score += 20.0 - min(12.0, hoursFromNow * 0.2)
                reasons.append("due soon")
            } else {
                score += max(0.0, 10.0 - hoursFromNow * 0.08)
            }
        } else {
            // Mild preference for tackling things sooner rather than deferring endlessly
            score += max(0.0, 8.0 - hoursFromNow * 0.06)
        }

        // 4. Adaptive learner preference
        let learned = learner.bonus(
            hourOfDay: hour,
            isWeekend: isWeekend,
            energy: task.energy,
            listTitle: task.listTitle
        )
        score += learned
        if learned >= 4.0 {
            reasons.append("learned from past completions")
        }

        let summary = reasons.isEmpty
            ? "Best open \(formatDuration(durationMinutes)) gap"
            : reasons.prefix(2).joined(separator: " • ").capitalizedFirst
        return (score, summary)
    }

    private func scoreHabitSlot(
        habit: SchedulableHabit,
        start: Date,
        config: ScheduleConfig,
        learner: AdaptivePreferenceModel
    ) -> (Double, String) {
        let hour = calendar.component(.hour, from: start)
        let weekday = calendar.component(.weekday, from: start)
        let isWeekend = (weekday == 1 || weekday == 7)

        var score = 45.0
        var reasons: [String] = []

        if habit.preferredTime.preferredHours.contains(hour) {
            score += 22.0
            reasons.append("preferred \(habit.preferredTime.displayName.lowercased()) routine")
        }

        // Check if inside a matching protected block (e.g., Sports block for sports habit!)
        let minutesOfDay = hour * 60 + calendar.component(.minute, from: start)
        let habitTag = habit.categoryTag.lowercased()
        if !habitTag.isEmpty,
           config.protectedBlocks.contains(where: {
               $0.isEnabled &&
               $0.weekdays.contains(weekday) &&
               $0.allowedCategoryTag.lowercased() == habitTag &&
               minutesOfDay >= $0.startMinutes &&
               minutesOfDay < $0.endMinutes
           }) {
            score += 25.0
            reasons.append("uses your dedicated \(habitTag) window")
        }

        score += learner.bonus(hourOfDay: hour, isWeekend: isWeekend, energy: habit.energy, listTitle: "Habits")
        let summary = reasons.isEmpty ? "Keeps weekly habit on track" : reasons.joined(separator: " • ").capitalizedFirst
        return (score, summary)
    }

    private func baseWindowsForDay(
        dayStart: Date,
        dayRule: WeekdaySchedule,
        config: ScheduleConfig,
        domain: ListScheduleDomain
    ) -> [TimeIntervalSlot] {
        guard let wake = calendar.date(byAdding: .minute, value: config.wakeMinutes, to: dayStart),
              let sleep = calendar.date(byAdding: .minute, value: config.sleepMinutes, to: dayStart),
              sleep > wake else {
            return []
        }

        switch domain {
        case .anytime:
            return [TimeIntervalSlot(start: wake, end: sleep)]

        case .work:
            guard dayRule.isWorkday,
                  let wStart = calendar.date(byAdding: .minute, value: dayRule.startMinutes, to: dayStart),
                  let wEnd = calendar.date(byAdding: .minute, value: dayRule.endMinutes, to: dayStart),
                  wEnd > wStart else {
                return []
            }
            return [TimeIntervalSlot(start: max(wake, wStart), end: min(sleep, wEnd))]

        case .personal:
            if !dayRule.isWorkday {
                return [TimeIntervalSlot(start: wake, end: sleep)]
            }
            var windows: [TimeIntervalSlot] = []
            if let wStart = calendar.date(byAdding: .minute, value: dayRule.startMinutes, to: dayStart), wStart > wake {
                windows.append(TimeIntervalSlot(start: wake, end: wStart))
            }
            if let wEnd = calendar.date(byAdding: .minute, value: dayRule.endMinutes, to: dayStart), sleep > wEnd {
                windows.append(TimeIntervalSlot(start: wEnd, end: sleep))
            }
            return windows
        }
    }

    private func sampleStartTimes(
        in gap: TimeIntervalSlot,
        durationMinutes: Int,
        preferred: TimeOfDayPreference
    ) -> [Date] {
        let durSec = TimeInterval(durationMinutes * 60)
        guard gap.end.timeIntervalSince(gap.start) >= durSec else { return [] }

        var starts: [Date] = [gap.start]
        let latestStart = gap.end.addingTimeInterval(-durSec)

        // If the gap spans a preferred hour, add a start aligned to that preferred hour
        if preferred != .anytime {
            let dayStart = calendar.startOfDay(for: gap.start)
            if let prefDate = calendar.date(byAdding: .hour, value: preferred.preferredHours.lowerBound, to: dayStart),
               prefDate > gap.start && prefDate <= latestStart {
                starts.append(roundUpToFiveMinutes(prefDate))
            }
        }

        // Also sample top-of-hour or midpoint for long gaps
        if latestStart.timeIntervalSince(gap.start) >= 3600 {
            let mid = roundUpToFiveMinutes(gap.start.addingTimeInterval(latestStart.timeIntervalSince(gap.start) / 2))
            if mid > gap.start && mid <= latestStart {
                starts.append(mid)
            }
        }

        return Array(Set(starts)).sorted()
    }

    private func mergeIntervals(_ intervals: [TimeIntervalSlot]) -> [TimeIntervalSlot] {
        let sorted = intervals.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        var merged: [TimeIntervalSlot] = []
        for item in sorted {
            if let last = merged.last, item.start <= last.end {
                merged[merged.count - 1] = TimeIntervalSlot(start: last.start, end: max(last.end, item.end))
            } else {
                merged.append(item)
            }
        }
        return merged
    }

    private func roundUpToFiveMinutes(_ date: Date) -> Date {
        let seconds = date.timeIntervalSinceReferenceDate
        let step: TimeInterval = 300
        let rounded = ceil(seconds / step) * step
        return Date(timeIntervalSinceReferenceDate: rounded)
    }
}

private extension String {
    var capitalizedFirst: String {
        guard let first else { return self }
        return String(first).uppercased() + dropFirst()
    }
}
