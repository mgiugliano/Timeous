# AGENTS.md — Developer & AI Agent Handover Guide for Timeous

This document is the authoritative orientation for future human maintainers and AI coding agents working on **Timeous**. Read this file and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) before modifying core services, models, or build configuration.

---

## 1. Project Identity & Build Commands

- **Repository:** `https://github.com/mgiugliano/Timeous`
- **Target Platform:** macOS 15.0+ (developed and verified on macOS 27.0.1 / Xcode 27.3 / `macosx27.3` SDK)
- **Language & Mode:** Swift 6.0 with `SWIFT_STRICT_CONCURRENCY = complete`, zero third-party Swift packages.
- **Project Generator:** `xcodegen` (`project.yml` is the source of truth for `Timeous.xcodeproj`).

### Standard Commands

```bash
# 1. Regenerate Xcode project after adding, moving, or deleting any file
xcodegen generate

# 2. Run all unit tests (Swift 6 strict concurrency + XCTest host)
xcodebuild -project Timeous.xcodeproj -scheme Timeous -destination 'platform=macOS,arch=arm64' test

# 3. Build Release binary & verify App Sandbox entitlements
xcodebuild -project Timeous.xcodeproj -scheme Timeous -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath ./build build
codesign -d --entitlements - ./build/Build/Products/Release/Timeous.app
```

> **Important:** Always run `xcodegen generate` whenever you add or remove files under `Timeous/` or `TimeousTests/`. Never hand-edit `Timeous.xcodeproj/project.pbxproj`.

---

## 2. Non-Negotiable Product & Architectural Invariants

Before implementing any feature or refactor, verify you do **not** violate any of these invariants:

1. **Never delete or mutate Apple Reminder notes — and never write outside the `Timeous` calendar:**
   - Scheduling a Reminder MUST only create `EKEvent`s in the dedicated `Timeous` calendar and store metadata in local `SwiftData` (`TaskMetadata` + `ScheduledSlot`).
   - Every calendar mutation (`createTimeousEvent`, `updateTimeousEvent`, `deleteTimeousEvent`) MUST pass through `EventKitService.verifyCalendarWriteAllowed(...)` so Timeous is structurally incapable of modifying or deleting events in any other calendar (macOS EventKit has no OS-level read-only or per-calendar permission tier, so this guard is mandatory).
   - Respect `RoutineProfile.strictReadOnlyReminders` — when `true`, `completeReminder` throws `.readOnlyRemindersEnabled` and Timeous performs zero writes to Apple Reminders.
   - Do **not** append markers to `EKReminder.notes` or overwrite `EKReminder.url`.
   - The link lives on the **Calendar event side** (`EKEvent.url = timeous://task?rid=<externalID>&slot=<slotUUID>`) plus `ScheduledSlot` in `SwiftData`.
2. **Default early-completion cleanup:**
   - `RoutineProfile.autoDeleteFutureSlotsOnReminderCompletion` defaults to `true`.
   - When a Reminder is checked off early (in Timeous or externally in Apple Reminders on Mac/iPhone), `EventKitService.reconcile(...)` MUST delete remaining future unstarted `Timeous` calendar events (`slot.status == .scheduled && slot.startDate > now`) while preserving past blocks for history.
3. **Mac App Store & App Sandbox compliance from day one:**
   - `Timeous.entitlements` MUST keep `com.apple.security.app-sandbox = true`, `com.apple.security.network.client = true`, and `com.apple.security.personal-information.calendars = true`.
   - Do **not** add Accessibility (`AXUIElement`), Screen Recording (`CGWindowListCopyWindowInfo` for foreign window titles), or Input Monitoring APIs.
   - Do **not** use deprecated/unavailable macOS 27 APIs such as `CGDisplayIsCaptured`.
   - Always preserve the offline `HeuristicTaskEstimator` so the app delivers complete core scheduling functionality without requiring a third-party paid AI key (App Review requirement for BYOK apps).
4. **AI privacy boundary:**
   - `AITaskAnalyzer` MUST ONLY transmit Reminder fields (`externalID`, `title`, truncated `notes`, `listTitle`, `dueDate`, `applePriority`).
   - **Never** send Calendar event titles, attendees, locations, or `CalendarEventSnapshot` arrays to the AI endpoint unless an explicit opt-in user setting is added later.
   - API keys MUST live exclusively in macOS Keychain via `KeychainService` — never in SwiftData, `UserDefaults`, or logs.
