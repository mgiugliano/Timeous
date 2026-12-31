import AppKit
import CoreGraphics
import Foundation

/// Mac App Store–safe monitor that determines whether the user is actively at the Mac
/// (awake, screen unlocked, recently active, and optionally not in a fullscreen app/presentation).
@MainActor
public final class PresenceMonitor: ObservableObject {
    @Published public private(set) var isScreenAsleep: Bool = false
    @Published public private(set) var isScreenLocked: Bool = false
    @Published public private(set) var lastIdleSeconds: TimeInterval = 0
    @Published public private(set) var isFullscreenAppActive: Bool = false

    public var onPresenceTick: (() -> Void)?

    private nonisolated(unsafe) var workspaceObservers: [NSObjectProtocol] = []
    private nonisolated(unsafe) var distributedObservers: [NSObjectProtocol] = []
    private nonisolated(unsafe) var timer: Timer?

    public init() {
        registerObservers()
    }

    deinit {
        timer?.invalidate()
        let ws = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers { ws.removeObserver(obs) }
        let dist = DistributedNotificationCenter.default()
        for obs in distributedObservers { dist.removeObserver(obs) }
    }

    public func startMonitoring(intervalSeconds: TimeInterval = 60) {
        timer?.invalidate()
        refreshSnapshot()
        timer = Timer.scheduledTimer(withTimeInterval: intervalSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshSnapshot()
                self.onPresenceTick?()
            }
        }
    }

    public func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    public func refreshSnapshot() {
        let anyInput = CGEventType(rawValue: UInt32.max) ?? .mouseMoved
        lastIdleSeconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        isFullscreenAppActive = Self.detectFullscreenSafely()
    }

    /// Returns true if the user is actively at the computer and eligible for a gentle nudge.
    public func isUserEligibleForNudge(idleThresholdSeconds: Int, suppressInFullscreen: Bool) -> Bool {
        refreshSnapshot()
        if isScreenAsleep || isScreenLocked { return false }
        if lastIdleSeconds > TimeInterval(max(30, idleThresholdSeconds)) { return false }
        if suppressInFullscreen && isFullscreenAppActive { return false }
        return true
    }

    /// MAS-safe fullscreen detection: checks whether the menu bar is hidden by another fullscreen app.
    private static func detectFullscreenSafely() -> Bool {
        guard let screen = NSScreen.main else { return false }
        // In a native macOS fullscreen Space, visibleFrame reaches the top edge (no menu bar inset).
        let menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
        return menuBarHeight < 1.0 && !NSApp.isActive
    }

    private func registerObservers() {
        let ws = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.isScreenAsleep = true }
        })
        workspaceObservers.append(ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.isScreenAsleep = true }
        })
        workspaceObservers.append(ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.isScreenAsleep = false
                self?.onPresenceTick?()
            }
        })
        workspaceObservers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.isScreenAsleep = false
                self?.onPresenceTick?()
            }
        })

        let dist = DistributedNotificationCenter.default()
        distributedObservers.append(dist.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.isScreenLocked = true }
        })
        distributedObservers.append(dist.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.isScreenLocked = false
                self?.onPresenceTick?()
            }
        })
    }
}
