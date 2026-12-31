import Foundation
import SwiftData

@Model
public final class TaskMetadata {
    @Attribute(.unique) public var reminderExternalID: String
    public var reminderIdentifier: String
    public var contentHash: String
    public var lastKnownTitle: String
    public var lastKnownListID: String
    public var lastKnownListTitle: String

    public var estimatedMinutes: Int
    public var isSplittable: Bool
    public var minChunkMinutes: Int
    public var preferredChunkMinutes: Int
    public var priorityScore: Int
    public var energyRawValue: String
    public var preferredTimeRawValue: String
    public var tagsJSON: String
    public var aiRationale: String
    public var isAIAnalyzed: Bool
    public var isUserLocked: Bool

    public var lastAnalyzedAt: Date?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        reminderExternalID: String,
        reminderIdentifier: String,
        contentHash: String,
        lastKnownTitle: String,
        lastKnownListID: String,
        lastKnownListTitle: String,
        estimatedMinutes: Int = 45,
        isSplittable: Bool = true,
        minChunkMinutes: Int = 25,
        preferredChunkMinutes: Int = 45,
        priorityScore: Int = 50,
        energy: EnergyLevel = .medium,
        preferredTime: TimeOfDayPreference = .anytime,
        tags: [String] = [],
        aiRationale: String = "",
        isAIAnalyzed: Bool = false,
        isUserLocked: Bool = false
    ) {
        self.reminderExternalID = reminderExternalID
        self.reminderIdentifier = reminderIdentifier
        self.contentHash = contentHash
        self.lastKnownTitle = lastKnownTitle
        self.lastKnownListID = lastKnownListID
        self.lastKnownListTitle = lastKnownListTitle
        self.estimatedMinutes = estimatedMinutes
        self.isSplittable = isSplittable
        self.minChunkMinutes = minChunkMinutes
        self.preferredChunkMinutes = preferredChunkMinutes
        self.priorityScore = priorityScore
        self.energyRawValue = energy.rawValue
        self.preferredTimeRawValue = preferredTime.rawValue
        self.tagsJSON = Self.encodeStringArray(tags)
        self.aiRationale = aiRationale
        self.isAIAnalyzed = isAIAnalyzed
        self.isUserLocked = isUserLocked
        self.lastAnalyzedAt = isAIAnalyzed ? Date() : nil
        self.createdAt = Date()
        self.updatedAt = Date()
    }

    public var energy: EnergyLevel {
        get { EnergyLevel(rawValue: energyRawValue) ?? .medium }
        set { energyRawValue = newValue.rawValue; updatedAt = Date() }
    }

    public var preferredTime: TimeOfDayPreference {
        get { TimeOfDayPreference(rawValue: preferredTimeRawValue) ?? .anytime }
        set { preferredTimeRawValue = newValue.rawValue; updatedAt = Date() }
    }

    public var tags: [String] {
        get { Self.decodeStringArray(tagsJSON) }
        set { tagsJSON = Self.encodeStringArray(newValue); updatedAt = Date() }
    }

    private static func encodeStringArray(_ arr: [String]) -> String {
        guard let data = try? JSONEncoder().encode(arr),
              let str = String(data: data, encoding: .utf8) else { return "[]" }
        return str
    }

    private static func decodeStringArray(_ str: String) -> [String] {
        guard let data = str.data(using: .utf8),
              let arr = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return arr
    }
}

@Model
public final class ScheduledSlot {
    @Attribute(.unique) public var id: UUID
    public var calendarEventExternalID: String?
    public var calendarEventIdentifier: String?
    public var reminderExternalID: String?
    public var habitID: UUID?

