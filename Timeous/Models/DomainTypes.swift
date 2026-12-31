import Foundation
import SwiftUI

public enum AppTheme: String, Codable, CaseIterable, Sendable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    public var symbolName: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.fill"
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

public enum TaskSortOption: String, Codable, CaseIterable, Sendable, Identifiable {
    case urgency
    case deadline
    case list
    case durationAscending
    case durationDescending
    case title

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .urgency: "Priority / Urgency"
        case .deadline: "Deadline"
        case .list: "Reminders List"
        case .durationAscending: "Duration (Shortest)"
        case .durationDescending: "Duration (Longest)"
        case .title: "Title (A–Z)"
        }
    }
}

public enum EnergyLevel: String, Codable, CaseIterable, Sendable, Identifiable {
    case deepFocus = "deep_focus"
    case medium = "medium"
    case shallow = "shallow"
    case errand = "errand"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .deepFocus: "Deep Focus"
        case .medium: "Steady"
        case .shallow: "Light Admin"
        case .errand: "Errand / Personal"
        }
    }

    public var symbolName: String {
        switch self {
        case .deepFocus: "brain.head.profile"
        case .medium: "bolt.fill"
        case .shallow: "tray.full.fill"
        case .errand: "figure.walk"
        }
    }

    public var tintColor: Color {
        switch self {
        case .deepFocus: Color(red: 0.20, green: 0.45, blue: 0.85)
        case .medium: Color(red: 0.14, green: 0.62, blue: 0.56)
        case .shallow: Color(red: 0.82, green: 0.56, blue: 0.16)
        case .errand: Color(red: 0.68, green: 0.36, blue: 0.72)
        }
    }
}

public enum TimeOfDayPreference: String, Codable, CaseIterable, Sendable, Identifiable {
    case morning
    case midday
    case afternoon
    case evening
    case anytime

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .morning: "Morning"
        case .midday: "Midday"
        case .afternoon: "Afternoon"
        case .evening: "Evening"
        case .anytime: "Anytime"
        }
    }

    /// Preferred hour range (inclusive start, exclusive end) in 24-hour local time.
    public var preferredHours: Range<Int> {
        switch self {
        case .morning: 6..<12
        case .midday: 11..<15
        case .afternoon: 13..<18
        case .evening: 18..<23
        case .anytime: 0..<24
        }
    }
}

public enum Chronotype: String, Codable, CaseIterable, Sendable, Identifiable {
    case earlyBird = "early_bird"
    case balanced = "balanced"
    case nightOwl = "night_owl"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .earlyBird: "Morning Person"
        case .balanced: "Balanced"
        case .nightOwl: "Afternoon / Evening Peak"
        }
    }

    public var descriptionText: String {
        switch self {
        case .earlyBird: "Peak focus 08:00–12:00, lighter tasks in the afternoon."
        case .balanced: "Peak focus 09:30–12:30 and 14:30–17:00."
        case .nightOwl: "Gentle mornings, peak focus 14:00–20:00."
        }
    }

    /// Energy alignment score bonus for a given hour of day (0...23) and task energy level.
    public func alignmentScore(hour: Int, energy: EnergyLevel) -> Double {
        let peakHours: Set<Int>
        let lowHours: Set<Int>
        switch self {
        case .earlyBird:
            peakHours = [7, 8, 9, 10, 11]
            lowHours = [14, 15, 16, 17, 18, 19, 20]
        case .balanced:
            peakHours = [9, 10, 11, 14, 15, 16]
            lowHours = [13, 17, 18, 19]
        case .nightOwl:
            peakHours = [14, 15, 16, 17, 18, 19, 20]
            lowHours = [7, 8, 9, 10]
        }

        switch energy {
        case .deepFocus:
            if peakHours.contains(hour) { return 20.0 }
            if lowHours.contains(hour) { return -10.0 }
            return 4.0
        case .medium:
            if peakHours.contains(hour) { return 10.0 }
            return 5.0
        case .shallow:
            if lowHours.contains(hour) { return 14.0 }
            if peakHours.contains(hour) { return -4.0 }
            return 6.0
        case .errand:
            if hour < 9 || hour >= 17 || hour == 12 || hour == 13 { return 14.0 }
            return 2.0
        }
    }
}

