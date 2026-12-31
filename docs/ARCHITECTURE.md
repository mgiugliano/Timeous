# Timeous — Architecture & Inner Workings

This document explains the architectural decisions, data models, algorithms, and macOS integration mechanisms inside **Timeous**. For the companion **iPhone & iPad** architecture and cross-device iCloud Calendar hydration protocol, see [iOS/docs/ARCHITECTURE.md](../iOS/docs/ARCHITECTURE.md).

---

## 1. High-Level Topology

Timeous is a single-process, App-Sandboxed native macOS application built around a unidirectional `@MainActor` coordinator (`AppState`) backed by local `SwiftData` persistence and pure `Sendable` computation services.

```mermaid
flowchart TB
    subgraph macOS["macOS Frameworks & System State"]
        EKStore["EventKit (EKEventStore)\niCloud · Google · Exchange · Local"]
        KC["Keychain Services\n(Security.framework)"]
        HID["CGEventSource + NSWorkspace\n+ DistributedNotificationCenter"]
        SM["SMAppService\n(Launch at Login)"]
    end

    subgraph Data["Local Persistence (SwiftData)"]
        Meta["TaskMetadata"]
        Slots["ScheduledSlot"]
        Habits["Habit"]
        Profile["RoutineProfile (singleton)"]
        FB["FeedbackEvent"]
    end

    subgraph Engine["Pure Sendable Core Services"]
        AI["AITaskAnalyzer (actor)\n+ HeuristicTaskEstimator"]
        Sched["SchedulingEngine\n(Free Slots · Splitter · Scorer)"]
        Learn["AdaptivePreferenceModel\n(Recency-Decayed Weights)"]
    end

    subgraph Coordination["@MainActor Coordinator"]
        State["AppState"]
        EK["EventKitService"]
        Pres["PresenceMonitor"]
        Focus["FocusSessionManager"]
    end

    subgraph UI["SwiftUI + AppKit Surface"]
        Planner["PlannerWindowView\n(Timeline + Sidebar + Inspector)"]
        Menu["MenuBarExtra\n(Live Timer + Quick Actions)"]
        HUD["NudgePanelController\n(Non-Activating NSPanel)"]
        Settings["SettingsView & OnboardingView"]
    end

    EKStore <--> EK
    EK <--> State
    KC <--> State
    HID --> Pres
    Pres --> State
    SM <--> State
    State <--> Data
    State --> AI
    State --> Sched
    FB --> Learn
    Learn --> Sched
    Focus <--> State
    State --> Planner
    State --> Menu
    State --> HUD
    State --> Settings
```

### Why Pure `Sendable` Value Snapshots?
Apple's `EKEvent` and `EKReminder` reference types are bound to an `EKEventStore` and are **not `Sendable`** under Swift 6 strict concurrency. Immediately at the `EventKitService` boundary, Timeous converts them into immutable value structs (`CalendarEventSnapshot` and `ReminderSnapshot`). This gives three major advantages:
1. Zero data-race warnings under `SWIFT_STRICT_CONCURRENCY = complete`.
2. `SchedulingEngine`, `AdaptivePreferenceModel`, and `AITaskAnalyzer` have **zero dependency on EventKit** and are 100% deterministically unit-testable.
3. SwiftUI timeline rendering operates on stable value types without stale `EKEvent` faulting issues.

---

## 2. Data Model (`SwiftData`)

All five `@Model` types live in [Timeous/Models/SwiftDataModels.swift](../Timeous/Models/SwiftDataModels.swift):

```mermaid
erDiagram
    RoutineProfile ||--o{ TaskMetadata : configures
    TaskMetadata ||--o{ ScheduledSlot : "1 Reminder -> N Calendar Blocks (via reminderExternalID)"
    Habit ||--o{ ScheduledSlot : "1 Habit -> N Weekly Blocks (via habitID)"
    ScheduledSlot ||--o{ FeedbackEvent : "generates behavioral signals"

    TaskMetadata {
        String reminderExternalID PK
        String reminderIdentifier
        String contentHash
        Int estimatedMinutes
        Bool isSplittable
        Int minChunkMinutes
        Int preferredChunkMinutes
        Int priorityScore
        String energyRawValue
        String preferredTimeRawValue
        String tagsJSON
        Bool isAIAnalyzed
        Bool isUserLocked
    }

    ScheduledSlot {
        UUID id PK
        String calendarEventExternalID
        String calendarEventIdentifier
        String reminderExternalID
        UUID habitID
        Int chunkIndex
        Int totalChunks
        Date startDate
        Date endDate
        String statusRawValue
    }

    Habit {
        UUID id PK
        String title
        Int targetCountPerWeek
        Int durationMinutes
        String preferredTimeRawValue
        String categoryTag
        Bool isEnabled
    }

    FeedbackEvent {
        UUID id PK
        Date timestamp
        String actionRawValue
        Int hourOfDay
        Bool isWeekend
        String energyRawValue
        String listTitle
    }
```

