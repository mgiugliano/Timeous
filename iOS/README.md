# Timeous for iPhone & iPad (`iOS/`)

The native **iOS 17+ / iPadOS 17+** companion to **Timeous for macOS**. Built in Swift 6, SwiftUI, EventKit, and SwiftData, it shares the exact same scheduling, AI enrichment, adaptive-learning, and safety-guard core as the Mac app while adding an adaptive touch-first interface designed specifically to **coexist without conflicts** alongside your Mac.

> **For developers and future AI agents:** See [AGENTS.md](AGENTS.md) for codebase invariants and build commands, [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for cross-device hydration & notification mechanics, and [docs/INSTALL_AND_RELEASE.md](docs/INSTALL_AND_RELEASE.md) for iPhone/iPad deployment, TestFlight, and iOS App Store submission.

---

## Why It Never Conflicts With Timeous for macOS

- **One shared iCloud `Timeous` calendar:** On first launch, iOS looks up your existing writable iCloud `"Timeous"` calendar before ever creating a new one—so Mac, iPhone, and iPad all read and write the exact same calendar.
- **Cross-device slot hydration (zero double-scheduling):** Every block written by Mac or iOS embeds `timeous://task?rid=<reminderExternalID>&slot=<slotUUID>` in its Calendar event URL. Whenever iOS (or macOS) syncs, it automatically imports blocks scheduled by your other devices and counts them toward each task's scheduled progress.
- **Idempotent early-completion cleanup:** Check off a Reminder on iPhone while away from your desk, and both iOS and macOS safely clean up any remaining future unstarted blocks without racing or throwing errors—while preserving past blocks for history.
- **Non-conflicting notifications:** Local iOS push notifications default to **OFF** (*In-App Only* mode) so your phone won't buzz while you're already receiving gentle nudges on your Mac. Flip them on anytime in **Settings → Mac + iOS Coexistence & Alerts** when travelling away from your Mac.
- **Strict safety guards:** Enforces the same **hard calendar-ID write guard** (never modifies any calendar except `"Timeous"`), never alters Apple Reminder notes, and includes the optional **Strictly read-only Reminders** toggle.

---

## Requirements

- **iPhone or iPad running iOS / iPadOS 17.0 or later**
- **Xcode 16+** on macOS to build and install to your device or simulator
- *(Optional)* **XcodeGen** (`brew install xcodegen`) if you add/remove files and regenerate `TimeousiOS.xcodeproj`
- *(Optional)* Any OpenAI-compatible AI endpoint (OpenAI, OpenRouter, Ollama, LM Studio, or a Tailscale/LAN server such as `http://100.x.x.x:8000/v1`)

---

## Installation

### Option A: One-Command CLI Sideload (No Xcode GUI Required)

Connect your iPhone or iPad via USB (or over Wi-Fi once paired), unlock it, and run:

```bash
cd Timeous
./iOS/scripts/deploy_ios.sh
```

The script automatically detects your connected iPhone/iPad and Apple Development Team from your Keychain, builds and signs `Timeous.app` (using `-allowProvisioningUpdates`), installs it with `xcrun devicectl`, and launches it directly on your device.

Useful flags:
```bash
# List connected devices and detected signing team
./iOS/scripts/deploy_ios.sh --list

# Pick a specific device or custom bundle ID (if com.timeous.ios is taken)
./iOS/scripts/deploy_ios.sh --device "iPhone 14" --bundle-id com.yourname.timeous.ios

# Persist your personal defaults locally without committing them (gitignored):
# Create iOS/.env.local with:
#   DEVELOPMENT_TEAM=YOURTEAMID
#   PRODUCT_BUNDLE_IDENTIFIER=com.yourname.timeous.ios
```

### Option B: Run on Your iPhone or iPad via Xcode

1. Clone the repository and open the iOS Xcode project:
   ```bash
   git clone https://github.com/mgiugliano/Timeous.git
   cd Timeous/iOS
   open TimeousiOS.xcodeproj
   ```
2. Select the **TimeousiOS** target → **Signing & Capabilities** → select your **Apple Development Team** (free Apple ID or paid Developer Program).
3. Connect your iPhone or iPad (or choose a Simulator), select it in the destination bar, and press **⌘R**.

### Build From the Terminal (Simulator / Generic iOS)

```bash
cd Timeous/iOS

# Simulator build verification
xcodebuild -project TimeousiOS.xcodeproj -scheme TimeousiOS -destination 'generic/platform=iOS Simulator' build

# Device build verification (requires signing team for archiving/installation)
xcodebuild -project TimeousiOS.xcodeproj -scheme TimeousiOS -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

For TestFlight, App Store Connect, and device provisioning steps, see [docs/INSTALL_AND_RELEASE.md](docs/INSTALL_AND_RELEASE.md).

---

## Guided Tutorial: Using Timeous on iPhone & iPad

### 1. First Launch & Mac Sync Check
1. Tap **Grant Calendar & Reminders Access** in the onboarding wizard.
   - *Note:* Just like macOS, iOS EventKit has no read-only or per-calendar permission tier, so iOS asks for Full Access—while Timeous enforces its hard calendar-ID guard in code.
2. Select the same **Busy Calendars** and **Watched Reminders Lists** you use on your Mac.
3. Choose your **Peak Focus Style**, awake hours, and (optionally) enter your OpenAI-compatible API details (for example, your Tailscale Mac Mini server `http://100.x.x.x:8000/v1`—remember to enable Tailscale on your iPhone/iPad too!).
4. Tap **Finish & Start**. If you already scheduled blocks on your Mac, open the **Calendar** tab—they appear immediately!

### 2. Navigating the Adaptive Interface
- **On iPhone:** Use the 5 bottom tabs: **Calendar**, **Tasks**, **Focus**, **Habits**, and **Settings**.
- **On iPad:** Timeous automatically switches to a spacious **side-by-side split view**, keeping your Tasks / Focus / Habits / Settings sidebar alongside your live Calendar canvas.

### 3. Multi-View Calendar & Swipe Gestures
1. Switch between **Day**, **3D (3 Days)**, **Week**, **Month**, and **Agenda (30 days)** at the top of the Calendar tab.
2. **Swipe left or right** anywhere on the calendar to move forward or backward in time.
3. In **Month** view, tap any date cell to zoom straight into **Day** view for that date.
4. Tap the **wand (`✨`)** button in the top-right bar to run **Plan Ahead** for **1, 3, 5, 7, 14, or 30 days**. Dashed ghost blocks appear for review—tap individual **✓ / ✕** buttons or **Commit All**.
5. Tap any blue/coral **Timeous** block to open its quick-action sheet: **Start Focus Timer**, **Move +30m**, **Extend +15m**, **Open Task Inspector**, or **Unschedule (Keep Reminder)**.

### 4. Sorting, Splitting & Inspecting Reminders
1. Open the **Tasks** tab. Tap **`⇅`** to sort by **Priority / Urgency**, **Deadline**, **Reminders List**, **Duration (Shortest / Longest)**, or **Title (A–Z)**.
2. Tap any Reminder to open the **Task Inspector**:
   - Adjust duration, splittability, preferred chunk size, priority, energy, preferred time, and tags (manual edits automatically lock against AI overwrites).
   - Under **Schedule / Split onto Calendar**, pick a start time and **1–4 slots** to split a big task across open gaps immediately.

### 5. Focus Timer & Open-Slot Suggestions
1. Open the **Focus** tab whenever you have an unexpected pocket of free time.
2. Timeous displays your live open gap (e.g., *"45m free until 15:00"*) and the best fitting task or habit:
   - Tap **Start Now** to commit the block to your iCloud `Timeous` calendar and launch the live countdown (with a lock-screen completion alert!).
   - Tap **Next** for another suggestion, or **Snooze (`5m / 10m / 15m / 30m / 1h`)**.
3. While a Focus Timer is running, use **Pause / Resume**, **+15m**, **Complete Task** (hidden if *Strictly read-only Reminders* is enabled), **Block Done**, or **Reschedule Rest**.

### 6. Customizing Routines, Themes & Coexistence
- **Themes:** Switch between **System**, **Light**, and **Dark** in **Settings → Appearance**.
- **Editable Lunch & Exercise Windows:** In **Settings → Daily Rhythm & Protected Windows**, tap **Lunch** or **Sports / Exercise** to edit its name, hours, active weekdays, and category tag—or tap **Add Protected Routine Block…** and configure **Work Hours (Mon–Sun)**.
- **Mac + iOS Coexistence:** Leave **Enable local iOS notifications** OFF while at your desk with Timeous for macOS running; turn it ON when travelling without your Mac.
