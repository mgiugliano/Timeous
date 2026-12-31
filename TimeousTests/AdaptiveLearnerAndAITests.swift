import Foundation
import XCTest
@testable import Timeous

final class AdaptiveLearnerAndAITests: XCTestCase {
    func testAdaptiveLearnerBoostsCompletedHoursAndPenalizesSnoozedHours() {
        let now = Date()
        let signals: [FeedbackSignal] = [
            FeedbackSignal(timestamp: now.addingTimeInterval(-3600), action: .completed, hourOfDay: 9, isWeekend: false, energy: .deepFocus, listTitle: "Work"),
            FeedbackSignal(timestamp: now.addingTimeInterval(-86_400), action: .completed, hourOfDay: 10, isWeekend: false, energy: .deepFocus, listTitle: "Work"),
            FeedbackSignal(timestamp: now.addingTimeInterval(-3600), action: .declined, hourOfDay: 15, isWeekend: false, energy: .deepFocus, listTitle: "Work"),
            FeedbackSignal(timestamp: now.addingTimeInterval(-7200), action: .snoozed, hourOfDay: 15, isWeekend: false, energy: .deepFocus, listTitle: "Work")
        ]

        let model = AdaptivePreferenceModel(signals: signals, now: now)
        let morningBonus = model.bonus(hourOfDay: 9, isWeekend: false, energy: .deepFocus, listTitle: "Work")
        let afternoonBonus = model.bonus(hourOfDay: 15, isWeekend: false, energy: .deepFocus, listTitle: "Work")

        XCTAssertGreaterThan(morningBonus, 4.0)
        XCTAssertLessThan(afternoonBonus, -3.0)
        XCTAssertFalse(model.learnedInsights().isEmpty)
    }

    func testAIJSONParsingHandlesMarkdownCodeFencesAndMissingTaskFallback() throws {
        let reminders = [
            ReminderSnapshot(
                id: "id-1", externalID: "ext-1", listID: "l1", listTitle: "Work", listColorHex: "#123456",
                title: "Draft Nature paper figures", notes: "Focus on panel B", dueDate: nil,
                applePriority: 1, isCompleted: false, completionDate: nil
            ),
            ReminderSnapshot(
                id: "id-2", externalID: "ext-2", listID: "l2", listTitle: "Personal", listColorHex: "#654321",
                title: "Call dentist 20m", notes: nil, dueDate: nil,
                applePriority: 0, isCompleted: false, completionDate: nil
            )
        ]

        let fencedJSON = """
        Here is your analysis:
        ```json
        {
          "tasks": [
            {
              "id": "ext-1",
              "estimated_minutes": 120,
              "is_splittable": true,
              "min_chunk_minutes": 40,
              "preferred_chunk_minutes": 60,
              "priority_score": 92,
              "energy": "deep_focus",
              "preferred_time": "morning",
              "tags": ["writing", "research"],
              "rationale": "High-priority figure drafting best split into 1h deep-focus sessions."
            }
          ]
        }
        ```
        """

        let parsed = try AITaskAnalyzer.parseAssessments(from: fencedJSON, reminders: reminders)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertTrue(parsed[0].fromAI)
        XCTAssertEqual(parsed[0].estimatedMinutes, 120)
        XCTAssertEqual(parsed[0].energy, .deepFocus)
        XCTAssertEqual(parsed[0].tags, ["research", "writing"])

        // Second reminder wasn't in JSON -> falls back gracefully to local heuristic parsing "20m"
        XCTAssertFalse(parsed[1].fromAI)
        XCTAssertEqual(parsed[1].estimatedMinutes, 20)
        XCTAssertEqual(parsed[1].energy, .shallow)
    }

    func testDeepLinkRoundTripForTaskAndHabit() {
        let slotID = UUID()
        let taskURL = DeepLinkTarget.makeURL(reminderExternalID: "x-apple-reminder://ABC-123", slotID: slotID)
        XCTAssertNotNil(taskURL)
        let parsedTask = DeepLinkTarget.parse(url: taskURL!)
        XCTAssertEqual(parsedTask, DeepLinkTarget(kind: .task(reminderExternalID: "x-apple-reminder://ABC-123"), slotID: slotID))

        let habitID = UUID()
        let habitURL = DeepLinkTarget.makeURL(habitID: habitID, slotID: slotID)
        XCTAssertNotNil(habitURL)
        let parsedHabit = DeepLinkTarget.parse(url: habitURL!)
        XCTAssertEqual(parsedHabit, DeepLinkTarget(kind: .habit(habitID: habitID), slotID: slotID))
    }

