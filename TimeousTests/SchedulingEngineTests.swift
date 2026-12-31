import Foundation
import XCTest
@testable import Timeous

final class SchedulingEngineTests: XCTestCase {
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar = cal
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let comps = DateComponents(timeZone: calendar.timeZone, year: year, month: month, day: day, hour: hour, minute: minute)
        return calendar.date(from: comps)!
    }

    func testConsolidatedFreeSlotsSubtractOverlappingCalendarsAndProtectedLunch() {
        let engine = SchedulingEngine(calendar: calendar)
        // Monday Jan 5, 2026 (weekday = 2)
        let horizon = DateInterval(start: date(2026, 1, 5, 9, 0), end: date(2026, 1, 5, 18, 0))

        let busy: [CalendarEventSnapshot] = [
            CalendarEventSnapshot(
                id: "e1", externalID: "ext1", calendarID: "work", calendarTitle: "Work", calendarColorHex: "#FF0000",
                title: "Standup", startDate: date(2026, 1, 5, 9, 30), endDate: date(2026, 1, 5, 10, 0),
                isAllDay: false, urlString: nil, notes: nil, isTimeousManaged: false
            ),
            CalendarEventSnapshot(
                id: "e2", externalID: "ext2", calendarID: "google", calendarTitle: "Google", calendarColorHex: "#00FF00",
                title: "Overlapping Call", startDate: date(2026, 1, 5, 9, 45), endDate: date(2026, 1, 5, 10, 30),
                isAllDay: false, urlString: nil, notes: nil, isTimeousManaged: false
            ),
            CalendarEventSnapshot(
                id: "e3", externalID: "ext3", calendarID: "icloud", calendarTitle: "Personal", calendarColorHex: "#0000FF",
                title: "All Day Holiday", startDate: date(2026, 1, 5, 0, 0), endDate: date(2026, 1, 6, 0, 0),
                isAllDay: true, urlString: nil, notes: nil, isTimeousManaged: false
            )
        ]

        let config = ScheduleConfig(
            chronotype: .balanced,
            wakeMinutes: 7 * 60,
            sleepMinutes: 22 * 60,
            weekdaySchedules: WeekdaySchedule.defaultWeek,
            protectedBlocks: [
                ProtectedBlock(name: "Lunch", startMinutes: 12 * 60 + 30, endMinutes: 13 * 60 + 30, weekdays: [2], allowedCategoryTag: "lunch", isEnabled: true)
            ],
            bufferMinutes: 10,
            minimumSlotMinutes: 25
        )

        let slots = engine.computeFreeSlots(in: horizon, busyEvents: busy, config: config, domain: .work)

        // Expected gaps:
        // 09:00..09:20 -> 20 min (< 25 min, filtered out)
        // 10:40..12:30 -> 110 min
        // 13:30..18:00 -> 270 min
        XCTAssertEqual(slots.count, 2)
        XCTAssertEqual(slots[0].start, date(2026, 1, 5, 10, 40))
        XCTAssertEqual(slots[0].end, date(2026, 1, 5, 12, 30))
        XCTAssertEqual(slots[1].start, date(2026, 1, 5, 13, 30))
        XCTAssertEqual(slots[1].end, date(2026, 1, 5, 18, 0))
    }

    func testMultiSlotSplittingSubdividesLongTaskAcrossAvailableGaps() {
        let engine = SchedulingEngine(calendar: calendar)
        // Monday Jan 5, 2026 09:00 - 18:00 with meetings breaking day into chunks
        let now = date(2026, 1, 5, 8, 50)
        let horizon = DateInterval(start: date(2026, 1, 5, 9, 0), end: date(2026, 1, 5, 18, 0))

        let busy = [
            CalendarEventSnapshot(
                id: "m1", externalID: "m1", calendarID: "work", calendarTitle: "Work", calendarColorHex: "#111111",
                title: "Sync 1", startDate: date(2026, 1, 5, 10, 30), endDate: date(2026, 1, 5, 11, 30),
                isAllDay: false, urlString: nil, notes: nil, isTimeousManaged: false
            ),
            CalendarEventSnapshot(
                id: "m2", externalID: "m2", calendarID: "work", calendarTitle: "Work", calendarColorHex: "#111111",
                title: "Sync 2", startDate: date(2026, 1, 5, 15, 0), endDate: date(2026, 1, 5, 16, 0),
                isAllDay: false, urlString: nil, notes: nil, isTimeousManaged: false
            )
        ]

        let longTask = SchedulableTask(
            id: "rem-grant",
            title: "Write Grant Proposal",
            listID: "list-work",
            listTitle: "Work",
            dueDate: date(2026, 1, 5, 18, 0),
            estimatedMinutes: 180,
            alreadyScheduledMinutes: 0,
            isSplittable: true,
            minChunkMinutes: 30,
            preferredChunkMinutes: 60,
            priorityScore: 90,
            energy: .deepFocus,
            preferredTime: .morning,
            tags: ["writing"],
            domain: .work
        )

        let config = ScheduleConfig(
            chronotype: .earlyBird,
            protectedBlocks: [
                ProtectedBlock(name: "Lunch", startMinutes: 12 * 60 + 30, endMinutes: 13 * 60 + 30, weekdays: [2], allowedCategoryTag: "lunch", isEnabled: true)
            ],
            bufferMinutes: 0,
            minimumSlotMinutes: 25
        )

        let proposals = engine.proposeSchedule(
            tasks: [longTask],
            habits: [],
            busyEvents: busy,
            horizon: horizon,
            config: config,
            now: now
        )

        // Should split 180 min into 3 chunks of 60 min each
        XCTAssertEqual(proposals.count, 3)
        XCTAssertEqual(proposals.reduce(0) { $0 + $1.durationMinutes }, 180)
        XCTAssertEqual(proposals.map(\.chunkIndex), [1, 2, 3])
        XCTAssertTrue(proposals.allSatisfy { $0.totalChunks == 3 })
    }

    func testHabitCanUseMatchingProtectedSportsWindow() {
        let engine = SchedulingEngine(calendar: calendar)
        // Monday Jan 5, 2026: packed workday 09:00-18:00, protected Sports window 18:00-19:15
        let now = date(2026, 1, 5, 8, 0)
        let horizon = DateInterval(start: date(2026, 1, 5, 9, 0), end: date(2026, 1, 5, 19, 30))

        let busy = [
            CalendarEventSnapshot(
                id: "allwork", externalID: "aw", calendarID: "work", calendarTitle: "Work", calendarColorHex: "#111111",
                title: "Workshop", startDate: date(2026, 1, 5, 9, 0), endDate: date(2026, 1, 5, 18, 0),
                isAllDay: false, urlString: nil, notes: nil, isTimeousManaged: false
            )
        ]

        let sportsHabit = SchedulableHabit(
            id: UUID(),
            title: "Evening Run",
            durationMinutes: 45,
            targetCountPerWeek: 3,
            alreadyCountThisWeek: 0,
            scheduledDayStartsThisWeek: [],
            preferredTime: .evening,
            energy: .errand,
            categoryTag: "sports"
        )

        let config = ScheduleConfig(
            wakeMinutes: 7 * 60,
            sleepMinutes: 20 * 60,
            protectedBlocks: [
                ProtectedBlock(name: "Sports", startMinutes: 18 * 60, endMinutes: 19 * 60 + 15, weekdays: [2], allowedCategoryTag: "sports", isEnabled: true)
            ],
            bufferMinutes: 0,
            minimumSlotMinutes: 25
        )

        let proposals = engine.proposeSchedule(
            tasks: [],
            habits: [sportsHabit],
            busyEvents: busy,
            horizon: horizon,
            config: config,
            now: now
        )

        XCTAssertEqual(proposals.count, 1)
        XCTAssertEqual(proposals[0].startDate, date(2026, 1, 5, 18, 0))
        XCTAssertEqual(proposals[0].durationMinutes, 45)
    }

    func testProactiveImmediateTaskSuggestionFitsLiveGap() {
        let engine = SchedulingEngine(calendar: calendar)
        let now = date(2026, 1, 5, 10, 0)
        let busy = [
            CalendarEventSnapshot(
                id: "next", externalID: "n1", calendarID: "work", calendarTitle: "Work", calendarColorHex: "#111111",
                title: "11am Meeting", startDate: date(2026, 1, 5, 11, 0), endDate: date(2026, 1, 5, 12, 0),
                isAllDay: false, urlString: nil, notes: nil, isTimeousManaged: false
            )
        ]
        let config = ScheduleConfig(bufferMinutes: 10, minimumSlotMinutes: 25)
        let gap = engine.currentFreeGap(now: now, busyEvents: busy, config: config)
        XCTAssertNotNil(gap)
        XCTAssertEqual(gap?.durationMinutes, 50)

        let urgentTask = SchedulableTask(
            id: "r1", title: "Review PR", listID: "l1", listTitle: "Work",
            dueDate: date(2026, 1, 5, 13, 0), estimatedMinutes: 40, alreadyScheduledMinutes: 0,
            isSplittable: false, minChunkMinutes: 40, preferredChunkMinutes: 40,
            priorityScore: 88, energy: .deepFocus, preferredTime: .morning, tags: []
        )
        let nonSplittableLongTask = SchedulableTask(
            id: "r2", title: "2h Lab Setup", listID: "l1", listTitle: "Work",
            dueDate: nil, estimatedMinutes: 120, alreadyScheduledMinutes: 0,
            isSplittable: false, minChunkMinutes: 120, preferredChunkMinutes: 120,
            priorityScore: 99, energy: .medium, preferredTime: .anytime, tags: []
        )

        let suggestions = engine.proposeImmediateTasks(
            now: now,
            freeGap: gap!,
            tasks: [urgentTask, nonSplittableLongTask],
            habits: [],
            config: config
        )

        XCTAssertEqual(suggestions.count, 1)
        XCTAssertEqual(suggestions[0].title, "Review PR")
    }

    func testThirtyDayHorizonSchedulesTasksAcrossWeeks() {
        let engine = SchedulingEngine(calendar: calendar)
        let now = date(2026, 1, 5, 9, 0)
        let horizon = DateInterval(start: now, end: calendar.date(byAdding: .day, value: 30, to: now)!)
        // Block the entire first week with an all-day work block each weekday so task must schedule in Week 2+
        var busy: [CalendarEventSnapshot] = []
        for dayOffset in 0..<7 {
            let day = calendar.date(byAdding: .day, value: dayOffset, to: now)!
            busy.append(CalendarEventSnapshot(
                id: "b\(dayOffset)", externalID: "b\(dayOffset)", calendarID: "work", calendarTitle: "Work",
                calendarColorHex: "#111111", title: "Conference",
                startDate: calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day)!,
                endDate: calendar.date(bySettingHour: 19, minute: 0, second: 0, of: day)!,
                isAllDay: false, urlString: nil, notes: nil, isTimeousManaged: false
            ))
        }

        let task = SchedulableTask(
            id: "t-30d", title: "Monthly Strategy Review", listID: "l1", listTitle: "Work",
            dueDate: calendar.date(byAdding: .day, value: 20, to: now),
            estimatedMinutes: 90, alreadyScheduledMinutes: 0,
            isSplittable: false, minChunkMinutes: 90, preferredChunkMinutes: 90,
            priorityScore: 80, energy: .deepFocus, preferredTime: .morning, tags: [], domain: .work
        )

        let proposals = engine.proposeSchedule(
            tasks: [task], habits: [], busyEvents: busy, horizon: horizon,
            config: ScheduleConfig(bufferMinutes: 0), now: now
        )

        XCTAssertEqual(proposals.count, 1)
        XCTAssertGreaterThanOrEqual(proposals[0].startDate, calendar.date(byAdding: .day, value: 7, to: now)!)
        XCTAssertLessThanOrEqual(proposals[0].endDate, calendar.date(byAdding: .day, value: 20, to: now)!)
    }

    @MainActor
    func testTaskSortingByDeadlineUrgencyAndDuration() {
        let now = date(2026, 1, 5, 9, 0)
        let rA = ReminderSnapshot(id: "a", externalID: "a", listID: "l1", listTitle: "Work", listColorHex: "#000000", title: "Beta", notes: nil, dueDate: date(2026, 1, 10, 9, 0), applePriority: 0, isCompleted: false, completionDate: nil)
        let rB = ReminderSnapshot(id: "b", externalID: "b", listID: "l2", listTitle: "Admin", listColorHex: "#000000", title: "Alpha", notes: nil, dueDate: date(2026, 1, 6, 9, 0), applePriority: 0, isCompleted: false, completionDate: nil)
        let rC = ReminderSnapshot(id: "c", externalID: "c", listID: "l1", listTitle: "Work", listColorHex: "#000000", title: "Gamma", notes: nil, dueDate: nil, applePriority: 0, isCompleted: false, completionDate: nil)

        let metas: [String: TaskMetadata] = [
            "a": TaskMetadata(reminderExternalID: "a", reminderIdentifier: "a", contentHash: "a", lastKnownTitle: "Beta", lastKnownListID: "l1", lastKnownListTitle: "Work", estimatedMinutes: 120, priorityScore: 95),
            "b": TaskMetadata(reminderExternalID: "b", reminderIdentifier: "b", contentHash: "b", lastKnownTitle: "Alpha", lastKnownListID: "l2", lastKnownListTitle: "Admin", estimatedMinutes: 25, priorityScore: 60),
            "c": TaskMetadata(reminderExternalID: "c", reminderIdentifier: "c", contentHash: "c", lastKnownTitle: "Gamma", lastKnownListID: "l1", lastKnownListTitle: "Work", estimatedMinutes: 60, priorityScore: 40)
        ]

        XCTAssertEqual(AppState.sortReminders([rC, rB, rA], metadataByID: metas, by: .deadline).map(\.externalID), ["b", "a", "c"])
        XCTAssertEqual(AppState.sortReminders([rC, rB, rA], metadataByID: metas, by: .urgency).map(\.externalID), ["a", "b", "c"])
        XCTAssertEqual(AppState.sortReminders([rA, rC, rB], metadataByID: metas, by: .durationAscending).map(\.externalID), ["b", "c", "a"])
        XCTAssertEqual(AppState.sortReminders([rC, rA, rB], metadataByID: metas, by: .title).map(\.externalID), ["b", "a", "c"])
        _ = now
    }
}