### Design Choice: Why Hybrid Local Store + Event URL Instead of Reminder Notes?
EventKit does not support custom schema columns in iCloud/CalDAV. Writing JSON blocks into `EKReminder.notes` pollutes Apple Reminders on iPhone/iPad and risks user edits corrupting JSON. Instead, Timeous uses a **hybrid pointer architecture**:
- **Reminder side:** Completely untouched (`EKReminder.notes` and `EKReminder.url` are never modified).
- **Calendar side:** Every scheduled block is written to the dedicated **`Timeous`** calendar with:
  - `EKEvent.url = timeous://task?rid=<reminderExternalID>&slot=<slotUUID>` (or `timeous://habit?hid=<habitUUID>&slot=<slotUUID>`).
  - Clean human-readable `EKEvent.notes` (e.g., `Part 2 of 3 • Reminders list 'Work'`).
- **Local index (`SwiftData`):** Stores `TaskMetadata` keyed by `calendarItemExternalIdentifier` (which stays stable across iCloud sync) and `ScheduledSlot` records linking each `EKEvent` to its parent Reminder or Habit.

---

## 3. Bi-Directional EventKit Sync & Reconciliation

`EventKitService` observes `.EKEventStoreChanged` with a **450 ms debounce** so bursty iCloud/CalDAV sync waves coalesce into a single refresh pass (`AppState.refreshAll`).

### Dedicated `Timeous` Calendar Selection & Hard Write Guard
`ensureTimeousCalendar(savedIdentifier:name:)` resolves the target calendar in priority order:
1. Stored `calendarIdentifier` in `RoutineProfile`.
2. Existing writable calendar matching `timeousCalendarName` (case-insensitive).
3. Creates a new `EKCalendar` on the best writable `EKSource` (default new-events source → iCloud CalDAV → generic CalDAV → Local → Exchange).

Because macOS EventKit does not offer a read-only or per-calendar authorization tier (`.fullAccess` is required to read existing busy events and Reminders), Timeous enforces two hard safety boundaries in code:
- **Hard Calendar-ID Guard (`EventKitService.verifyCalendarWriteAllowed`):** Every `createTimeousEvent`, `updateTimeousEvent`, and `deleteTimeousEvent` call validates `event.calendar.calendarIdentifier == allowedTimeousCalendarID` before touching `EKEventStore`, throwing `.protectedCalendarWriteBlocked` otherwise.
- **Strict Read-Only Reminders Mode (`RoutineProfile.strictReadOnlyReminders`):** Optional Settings toggle that blocks `completeReminder(...)` (`EventKitServiceError.readOnlyRemindersEnabled`) and hides reminder-completion buttons in the UI so Timeous performs zero writes to Apple Reminders.

### EventKit Background Callback Isolation (Swift 6)
`EKEventStore.fetchReminders(matching:completion:)` invokes its completion handler on a private background queue (`com.apple.eventkit.reminders.search`). Both `fetchReminderSnapshots(storeBox:predicateBox:)` and `hexString(from: CGColor?)` are declared `nonisolated static` (converting `CGColor` directly via CoreGraphics instead of `NSColor`) so Swift 6's `@MainActor` runtime executor check (`_swift_task_checkIsolatedSwift`) never traps on that background queue.

### Reconciliation State Machine (`EventKitService.reconcile`)

```mermaid
flowchart LR
    Sync["EKEventStoreChanged\n(450ms debounce)"] --> Fetch["Fetch Events (-7d..+21d)\n& Reminders (incomplete + completed 14d)"]
    Fetch --> CheckRem{"Linked Reminder\nisCompleted == true?"}
    CheckRem -- "Yes & future unstarted slot" --> Clean{"autoDeleteFuture\n== true?"}
    Clean -- Yes --> DelEK["Delete future EKEvent\nSet slot.status = .completed\nLog .completed feedback"]
    Clean -- No --> Keep["Keep future block"]

    CheckRem -- No --> CheckEv{"Linked EKEvent\nstill exists?"}
    CheckEv -- "Yes, time shifted > 59s" --> Moved["Update slot start/end\nLog .moved feedback"]
    CheckEv -- "No (deleted in Calendar)" --> Detach["Set slot.status = .detached\nReturn minutes to pool"]
    CheckEv -- "Yes, unchanged" --> Title["Sync title if Reminder renamed"]
```