public enum SlotStatus: String, Codable, CaseIterable, Sendable {
    case proposed
    case scheduled
    case inProgress
    case completed
    case skipped
    case detached
}

public enum FeedbackAction: String, Codable, CaseIterable, Sendable {
    case accepted
    case declined
    case snoozed
    case moved
    case completed
    case extended
    case splitAdjusted
}

public enum ListScheduleDomain: String, Codable, CaseIterable, Sendable, Identifiable {
    case work
    case personal
    case anytime

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .work: "Work Hours"
        case .personal: "Personal / Off-Hours"
        case .anytime: "Anytime"
        }
    }
}

/// Recurring weekday working hours (weekday uses Calendar convention: 1 = Sunday ... 7 = Saturday).
public struct WeekdaySchedule: Codable, Hashable, Sendable, Identifiable {
    public var weekday: Int
    public var isWorkday: Bool
    public var startMinutes: Int // e.g., 9*60 = 540
    public var endMinutes: Int   // e.g., 18*60 = 1080

    public var id: Int { weekday }

    public init(weekday: Int, isWorkday: Bool, startMinutes: Int, endMinutes: Int) {
        self.weekday = weekday
        self.isWorkday = isWorkday
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
    }

    public var weekdayName: String {
        let symbols = Calendar.current.shortWeekdaySymbols
        let index = max(0, min(symbols.count - 1, weekday - 1))
        return symbols[index]
    }

    public static var defaultWeek: [WeekdaySchedule] {
        (1...7).map { day in
            let isWork = (2...6).contains(day) // Mon–Fri
            return WeekdaySchedule(
                weekday: day,
                isWorkday: isWork,
                startMinutes: 9 * 60,
                endMinutes: 18 * 60
            )
        }
    }
}

/// Protected routine window such as Lunch, Sports, or Wind-Down.
public struct ProtectedBlock: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var startMinutes: Int
    public var endMinutes: Int
    /// Calendar weekday integers (1 = Sun ... 7 = Sat).
    public var weekdays: [Int]
    /// Tasks or habits whose tags match this category can still be scheduled inside this window.
    public var allowedCategoryTag: String
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        startMinutes: Int,
        endMinutes: Int,
        weekdays: [Int],
        allowedCategoryTag: String = "",
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
        self.weekdays = weekdays
        self.allowedCategoryTag = allowedCategoryTag
        self.isEnabled = isEnabled
    }

    public static var defaults: [ProtectedBlock] {
        [
            ProtectedBlock(
                name: "Lunch",
                startMinutes: 12 * 60 + 30,
                endMinutes: 13 * 60 + 30,
                weekdays: [2, 3, 4, 5, 6],
                allowedCategoryTag: "lunch",
                isEnabled: true
            ),
            ProtectedBlock(
                name: "Sports / Exercise",
                startMinutes: 18 * 60,
                endMinutes: 19 * 60 + 15,
                weekdays: [2, 4, 6],
                allowedCategoryTag: "sports",
                isEnabled: true
            )
        ]
    }
}

/// Lightweight Sendable snapshot of an EventKit calendar.
public struct CalendarSourceInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let sourceTitle: String
    public let colorHex: String
    public let allowsContentModifications: Bool
    public let isTimeousCalendar: Bool

    public init(
        id: String,
        title: String,
        sourceTitle: String,
        colorHex: String,
        allowsContentModifications: Bool,
        isTimeousCalendar: Bool = false
    ) {
        self.id = id
        self.title = title
        self.sourceTitle = sourceTitle
        self.colorHex = colorHex
        self.allowsContentModifications = allowsContentModifications
        self.isTimeousCalendar = isTimeousCalendar
    }
}