    public var title: String
    public var chunkIndex: Int
    public var totalChunks: Int
    public var startDate: Date
    public var endDate: Date
    public var statusRawValue: String
    public var listTitle: String
    public var energyRawValue: String

    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        calendarEventExternalID: String? = nil,
        calendarEventIdentifier: String? = nil,
        reminderExternalID: String? = nil,
        habitID: UUID? = nil,
        title: String,
        chunkIndex: Int = 1,
        totalChunks: Int = 1,
        startDate: Date,
        endDate: Date,
        status: SlotStatus = .scheduled,
        listTitle: String = "",
        energy: EnergyLevel = .medium
    ) {
        self.id = id
        self.calendarEventExternalID = calendarEventExternalID
        self.calendarEventIdentifier = calendarEventIdentifier
        self.reminderExternalID = reminderExternalID
        self.habitID = habitID
        self.title = title
        self.chunkIndex = chunkIndex
        self.totalChunks = totalChunks
        self.startDate = startDate
        self.endDate = endDate
        self.statusRawValue = status.rawValue
        self.listTitle = listTitle
        self.energyRawValue = energy.rawValue
        self.createdAt = Date()
        self.updatedAt = Date()
    }

    public var status: SlotStatus {
        get { SlotStatus(rawValue: statusRawValue) ?? .scheduled }
        set { statusRawValue = newValue.rawValue; updatedAt = Date() }
    }

    public var energy: EnergyLevel {
        get { EnergyLevel(rawValue: energyRawValue) ?? .medium }
        set { energyRawValue = newValue.rawValue; updatedAt = Date() }
    }

    public var durationMinutes: Int {
        max(0, Int(endDate.timeIntervalSince(startDate) / 60))
    }

    public var isHabitSlot: Bool {
        habitID != nil
    }
}

@Model
public final class Habit {
    @Attribute(.unique) public var id: UUID
    public var title: String
    public var symbolName: String
    public var colorHex: String
    public var targetCountPerWeek: Int
    public var durationMinutes: Int
    public var preferredTimeRawValue: String
    public var energyRawValue: String
    public var categoryTag: String
    public var isEnabled: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        symbolName: String = "heart.fill",
        colorHex: String = "#E05263",
        targetCountPerWeek: Int = 3,
        durationMinutes: Int = 45,
        preferredTime: TimeOfDayPreference = .evening,
        energy: EnergyLevel = .errand,
        categoryTag: String = "sports",
        isEnabled: Bool = true
    ) {
        self.id = id
        self.title = title
        self.symbolName = symbolName
        self.colorHex = colorHex
        self.targetCountPerWeek = targetCountPerWeek
        self.durationMinutes = durationMinutes
        self.preferredTimeRawValue = preferredTime.rawValue
        self.energyRawValue = energy.rawValue
        self.categoryTag = categoryTag
        self.isEnabled = isEnabled
        self.createdAt = Date()
    }

    public var preferredTime: TimeOfDayPreference {
        get { TimeOfDayPreference(rawValue: preferredTimeRawValue) ?? .anytime }
        set { preferredTimeRawValue = newValue.rawValue }
    }

    public var energy: EnergyLevel {
        get { EnergyLevel(rawValue: energyRawValue) ?? .errand }
        set { energyRawValue = newValue.rawValue }
    }
}

@Model
public final class FeedbackEvent {
    @Attribute(.unique) public var id: UUID
    public var timestamp: Date
    public var actionRawValue: String
    public var hourOfDay: Int
    public var isWeekend: Bool
    public var energyRawValue: String
    public var listTitle: String
    public var tagsCSV: String
    public var note: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        action: FeedbackAction,
        hourOfDay: Int,
        isWeekend: Bool,
        energy: EnergyLevel,
        listTitle: String,
        tags: [String] = [],
        note: String = ""
    ) {
        self.id = id
        self.timestamp = timestamp
        self.actionRawValue = action.rawValue
        self.hourOfDay = hourOfDay
        self.isWeekend = isWeekend
        self.energyRawValue = energy.rawValue
        self.listTitle = listTitle
        self.tagsCSV = tags.joined(separator: ",")
        self.note = note
    }

    public var action: FeedbackAction {
        FeedbackAction(rawValue: actionRawValue) ?? .accepted
    }

    public var energy: EnergyLevel {
        EnergyLevel(rawValue: energyRawValue) ?? .medium
    }
}