Notice that **past blocks** (`slot.startDate <= now`) are intentionally preserved when a Reminder is checked off early so the user's calendar retains an accurate record of time already invested.

---

## 4. OpenAI-Compatible AI Enrichment Pipeline

Implemented in [Timeous/Services/AITaskAnalyzer.swift](../Timeous/Services/AITaskAnalyzer.swift).

### Privacy & Caching Flow
1. For each incomplete `ReminderSnapshot`, Timeous computes `contentFingerprint`:
   ```
   "\(title)|\(trimmedNotes)|\(listTitle)|\(dueTimestamp)|\(applePriority)"
   ```
2. A reminder is queued for AI analysis **only if**:
   - `metadata.isUserLocked == false`, **AND**
   - either the reminder is newly seen, its `contentFingerprint` changed, or it has not yet been AI-assessed while an AI provider is now configured.
3. Reminders are batched in groups of **15** per `POST <baseURL>/chat/completions` call (`temperature: 0.2`, `response_format: { "type": "json_object" }`).
4. **Resilient parsing:** `AITaskAnalyzer.extractJSONObject(from:)` strips optional markdown fences (` ```json ... ``` `) and locates the outermost `{ ... }` so local open-weight models (Ollama / LM Studio) that ignore `response_format` still parse reliably.
5. **Sanitization & clamping:** Returned durations are clamped to `15...480` minutes and rounded to 5-minute increments; chunk sizes satisfy `15 <= minChunk <= preferredChunk <= estimatedMinutes`; priority is clamped to `1...100`.
6. **Graceful fallback:** Any reminder missing from the model's JSON response—or any offline/unconfigured run—falls back seamlessly to `HeuristicTaskEstimator` (regex duration extraction such as `"1.5h"`, `"45m"`, keyword classification, Apple priority mapping, and deadline boost).

---

## 5. Scheduling Engine & Multi-Slot Splitting

Implemented in [Timeous/Services/SchedulingEngine.swift](../Timeous/Services/SchedulingEngine.swift).

### Step 1: Consolidated Free-Slot Discovery (`computeFreeSlots`)
1. Collects all non-all-day events across `busyCalendarIDs` + `Timeous` calendar, expanding each by `±bufferMinutes`.
2. Expands already-proposed blocks in the current planning pass by a lighter breathing room (`min(5, bufferMinutes)`).
3. Iterates day-by-day over the planning horizon:
   - Constructs daily availability from `wakeMinutes...sleepMinutes` intersected with the Reminder list's `ListScheduleDomain`:
     - `.work`: workday `startMinutes...endMinutes` only.
     - `.personal`: outside workday hours on workdays, full awake window on weekends.
     - `.anytime`: full awake window.
   - Adds enabled `ProtectedBlock` windows (Lunch, Sports, etc.) to the busy list **unless** the task or habit carries the block's `allowedCategoryTag`.
4. Merges overlapping busy intervals, subtracts them from daily availability, snaps starts up to 5-minute boundaries, and discards gaps shorter than `minDurationMinutes`.

### Step 2: Task Ordering & Unfragmented Multi-Slot Splitting (`allocateTask`)
Tasks are ordered by `priorityScore + deadlineUrgencyBoost` (overdue `+80`, ≤24h `+55`, ≤72h `+30`, ≤7d `+12`).

For each task with `remainingMinutes > 0`:
1. Searches before `task.dueDate` first (falling back to the rest of the horizon if the deadline is already tight).
2. Determines `desiredLen` for the current chunk:
   - Non-splittable or fits in one chunk → `remaining`.
   - Splittable → `preferredChunkMinutes`, adjusted to `remaining / 2` if taking `preferredChunkMinutes` would leave an unusable sliver `< minChunkMinutes`.
3. **Unfragmented gap preference:** Filters `fullGaps = freeSlots.filter { $0.durationMinutes >= desiredLen }`. Only evaluates smaller partial gaps (`>= minChunkMinutes`) when `fullGaps` is empty.
4. Samples up to 3 candidate start offsets inside wide gaps (gap start, preferred-hour boundary, midpoint) and chooses the highest-scoring placement.
5. Reserves the chosen interval, repeats until `remaining < minChunkMinutes`, sorts chunks chronologically, and stamps `chunkIndex` (`1...N`) and `totalChunks` (`N`).

### Step 3: Composite Slot Scoring (`scoreTaskSlot`)
Every `(task, candidateStart)` pair is scored by summing:

