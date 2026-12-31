import Foundation

public struct ActiveFocusSession: Equatable, Sendable {
    public let slotID: UUID
    public let reminderExternalID: String?
    public let habitID: UUID?
    public let title: String
    public let listTitle: String
    public let energy: EnergyLevel
    public let startedAt: Date
    public var plannedEndDate: Date
    public var isPaused: Bool
    public var pausedAt: Date?
    public var accumulatedPauseSeconds: TimeInterval

    public func remainingSeconds(at now: Date = Date()) -> Int {
        let effectiveNow = isPaused ? (pausedAt ?? now) : now
        let adjustedEnd = plannedEndDate.addingTimeInterval(accumulatedPauseSeconds)
        return max(0, Int(adjustedEnd.timeIntervalSince(effectiveNow)))
    }

    public func elapsedMinutes(at now: Date = Date()) -> Int {
        let effectiveNow = isPaused ? (pausedAt ?? now) : now
        let elapsed = max(0, effectiveNow.timeIntervalSince(startedAt) - accumulatedPauseSeconds)
        return Int(round(elapsed / 60.0))
    }

    public func formattedRemaining(at now: Date = Date()) -> String {
        let secs = remainingSeconds(at: now)
        let h = secs / 3600
        let m = (secs % 3600) / 60
        let s = secs % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

@MainActor
public final class FocusSessionManager: ObservableObject {
    @Published public private(set) var activeSession: ActiveFocusSession?
    @Published public private(set) var nowTick: Date = Date()

    public var onSessionReachedZero: ((ActiveFocusSession) -> Void)?

    private nonisolated(unsafe) var timer: Timer?
    private var notifiedZeroForSlotID: UUID?

    public init() {}

    deinit {
        timer?.invalidate()
    }

    public var isActive: Bool { activeSession != nil }

    public var menuBarCountdownText: String? {
        guard let session = activeSession else { return nil }
        let prefix = session.isPaused ? "⏸ " : ""
        return "\(prefix)\(session.formattedRemaining(at: nowTick))"
    }

    public func start(slot: ScheduledSlot, now: Date = Date()) {
        let end = max(now.addingTimeInterval(5 * 60), slot.endDate)
        activeSession = ActiveFocusSession(
            slotID: slot.id,
            reminderExternalID: slot.reminderExternalID,
            habitID: slot.habitID,
            title: slot.title,
            listTitle: slot.listTitle,
            energy: slot.energy,
            startedAt: now,
            plannedEndDate: end,
            isPaused: false,
            pausedAt: nil,
            accumulatedPauseSeconds: 0
        )
        notifiedZeroForSlotID = nil
        nowTick = now
        startTimer()
    }

    public func togglePause(now: Date = Date()) {
        guard var session = activeSession else { return }
        if session.isPaused {
            if let pausedAt = session.pausedAt {
                session.accumulatedPauseSeconds += max(0, now.timeIntervalSince(pausedAt))
            }
            session.isPaused = false
            session.pausedAt = nil
        } else {
            session.isPaused = true
            session.pausedAt = now
        }
        activeSession = session
        nowTick = now
    }

    public func extend(minutes: Int = 15) {
        guard var session = activeSession else { return }
        session.plannedEndDate = session.plannedEndDate.addingTimeInterval(TimeInterval(minutes * 60))
        activeSession = session
        notifiedZeroForSlotID = nil
    }

    public func stop() -> ActiveFocusSession? {
        let ended = activeSession
        activeSession = nil
        timer?.invalidate()
        timer = nil
        return ended
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let session = self.activeSession else { return }
                let now = Date()
                self.nowTick = now
                if !session.isPaused && session.remainingSeconds(at: now) == 0 && self.notifiedZeroForSlotID != session.slotID {
                    self.notifiedZeroForSlotID = session.slotID
                    self.onSessionReachedZero?(session)
                }
            }
        }
    }
}