@Model
public final class RoutineProfile {
    @Attribute(.unique) public var profileKey: String
    public var hasCompletedOnboarding: Bool
    public var chronotypeRawValue: String
    public var wakeMinutes: Int
    public var sleepMinutes: Int
    public var weekdaySchedulesJSON: String
    public var protectedBlocksJSON: String
    public var bufferMinutes: Int
    public var minimumSlotMinutes: Int
    public var nudgeCooldownMinutes: Int
    public var idleThresholdSeconds: Int
    public var nudgesEnabled: Bool
    public var suppressNudgesInFullscreen: Bool
    public var autoDeleteFutureSlotsOnReminderCompletion: Bool
    public var strictReadOnlyReminders: Bool = false
    public var watchedReminderListIDsJSON: String
    public var busyCalendarIDsJSON: String
    public var listWorkModeJSON: String
    public var timeousCalendarIdentifier: String?
    public var timeousCalendarName: String
    public var aiBaseURL: String
    public var aiModel: String
    public var aiCustomContext: String
    public var aiAutoAnalyzeEnabled: Bool
    public var defaultPlanningHorizonDays: Int
    public var appThemeRawValue: String = AppTheme.system.rawValue
    public var iosLocalNotificationsEnabled: Bool = false

    public init(profileKey: String = "default") {
        self.profileKey = profileKey
        self.hasCompletedOnboarding = false
        self.chronotypeRawValue = Chronotype.balanced.rawValue
        self.wakeMinutes = 7 * 60
        self.sleepMinutes = 22 * 60 + 30
        self.weekdaySchedulesJSON = Self.encode(WeekdaySchedule.defaultWeek) ?? "[]"
        self.protectedBlocksJSON = Self.encode(ProtectedBlock.defaults) ?? "[]"
        self.bufferMinutes = 10
        self.minimumSlotMinutes = 25
        self.nudgeCooldownMinutes = 35
        self.idleThresholdSeconds = 300
        self.nudgesEnabled = true
        self.suppressNudgesInFullscreen = true
        self.autoDeleteFutureSlotsOnReminderCompletion = true
        self.strictReadOnlyReminders = false
        self.watchedReminderListIDsJSON = "[]"
        self.busyCalendarIDsJSON = "[]"
        self.listWorkModeJSON = "{}"
        self.timeousCalendarIdentifier = nil
        self.timeousCalendarName = "Timeous"
        self.aiBaseURL = "https://api.openai.com/v1"
        self.aiModel = "gpt-4o-mini"
        self.aiCustomContext = ""
        self.aiAutoAnalyzeEnabled = true
        self.defaultPlanningHorizonDays = 5
        self.appThemeRawValue = AppTheme.system.rawValue
        self.iosLocalNotificationsEnabled = false
    }

    public var appTheme: AppTheme {
        get { AppTheme(rawValue: appThemeRawValue) ?? .system }
        set { appThemeRawValue = newValue.rawValue }
    }

    public var chronotype: Chronotype {
        get { Chronotype(rawValue: chronotypeRawValue) ?? .balanced }
        set { chronotypeRawValue = newValue.rawValue }
    }

    public var weekdaySchedules: [WeekdaySchedule] {
        get { Self.decode([WeekdaySchedule].self, from: weekdaySchedulesJSON) ?? WeekdaySchedule.defaultWeek }
        set { weekdaySchedulesJSON = Self.encode(newValue) ?? "[]" }
    }

    public var protectedBlocks: [ProtectedBlock] {
        get { Self.decode([ProtectedBlock].self, from: protectedBlocksJSON) ?? ProtectedBlock.defaults }
        set { protectedBlocksJSON = Self.encode(newValue) ?? "[]" }
    }

    public var watchedReminderListIDs: Set<String> {
        get { Set(Self.decode([String].self, from: watchedReminderListIDsJSON) ?? []) }
        set { watchedReminderListIDsJSON = Self.encode(Array(newValue).sorted()) ?? "[]" }
    }

    public var busyCalendarIDs: Set<String> {
        get { Set(Self.decode([String].self, from: busyCalendarIDsJSON) ?? []) }
        set { busyCalendarIDsJSON = Self.encode(Array(newValue).sorted()) ?? "[]" }
    }

    public var listDomains: [String: ListScheduleDomain] {
        get { Self.decode([String: ListScheduleDomain].self, from: listWorkModeJSON) ?? [:] }
        set { listWorkModeJSON = Self.encode(newValue) ?? "{}" }
    }

    private static func encode<T: Encodable>(_ value: T) -> String? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decode<T: Decodable>(_ type: T.Type, from json: String) -> T? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