| Factor | Range / Behavior |
|---|---|
| Priority baseline | `0.6 × priorityScore` (`0.6 ... 60.0`) |
| Chronotype × Energy alignment | `-10.0 ... +20.0` (e.g., `deepFocus` in peak hours `+20`, in energy dip `-10`) |
| Preferred time-of-day match | `+14.0` inside preferred range, `-6.0` outside |
| Deadline timeliness | Up to `+35.0`, decaying with hours-from-now so urgent tasks land sooner |
| Multi-chunk day spacing | `-4.0` mild penalty for stacking multiple chunks on the same day when other days are open |
| Adaptive preference bonus | `-18.0 ... +18.0` from `AdaptivePreferenceModel` |

Habits (`scoreHabitSlot`) add `+22.0` for matching `preferredTime` and `+25.0` when placed inside a matching tagged `ProtectedBlock` (e.g., `#sports`), while preventing two sessions of the same habit on the same calendar day.

---

## 6. Adaptive Behavioral Learning

Implemented in [Timeous/Services/AdaptiveLearner.swift](../Timeous/Services/AdaptiveLearner.swift).

Each user interaction logs a `FeedbackEvent` with a signed weight:

| Action | Weight | Trigger |
|---|---|---|
| `.completed` | `+2.0` | Focus block completed or Reminder checked off |
| `.moved` | `+1.4` | User dragged a block to a preferred hour (in Planner or Apple Calendar) |
| `.accepted` | `+1.2` | Proposal committed or started from Nudge HUD |
| `.extended` | `+1.0` | User clicked `+15m` during Focus |
| `.splitAdjusted` | `+0.4` | Manual split created |
| `.snoozed` | `-0.9` | Nudge snoozed |
| `.declined` | `-1.5` | Nudge skipped ("Next") or dismissed |

Every event decays exponentially with a **21-day half-life**:

$$w_{\text{eff}}(t) = w_{\text{action}} \cdot e^{-\frac{\ln 2}{21} \cdot \Delta\text{days}}$$

Signals are aggregated into 2-hour buckets (`0, 2, ..., 22`) across three tables: `(energy, hourBucket)`, `(listTitle, hourBucket)`, and `(listTitle, isWeekend)`. Final contributions are smoothly saturated via hyperbolic tangent so no single habit dominates the scheduler:

$$\text{bonus} = \operatorname{clamp}\Big(9\tanh(s_E / 4) + 6\tanh(s_L / 4) + 3\tanh(s_W / 3),\; -18,\; +18\Big)$$

---

## 7. Proactive Presence Detection, Floating Nudge HUD & Focus Timer

### Presence Gating (`PresenceMonitor`)
Every 60 seconds (plus immediately on wake/unlock notifications), `AppState.evaluateProactiveNudge(force: false)` enforces six sequential gates before showing the floating HUD:
1. `profile.nudgesEnabled == true`
2. `!focusManager.isActive`
3. Not paused (`nudgesPausedUntil == nil || nudgesPausedUntil <= now`)
4. Cooldown elapsed (`now - lastNudgeShownAt >= nudgeCooldownMinutes`)
5. MAS-safe user presence:
   - `!isScreenAsleep && !isScreenLocked` (via `NSWorkspace` + `DistributedNotificationCenter` `com.apple.screenIsLocked` / `Unlocked`)
   - `CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput) <= idleThresholdSeconds`
   - If `suppressNudgesInFullscreen`, checks `screen.frame.maxY - screen.visibleFrame.maxY >= 1.0 || NSApp.isActive`
6. `SchedulingEngine.currentFreeGap(...)` returns a gap `>= minimumSlotMinutes` with at least one fitting proposal.

### Non-Activating Nudge HUD (`NudgePanelController`)
Uses `NSPanel` with `styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView]`, `level: .floating`, and `collectionBehavior: [.canJoinAllSpaces, .transient, .ignoresCycle]`, anchored 16 pt from the top-right edge below the menu bar. Clicking buttons works directly without stealing focus from your editor or browser.

### Focus Session Lifecycle (`FocusSessionManager`)
Tracks `ActiveFocusSession` on a 1-second timer with drift-free `accumulatedPauseSeconds`. Exposes:
- Live menu bar text (`24:15` or `⏸ 24:15`) via `MenuBarLabelView`.
- `extend(minutes: 15)` — updates both the countdown and the underlying `EKEvent.endDate`.
- `finishActiveFocus(completeLinkedReminder:)` — marks the slot `.completed`; if `completeLinkedReminder == true`, checks off the `EKReminder` and deletes remaining future unstarted blocks if `autoDeleteFutureSlotsOnReminderCompletion` is enabled.
- `rescheduleRemainderOfActiveFocus()` — truncates the current `EKEvent` to `now`, calculates remaining minutes, and asks `SchedulingEngine` to place the remainder in the next optimal open slot within 3 days.