5. **Swift 6 strict concurrency boundaries:**
   - `EKEvent` and `EKReminder` are non-`Sendable`. Always convert them to `CalendarEventSnapshot` and `ReminderSnapshot` (`Sendable` value structs) inside `EventKitService` before crossing actor/async boundaries (see `fetchReminderSnapshots(matching:)`).
   - Pure algorithmic services (`SchedulingEngine`, `AdaptivePreferenceModel`, `HeuristicTaskEstimator`) MUST remain pure, deterministic, `Sendable` value types with injectable `Calendar` and `now: Date` so unit tests never touch live EventKit or wall-clock time.

---

## 3. Repository Map

| Path | Responsibility |
|---|---|
| `project.yml` | XcodeGen project definition (`Timeous` app + `TimeousTests`, Swift 6, deployment target 15.0) |
| `Timeous/Resources/Info.plist` | TCC usage strings (`NSCalendarsFullAccessUsageDescription`, `NSRemindersFullAccessUsageDescription`), `timeous://` URL scheme, `NSAllowsArbitraryLoads` (for Tailscale `100.64.0.0/10` / LAN plain-HTTP LLM endpoints) |
| `Timeous/Resources/Assets.xcassets/AppIcon.appiconset/` | Custom macOS squircle-ready App Icon PNGs (`16` through `1024`) |
| `Timeous/Resources/Timeous.entitlements` | App Sandbox, EventKit Calendars/Reminders, Outgoing Network client |
| `Timeous/Resources/PrivacyInfo.xcprivacy` | Mac App Store privacy manifest (`UserDefaults` `CA92.1`, zero tracking) |
| `Timeous/Models/DomainTypes.swift` | All `Sendable` enums (`EnergyLevel`, `TimeOfDayPreference`, `Chronotype`, `SlotStatus`, `FeedbackAction`, `ListScheduleDomain`), routine structs (`WeekdaySchedule`, `ProtectedBlock`), EventKit snapshots, hex color & duration formatters |
| `Timeous/Models/SwiftDataModels.swift` | `@Model` classes: `TaskMetadata`, `ScheduledSlot`, `Habit`, `FeedbackEvent`, `RoutineProfile` |
| `Timeous/Services/KeychainService.swift` | `Security.framework` wrapper for OpenAI-compatible API key |
| `Timeous/Services/EventKitService.swift` | `@MainActor` EventKit consolidation, dedicated `Timeous` calendar creation, `DeepLinkTarget` parser, and pure static `reconcile(...)` |
| `Timeous/Services/AITaskAnalyzer.swift` | OpenAI-compatible `/chat/completions` actor, markdown fence stripper, batching (15/req), and `HeuristicTaskEstimator` fallback |
| `Timeous/Services/AdaptiveLearner.swift` | Time-decayed (`halfLifeDays = 21`) behavioral weight model (`AdaptivePreferenceModel`) + human-readable insights |
| `Timeous/Services/SchedulingEngine.swift` | Consolidated free-slot subtraction, unfragmented multi-slot splitting, scoring, habit allocation, and live free-gap ranking |
| `Timeous/Services/PresenceMonitor.swift` | MAS-safe idle/sleep/lock/fullscreen detector (`CGEventSource.secondsSinceLastEventType` + `NSScreen.visibleFrame` heuristic) |
| `Timeous/Services/FocusSessionManager.swift` | Live 1s Focus Timer, pause drift compensation, extend, and menu bar countdown formatting |
| `Timeous/App/AppState.swift` | `@MainActor` central coordinator wiring SwiftData, EventKit, AI, Scheduling, Focus, Nudges, and `SMAppService` |
| `Timeous/App/TimeousApp.swift` | SwiftUI `@main` App: `Window("planner")`, `MenuBarExtra(.window)`, `Settings`, keyboard commands, `.onOpenURL` |
| `Timeous/Views/Planner/` | `PlannerWindowView.swift`, `CalendarTimelineView.swift` (drag/drop + ghost proposals), `TaskInspectorView.swift` |
| `Timeous/Views/Habits/HabitsView.swift` | Timeful-style weekly habit tracker with progress rings and Add sheet |
| `Timeous/Views/Nudge/NudgePanelController.swift` | Non-activating floating `NSPanel` + `NudgeCardView` |
| `Timeous/Views/MenuBar/MenuBarView.swift` | Menu bar popover (Focus Timer controls, live free gap, up-next blocks) |
| `Timeous/Views/Onboarding/OnboardingView.swift` | 4-step first-run wizard |
| `Timeous/Views/Settings/SettingsView.swift` | 6-tab Settings window (General, Calendars & Lists, Routines, Nudges, AI Provider, Learning) |
| `docs/ARCHITECTURE.md` | Deep technical internals for macOS + shared core |
| `iOS/` | Native iOS 17+ / iPadOS 17+ companion app (`TimeousiOS.xcodeproj`) sharing `Timeous/Models/` and `Timeous/Services/`; see [iOS/AGENTS.md](iOS/AGENTS.md) |
| `TimeousTests/` | `SchedulingEngineTests.swift` and `AdaptiveLearnerAndAITests.swift` |