    @MainActor
    func testReconciliationAutoDeletesFutureUnstartedBlocksWhenReminderCompletedEarly() {
        let now = Date()
        let pastSlot = ScheduledSlot(
            calendarEventExternalID: "ev-past",
            calendarEventIdentifier: "id-past",
            reminderExternalID: "rem-1",
            title: "Prepare Lecture",
            chunkIndex: 1,
            totalChunks: 2,
            startDate: now.addingTimeInterval(-7200),
            endDate: now.addingTimeInterval(-3600),
            status: .scheduled,
            listTitle: "Work"
        )
        let futureSlot = ScheduledSlot(
            calendarEventExternalID: "ev-future",
            calendarEventIdentifier: "id-future",
            reminderExternalID: "rem-1",
            title: "Prepare Lecture",
            chunkIndex: 2,
            totalChunks: 2,
            startDate: now.addingTimeInterval(3600),
            endDate: now.addingTimeInterval(7200),
            status: .scheduled,
            listTitle: "Work"
        )

        let completedReminder = ReminderSnapshot(
            id: "r-local-1",
            externalID: "rem-1",
            listID: "list-1",
            listTitle: "Work",
            listColorHex: "#257DC7",
            title: "Prepare Lecture",
            notes: nil,
            dueDate: nil,
            applePriority: 0,
            isCompleted: true,
            completionDate: now
        )

        let pastLiveEvent = CalendarEventSnapshot(
            id: "id-past", externalID: "ev-past", calendarID: "timeous", calendarTitle: "Timeous",
            calendarColorHex: "#257DC7", title: "Prepare Lecture (1/2)",
            startDate: pastSlot.startDate, endDate: pastSlot.endDate,
            isAllDay: false, urlString: nil, notes: nil, isTimeousManaged: true
        )

        var deletedEventIDs: [String] = []
        let report = EventKitService.reconcile(
            slots: [pastSlot, futureSlot],
            liveEvents: [pastLiveEvent],
            liveReminders: [completedReminder],
            autoDeleteFutureOnCompletion: true,
            now: now,
            eventExistsInStore: { _ in true },
            deleteEventInStore: { slot in
                if let eid = slot.calendarEventIdentifier {
                    deletedEventIDs.append(eid)
                }
            }
        )

        XCTAssertEqual(report.completedReminderExternalIDs, ["rem-1"])
        XCTAssertEqual(report.autoCleanedFutureEventCount, 1)
        XCTAssertEqual(deletedEventIDs, ["id-future"])
        XCTAssertEqual(futureSlot.status, .completed)
        XCTAssertEqual(pastSlot.status, .scheduled) // Past block preserved for history
    }

    func testHardCalendarWriteGuardBlocksOtherCalendars() {
        XCTAssertNoThrow(try EventKitService.verifyCalendarWriteAllowed(
            eventCalendarID: "cal-timeous",
            eventCalendarTitle: "Timeous",
            allowedTimeousCalendarID: "cal-timeous"
        ))

        XCTAssertThrowsError(try EventKitService.verifyCalendarWriteAllowed(
            eventCalendarID: "cal-work",
            eventCalendarTitle: "Work",
            allowedTimeousCalendarID: "cal-timeous"
        )) { error in
            XCTAssertEqual(error as? EventKitServiceError, .protectedCalendarWriteBlocked(calendarTitle: "Work"))
        }

        XCTAssertThrowsError(try EventKitService.verifyCalendarWriteAllowed(
            eventCalendarID: "cal-timeous",
            eventCalendarTitle: "Timeous",
            allowedTimeousCalendarID: nil
        )) { error in
            XCTAssertEqual(error as? EventKitServiceError, .calendarNotFound)
        }
    }

    func testHexStringIsThreadSafeOffMainThread() async {
        let hex: String = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let color = CGColor(srgbRed: 0.0, green: 0.5, blue: 1.0, alpha: 1.0)
                let result = EventKitService.hexString(from: color)
                continuation.resume(returning: result)
            }
        }
        XCTAssertEqual(hex, "#0080FF")
    }
}
