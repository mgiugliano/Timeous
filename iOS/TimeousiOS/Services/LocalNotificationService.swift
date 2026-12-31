import Foundation
import UserNotifications

/// Manages optional, conservative local notifications on iPhone/iPad.
/// Defaults to OFF when coexisting with Timeous for macOS so users never receive duplicate nudges.
@MainActor
public final class LocalNotificationService: ObservableObject {
    @Published public private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined

    private let center = UNUserNotificationCenter.current()
    private let managedPrefix = "timeous.ios."

    public init() {}

    public func refreshAuthorizationStatus() async {
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    public func requestAuthorization() async -> Bool {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            await refreshAuthorizationStatus()
            return granted
        } catch {
            return false
        }
    }

    public func cancelAllManagedNotifications() async {
        let pending = await center.pendingNotificationRequests()
        let ids = pending.map(\.identifier).filter { $0.hasPrefix(managedPrefix) }
        if !ids.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    /// Schedules gentle local alerts for upcoming Timeous blocks (next 48 hours) when enabled by the user.
    public func syncUpcomingSlotAlerts(slots: [ScheduledSlot], enabled: Bool, now: Date = Date()) async {
        await cancelAllManagedNotifications()
        guard enabled else { return }
        await refreshAuthorizationStatus()
        guard authorizationStatus == .authorized || authorizationStatus == .provisional else { return }

        let cutoff = now.addingTimeInterval(48 * 3600)
        let upcoming = slots
            .filter { $0.status == .scheduled && $0.startDate > now.addingTimeInterval(60) && $0.startDate <= cutoff }
            .sorted { $0.startDate < $1.startDate }
            .prefix(8)

        for slot in upcoming {
            let content = UNMutableNotificationContent()
            content.title = slot.isHabitSlot ? "Habit Block Starting" : "Focus Block Starting"
            let chunkNote = slot.totalChunks > 1 ? " (Part \(slot.chunkIndex)/\(slot.totalChunks))" : ""
            content.body = "\(slot.title)\(chunkNote) — \(formatDuration(slot.durationMinutes))"
            content.sound = .default

            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: slot.startDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let request = UNNotificationRequest(
                identifier: "\(managedPrefix)slot.\(slot.id.uuidString)",
                content: content,
                trigger: trigger
            )
            try? await center.add(request)
        }
    }

    /// Schedules a single alert for when an active iOS Focus Timer completes (even if screen is locked).
    public func scheduleFocusCompletionAlert(title: String, endDate: Date) async {
        let id = "\(managedPrefix)focus.end"
        center.removePendingNotificationRequests(withIdentifiers: [id])
        let interval = endDate.timeIntervalSinceNow
        guard interval > 5 else { return }

        await refreshAuthorizationStatus()
        guard authorizationStatus == .authorized || authorizationStatus == .provisional else { return }

        let content = UNMutableNotificationContent()
        content.title = "Focus Block Complete"
        content.body = "Time is up for \"\(title)\". Mark done, extend +15m, or reschedule any remainder."
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        try? await center.add(request)
    }

    public func cancelFocusCompletionAlert() {
        center.removePendingNotificationRequests(withIdentifiers: ["\(managedPrefix)focus.end"])
    }
}