---

## 4. Known macOS 27 / Swift 6 Gotchas Already Solved

1. **`CGEventType.anyInputEventType` does not exist in Swift:** Use `CGEventType(rawValue: UInt32.max) ?? .mouseMoved` (matches C macro `kCGAnyInputEventType` = `~0`).
2. **`CGDisplayIsCaptured` is unavailable on macOS 27 SDK:** Fullscreen detection uses `screen.frame.maxY - screen.visibleFrame.maxY < 1.0 && !NSApp.isActive` in `PresenceMonitor.swift`.
3. **Nonisolated `deinit` in `@MainActor` classes:** Properties cleaned up in `deinit` (`Timer?`, `[NSObjectProtocol]`) are marked `private nonisolated(unsafe)` so Swift 6 strict concurrency compiles cleanly without warnings.
4. **SwiftData array/dictionary persistence:** Collections (`tags`, `weekdaySchedules`, `protectedBlocks`, `watchedReminderListIDs`, `busyCalendarIDs`, `listDomains`) are persisted as JSON strings with typed computed getters/setters to avoid SwiftData transformable migration fragility.
5. **Unfragmented multi-slot splitting:** In `SchedulingEngine.allocateTask(...)`, always filter `let fullGaps = freeSlots.filter { $0.durationMinutes >= desiredLen }` and fall back to partial gaps (`minChunk`) ONLY when `fullGaps.isEmpty`. Otherwise high chronotype bonuses in a leftover 30m morning sliver can beat a clean 60m afternoon slot and over-fragment a task.
6. **EventKit `fetchReminders` background callback queue (`com.apple.eventkit.reminders.search`):** Under Swift 6 strict concurrency, any closure created inside a `@MainActor` method inherits `@MainActor` isolation and crashes at runtime (`_swift_task_checkIsolatedSwift` / `_dispatch_assert_queue_fail`) when EventKit invokes its completion block on a background queue. Always keep `fetchReminderSnapshots` and `hexString(from: CGColor?)` **`nonisolated static`** (using CoreGraphics `CGColor`, never `NSColor`).

---

## 5. Safe Extension Recipes

- **Adding a new AI-inferred attribute:**
  1. Add the field to `AITaskAssessment` (`AITaskAnalyzer.swift`), update the JSON prompt + `AITaskBatchResponse.Item` DTO, and set a sensible default in `HeuristicTaskEstimator`.
  2. Add the persisted column (with default value for lightweight SwiftData migration) to `TaskMetadata` (`SwiftDataModels.swift`).
  3. Wire it in `AppState.runAIAnalysis(...)` and expose an override in `TaskInspectorView.swift`.
- **Adding a new scheduling rule or score factor:**
  1. Add pure inputs to `ScheduleConfig` / `SchedulableTask` (`SchedulingEngine.swift`).
  2. Update `scoreTaskSlot(...)` or `computeFreeSlots(...)`.
  3. Add a deterministic unit test in `TimeousTests/SchedulingEngineTests.swift` using a fixed UTC `Calendar` and fixed `Date` values.
- **Adding CloudKit multi-Mac sync later:**
  - `SwiftDataModels.swift` already avoids non-CloudKit-safe custom transformables by using primitive/JSON-string columns; note that CloudKit requires removing `@Attribute(.unique)` and making non-optional properties default-initialized if you opt into `ModelConfiguration(cloudKitDatabase: .automatic)` later.
