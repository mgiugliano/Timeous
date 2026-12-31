# Timeous iOS / iPadOS — Architecture & Coexistence Design

This document details how **Timeous for iPhone & iPad (`iOS/`)** shares core scheduling logic with **Timeous for macOS** while guaranteeing zero-conflict multi-device operation over iCloud Calendar and iCloud Reminders.

---

## 1. Multi-Device Coexistence Architecture (Mac + iPhone + iPad)

Instead of standing up a proprietary cloud server or fighting SwiftData/CloudKit merge conflicts, Timeous uses Apple's **iCloud `Timeous` Calendar + `timeous://` Event URLs** as the single, conflict-free shared coordination bus across devices.

```mermaid
flowchart LR
    subgraph Mac["macOS (Timeous.app)"]
        MacDB[("Local SwiftData")]
        MacState["AppState + PresenceMonitor"]
        MacHUD["Floating Nudge HUD\n(Active while at Mac)"]
    end

    subgraph iCloud["Apple iCloud (CalDAV)"]
        SharedCal["Dedicated 'Timeous' Calendar\nEKEvent.url = timeous://task?rid=...&slot=..."]
        BusyCals["User Calendars\n(Strictly Read-Only)"]
        RemLists["Apple Reminders\n(Untouched Notes)"]
    end

    subgraph iOS["iPhone / iPad (TimeousiOS)"]
        iOSDB[("Local SwiftData")]
        iOSState["iOSAppState"]
        iOSUI["In-App Focus Card\n+ Optional UNUserNotifications"]
    end

    MacState <--> MacDB
    MacState --> MacHUD
    MacState <-->|"Create/Update/Delete (Guarded)\n& Hydrate Foreign Slots"| SharedCal
    BusyCals -->|"Read-Only"| MacState
    RemLists <-->|"Read (+ Optional Complete)"| MacState

    iOSState <--> iOSDB
    iOSState --> iOSUI
    iOSState <-->|"Create/Update/Delete (Guarded)\n& Hydrate Foreign Slots"| SharedCal
    BusyCals -->|"Read-Only"| iOSState
    RemLists <-->|"Read (+ Optional Complete)"| iOSState
```

### Cross-Device Hydration Protocol (`EventKitService.reconcile`)

When **Device A** (e.g., macOS) schedules a Reminder `R` split into two blocks:
1. Device A writes `EKEvent`s to the iCloud **`Timeous`** calendar with:
   - `title`: `"Write Grant Proposal (1/2)"`, `"Write Grant Proposal (2/2)"`
   - `url`: `timeous://task?rid=<calendarItemExternalIdentifier>&slot=<slotUUID>`
2. iCloud pushes those events to **Device B** (iPhone / iPad).
3. When Device B opens (`scenePhase == .active`) or receives `.EKEventStoreChanged`:
   - `EventKitService.reconcile(...)` inspects every `isTimeousManaged` event in the `"Timeous"` calendar.
   - If neither `calendarEventIdentifier`, `calendarEventExternalID`, nor `target.slotID` exists in Device B's local `SwiftData`, `reconcile` parses the `timeous://` URL and `(chunk/total)` title suffix and emits a `HydratedRemoteSlot`.
   - `iOSAppState` inserts the `ScheduledSlot` into local `SwiftData` with the **identical `slotID` and `reminderExternalID`**.
4. Immediately:
   - `scheduledMinutes(for: R)` on iPhone includes both Mac-scheduled blocks.
   - Running **Plan Ahead** on iPhone will **not** double-schedule `R`.
   - Checking off `R` early in Apple Reminders on iPhone cleans up remaining future unstarted blocks (idempotently—if Mac already deleted them, iOS treats missing events as a clean no-op).

---

## 2. Shared Core vs. Platform-Specific Boundary

| Layer | Shared Core (`../Timeous/`) | macOS Only (`Timeous/`) | iOS / iPadOS Only (`iOS/TimeousiOS/`) |
|---|---|---|---|
| **Models** | `DomainTypes`, `SwiftDataModels` | — | — |
| **EventKit & Sync** | `EventKitService` (pure CoreGraphics + hard calendar-ID guard + cross-device hydration) | — | — |
| **AI & Keychain** | `AITaskAnalyzer`, `HeuristicTaskEstimator`, `KeychainService` | — | Separate Keychain service (`com.timeous.ios.ai`) |
| **Scheduling & Learning** | `SchedulingEngine`, `AdaptivePreferenceModel`, `FocusSessionManager` | — | — |
| **Presence & Nudges** | — | `PresenceMonitor` (`CGEventSource` + `NSWorkspace`) + `NudgePanelController` (`NSPanel`) | `LocalNotificationService` (`UNUserNotificationCenter`, opt-in OFF by default) + in-app Focus tab banner |
| **UI Shell** | — | `MenuBarExtra` + `HSplitView` Planner + `Settings` scene | `RootNavigationView` (compact `TabView` on iPhone, `NavigationSplitView` on iPad) |

---

## 3. Adaptive iPhone & iPad Layout

`RootNavigationView` observes `@Environment(\.horizontalSizeClass)`:
- **Compact (`iPhone`, iPad Slide Over):** 5-tab `TabView` (`Calendar`, `Tasks`, `Focus`, `Habits`, `Settings`). The `Focus` tab label dynamically shows the live countdown (`24:15`) whenever a Focus Timer is active.
- **Regular (`iPad` fullscreen / landscape):** Balanced `NavigationSplitView` placing a segmented `Tasks | Focus | Habits | Settings` sidebar next to the full multi-view `iOSCalendarView` detail canvas.

### Touch Gesture Handling (`iOSCalendarView`)
- Horizontal calendar navigation uses `.simultaneousGesture(DragGesture(minimumDistance: 36))` gated by `abs(dx) > abs(dy) * 1.6 && abs(dx) > 55`. Vertical `ScrollView` scrolling remains completely smooth and unobstructed while intentional left/right swipes step cleanly by Day / 3 Days / Week / Month.
- Tapping any `Timeous` block opens `iOSSlotActionSheet` (Start Focus, Move +30m, Extend +15m, Open Task Inspector, Unschedule).

---

## 4. iOS Background & Notification Model

Unlike macOS, iOS suspends apps shortly after backgrounding and forbids continuous idle-time polling. Timeous adapts natively to iOS rules:
- **Foreground sync:** `TimeousiOSApp` watches `scenePhase` and runs a fast EventKit refresh + hydration whenever Timeous enters `.active`.
- **Opt-in local notifications (`LocalNotificationService`):**
  - Default `iosLocalNotificationsEnabled = false` to prevent duplicate alerts alongside Timeous for macOS.
  - When enabled, schedules up to 8 upcoming `UNCalendarNotificationTrigger` alerts for scheduled blocks within the next 48 hours (cancelling stale `timeous.ios.*` identifiers before rescheduling).
  - When a Focus Timer is actively started on iPhone/iPad, schedules a single `UNTimeIntervalNotificationTrigger` (`timeous.ios.focus.end`) so the user is notified when their block completes even if the screen locks.