/// Lightweight Sendable snapshot of an EventKit reminder list.
public struct ReminderListInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let sourceTitle: String
    public let colorHex: String

    public init(id: String, title: String, sourceTitle: String, colorHex: String) {
        self.id = id
        self.title = title
        self.sourceTitle = sourceTitle
        self.colorHex = colorHex
    }
}

/// Sendable snapshot of an EKEvent used by the timeline and scheduler.
public struct CalendarEventSnapshot: Identifiable, Hashable, Sendable {
    public let id: String
    public let externalID: String
    public let calendarID: String
    public let calendarTitle: String
    public let calendarColorHex: String
    public let title: String
    public let startDate: Date
    public let endDate: Date
    public let isAllDay: Bool
    public let urlString: String?
    public let notes: String?
    public let isTimeousManaged: Bool

    public init(
        id: String,
        externalID: String,
        calendarID: String,
        calendarTitle: String,
        calendarColorHex: String,
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool,
        urlString: String?,
        notes: String?,
        isTimeousManaged: Bool
    ) {
        self.id = id
        self.externalID = externalID
        self.calendarID = calendarID
        self.calendarTitle = calendarTitle
        self.calendarColorHex = calendarColorHex
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.urlString = urlString
        self.notes = notes
        self.isTimeousManaged = isTimeousManaged
    }

    public var durationMinutes: Int {
        max(0, Int(endDate.timeIntervalSince(startDate) / 60))
    }
}

/// Sendable snapshot of an EKReminder.
public struct ReminderSnapshot: Identifiable, Hashable, Sendable {
    public let id: String               // calendarItemIdentifier
    public let externalID: String       // calendarItemExternalIdentifier (stable across devices)
    public let listID: String
    public let listTitle: String
    public let listColorHex: String
    public let title: String
    public let notes: String?
    public let dueDate: Date?
    public let applePriority: Int       // 0 = none, 1-4 = high, 5 = medium, 6-9 = low
    public let isCompleted: Bool
    public let completionDate: Date?

    public init(
        id: String,
        externalID: String,
        listID: String,
        listTitle: String,
        listColorHex: String,
        title: String,
        notes: String?,
        dueDate: Date?,
        applePriority: Int,
        isCompleted: Bool,
        completionDate: Date?
    ) {
        self.id = id
        self.externalID = externalID
        self.listID = listID
        self.listTitle = listTitle
        self.listColorHex = listColorHex
        self.title = title
        self.notes = notes
        self.dueDate = dueDate
        self.applePriority = applePriority
        self.isCompleted = isCompleted
        self.completionDate = completionDate
    }

    /// Stable hash of user-authored fields for AI cache invalidation.
    public var contentFingerprint: String {
        let dueStamp = dueDate.map { String(Int($0.timeIntervalSince1970)) } ?? "none"
        let cleanNotes = (notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(title)|\(cleanNotes)|\(listTitle)|\(dueStamp)|\(applePriority)"
    }
}

/// Helper for converting hex strings like "#257DC7" to SwiftUI Color.
public extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: Double
        if cleaned.count == 6 {
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        } else {
            r = 0.15; g = 0.49; b = 0.78
        }
        self.init(red: r, green: g, blue: b)
    }
}

public func formatMinutesOfDay(_ minutes: Int) -> String {
    let clamped = max(0, min(24 * 60 - 1, minutes))
    let h = clamped / 60
    let m = clamped % 60
    return String(format: "%02d:%02d", h, m)
}

public func formatDuration(_ minutes: Int) -> String {
    if minutes < 60 {
        return "\(minutes)m"
    }
    let hours = minutes / 60
    let rem = minutes % 60
    if rem == 0 {
        return "\(hours)h"
    }
    return "\(hours)h \(rem)m"
}
