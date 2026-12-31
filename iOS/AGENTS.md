# AGENTS.md — Handover Guide for Timeous iOS / iPadOS (`iOS/`)

Read both this file and the repository root [../AGENTS.md](../AGENTS.md) before modifying `TimeousiOS`.

---

## 1. Identity, Shared Core & Build Commands

- **Subfolder:** `iOS/` inside the `Timeous` monorepo (`https://github.com/mgiugliano/Timeous`)
- **Bundle ID:** `com.timeous.ios` (distinct from macOS `com.timeous.app`)
- **Deployment Target:** **iOS / iPadOS 17.0+** (`TARGETED_DEVICE_FAMILY: "1,2"` — universal iPhone + iPad)
- **Swift Version:** Swift 6.0 with `SWIFT_STRICT_CONCURRENCY = complete`, zero third-party packages.
- **Project Generator:** `iOS/project.yml` → `xcodegen generate` creates `iOS/TimeousiOS.xcodeproj`.

### Shared Core Files (Do NOT Duplicate)
`iOS/project.yml` directly compiles the platform-agnostic core from `../Timeous/`:
- `../Timeous/Models/DomainTypes.swift`
- `../Timeous/Models/SwiftDataModels.swift`
- `../Timeous/Services/KeychainService.swift`
- `../Timeous/Services/EventKitService.swift`
- `../Timeous/Services/AITaskAnalyzer.swift`
- `../Timeous/Services/AdaptiveLearner.swift`
- `../Timeous/Services/SchedulingEngine.swift`
- `../Timeous/Services/FocusSessionManager.swift`

**Rule:** Never add `import AppKit` or `import UIKit` to any shared file above! Use pure `Foundation`, `SwiftUI`, `CoreGraphics`, `EventKit`, `Security`, and `SwiftData`.

### Standard Commands

```bash
# Regenerate iOS Xcode project after adding/removing files
cd iOS && xcodegen generate

# Verify iOS Simulator build (no signing required)
cd iOS && xcodebuild -project TimeousiOS.xcodeproj -scheme TimeousiOS -destination 'generic/platform=iOS Simulator' build

# Verify iOS Device build (compile check without signing)
cd iOS && xcodebuild -project TimeousiOS.xcodeproj -scheme TimeousiOS -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build

# Run shared core unit tests (hosted in root macOS project)
cd .. && xcodebuild -project Timeous.xcodeproj -scheme Timeous -destination 'platform=macOS,arch=arm64' test
```

---

## 2. Cross-Device Coexistence Invariants (Mac ↔ iPhone/iPad)

1. **Single shared iCloud `"Timeous"` calendar:** `EventKitService.ensureTimeousCalendar(...)` ALWAYS checks existing writable CalDAV/iCloud calendars matching `timeousCalendarName` first before creating a new calendar.
2. **Foreign-slot hydration:** `EventKitService.reconcile(...)` parses `timeous://` URLs on live `"Timeous"` calendar events and populates `report.hydratedRemoteSlots` for any slot created on another device. Both `AppState` (macOS) and `iOSAppState` (iOS) MUST insert hydrated slots into local `SwiftData` so neither device double-schedules a reminder.
3. **Separate Keychain service:** `iOSAppState` uses `KeychainService(service: "com.timeous.ios.ai", ...)` so credentials stay cleanly isolated per platform.
4. **Local notifications default OFF:** `RoutineProfile.iosLocalNotificationsEnabled` defaults to `false` so iOS does not duplicate macOS floating nudges.
5. **Hard calendar-ID write guard & strict read-only Reminders:** All EventKit writes go through `EventKitService.verifyCalendarWriteAllowed(...)`, and `completeReminder(...)` respects `profile.strictReadOnlyReminders`.
6. **Foreground refresh on scene activation:** `TimeousiOSApp` triggers `refreshAll(triggerAI: false, showSyncReport: false)` whenever `scenePhase == .active` so blocks newly scheduled on macOS appear immediately when opening Timeous on iPhone/iPad.

---

## 3. iOS File Map

| Path | Responsibility |
|---|---|
| `iOS/project.yml` | XcodeGen specification (`iOS 17.0+`, shared core + iOS UI) |
| `iOS/TimeousiOS/App/TimeousiOSApp.swift` | `@main` entry, `ModelContainer`, `scenePhase` sync, `timeous://` `.onOpenURL` |
| `iOS/TimeousiOS/App/iOSAppState.swift` | `@MainActor` iOS coordinator (EventKit hydration, AI, scheduling, focus, local notifications) |
| `iOS/TimeousiOS/Services/LocalNotificationService.swift` | Opt-in `UNUserNotificationCenter` scheduler for upcoming blocks & Focus Timer completion |
| `iOS/TimeousiOS/Views/RootNavigationView.swift` | Adaptive shell (`TabView` for compact iPhone, `NavigationSplitView` for regular iPad) |
| `iOS/TimeousiOS/Views/Calendar/iOSCalendarView.swift` | Day / 3D / Week / Month / 30-Day Agenda + horizontal `DragGesture` + ghost proposals + slot action sheet |
| `iOS/TimeousiOS/Views/Tasks/iOSTasksView.swift` | Searchable, sortable Reminders list + `iOSTaskInspectorView` (edit/lock/split/schedule) |
| `iOS/TimeousiOS/Views/Habits/iOSHabitsView.swift` | Timeful-style weekly habits + progress rings + Add sheet |
| `iOS/TimeousiOS/Views/Focus/iOSFocusView.swift` | Live Focus Timer + Open Slot Right Now card + 5m–1h snooze + insights |
| `iOS/TimeousiOS/Views/Onboarding/iOSOnboardingView.swift` | 4-step iOS onboarding wizard |
| `iOS/TimeousiOS/Views/Settings/iOSSettingsView.swift` | Appearance, Mac+iOS Coexistence, Safety Guards, Sources, Editable Routines/Work Hours, AI Provider, Learning |
| `iOS/TimeousiOS/Resources/` | `Info.plist`, `PrivacyInfo.xcprivacy`, `Assets.xcassets` (`1024×1024` universal `AppIcon` + `AccentColor`) |
