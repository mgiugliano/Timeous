# Timeous

**Timeous** is a native macOS smart time-blocker and proactive scheduler inspired by the classic iOS app **Timeful** (created by Dan Ariely, Yoav Shoham, and Jacob Bank). It bridges your existing **Apple Calendars** and **Apple Reminders** into a calm, Mac App Store–ready workspace that:

- Consolidates every calendar configured in macOS Calendar (iCloud, Google, Exchange, CalDAV) to discover real open time slots.
- Analyzes your Apple Reminders with any user-configured **OpenAI-compatible AI API** (or a built-in offline estimator) to infer realistic duration, splittability, priority, energy level, and tags—without ever sending calendar event titles.
- Schedules tasks onto a dedicated **`Timeous`** calendar **without deleting or modifying your original Reminders**.
- Subdivides long tasks across multiple open slots automatically or on demand.
- Gently awakens with a non-intrusive floating card when you are actively at your Mac and a free calendar gap opens up.
- Tracks Timeful-style flexible recurring **Habits** and adapts over time to when you actually get things done.

> **iPhone & iPad companion app:** See [iOS/README.md](iOS/README.md) for the native **iOS 17+ / iPadOS 17+** app designed to coexist conflict-free with macOS over your shared iCloud `Timeous` calendar.
>
> **For developers and future AI agents:** See [AGENTS.md](AGENTS.md) for codebase invariants and build rules, [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for deep technical internals, and [docs/INSTALL_AND_RELEASE.md](docs/INSTALL_AND_RELEASE.md) for packaging, troubleshooting, and Mac App Store submission.

---

## Table of Contents

1. [Requirements](#requirements)
2. [Installation](#installation)
3. [Configuring Your AI Provider](#configuring-your-ai-provider)
4. [Guided Tutorial: Getting the Most Out of Timeous](#guided-tutorial-getting-the-most-out-of-timeous)
   - [Part 1: First-Run Setup (5 Minutes)](#part-1-first-run-setup-5-minutes)
   - [Part 2: Monday-Morning "Plan Ahead"](#part-2-monday-morning-plan-ahead)
   - [Part 3: Splitting a Long Task Across Multiple Slots](#part-3-splitting-a-long-task-across-multiple-slots)
   - [Part 4: Proactive "Free Slot Now" Nudges & Menu Bar Focus Timer](#part-4-proactive-free-slot-now-nudges--menu-bar-focus-timer)
   - [Part 5: Building Timeful-Style Recurring Habits](#part-5-building-timeful-style-recurring-habits)
   - [Part 6: Seamless Bi-Directional Sync with Apple Calendar & Reminders](#part-6-seamless-bi-directional-sync-with-apple-calendar--reminders)
   - [Part 7: Reviewing What Timeous Has Learned](#part-7-reviewing-what-timeous-has-learned)
5. [Keyboard Shortcuts](#keyboard-shortcuts)
6. [Privacy & Security Guarantees](#privacy--security-guarantees)
7. [Troubleshooting & FAQ](#troubleshooting--faq)

---

## Requirements

- **macOS 15.0 (Sequoia) or later** (Apple Silicon or Intel)
- **Xcode 16+** (to build locally from source)
- *(Optional)* **XcodeGen** (`brew install xcodegen`) — only required if you add or remove Swift files and regenerate `Timeous.xcodeproj`
- *(Optional)* An API key or local server supporting the **OpenAI Chat Completions** standard (`/v1/chat/completions`), such as OpenAI, OpenRouter, Ollama, or LM Studio. Timeous also works fully offline using its built-in heuristic estimator.

---

## Installation

### Option A: Open and Run in Xcode (Fastest)

1. Clone the repository and open the project in Xcode:
   ```bash
   git clone https://github.com/mgiugliano/Timeous.git
   cd Timeous
   open Timeous.xcodeproj
   ```
2. Select the **Timeous** scheme and **My Mac** as the run destination.
3. Press **⌘R** to build and launch Timeous.

### Option B: Build & Install into `/Applications` via Terminal

```bash
cd Timeous

xcodebuild \
  -project Timeous.xcodeproj \
  -scheme Timeous \
  -configuration Release \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath ./build \
  build

cp -R ./build/Build/Products/Release/Timeous.app /Applications/
open /Applications/Timeous.app
```

*(On Intel Macs, replace `arch=arm64` with `arch=x86_64`.)*

### Option C: Run the Automated Test Suite

```bash
cd Timeous
xcodebuild -project Timeous.xcodeproj -scheme Timeous -destination 'platform=macOS,arch=arm64' test
```

For full signing, TCC permission reset instructions, and Mac App Store archival steps, see [docs/INSTALL_AND_RELEASE.md](docs/INSTALL_AND_RELEASE.md).

---

## Configuring Your AI Provider

Timeous uses any **OpenAI-compatible** endpoint to estimate each Reminder's duration, splittability, chunk sizes, priority score (`1–100`), cognitive energy (`Deep Focus`, `Steady`, `Light Admin`, `Errand / Personal`), preferred time of day, and tags.

Open **Timeous → Settings… (`⌘,`) → AI Provider** (or configure it during Step 4 of Onboarding):

| Provider | Base URL | Example Model | API Key Needed? |
|---|---|---|---|
| **OpenAI** | `https://api.openai.com/v1` | `gpt-4o-mini` or `gpt-4.1-mini` | Yes (stored in macOS Keychain) |
| **OpenRouter** | `https://openrouter.ai/api/v1` | `openai/gpt-4o-mini` | Yes (stored in macOS Keychain) |
| **Ollama (Local)** | `http://localhost:11434/v1` | `llama3.2` or `qwen2.5:7b` | No (leave blank) |
| **LM Studio (Local)** | `http://localhost:1234/v1` | Your loaded model ID | No (leave blank) |
| **Tailscale / LAN Server** | `http://100.x.x.x:8000/v1` | Your served model ID | Optional (sent if set) |
| **Custom Compatible** | `https://your-host/v1` | Your model ID | Optional |

Click **Test Connection** to verify credentials immediately, and optionally add a **Context Hint** (for example: *"Tasks in 'Lab' are deep-focus research; tasks in 'Home' belong on evenings or weekends"*) to personalize assessments.

---

## Guided Tutorial: Getting the Most Out of Timeous

Follow this walkthrough to experience every core workflow in Timeous.

### Part 1: First-Run Setup (5 Minutes)

1. **Launch Timeous.** You'll notice two places Timeous lives:
   - The **Timeous Planner** window (your full calendar + reminders workspace).
   - The **Timeous icon** in the macOS **menu bar** (your always-on-hand Focus Timer and free-slot companion).
2. **Step 1 — Grant Access:** In the Welcome wizard, click **Grant Calendar & Reminders Access**. macOS will ask for full access to Calendars and Reminders. Once granted, Timeous automatically creates a dedicated **`Timeous`** calendar in your preferred writable account (iCloud first, so scheduled blocks sync to your iPhone and iPad too).
3. **Step 2 — Pick Your Sources:**
   - Under **Calendars (Busy / Free)**, check every calendar that represents real busy time (Work, Personal, Shared Team, Google, Exchange). Timeous merges overlapping events across all of them so it never double-books you.
   - Under **Reminders Lists to Watch**, check the lists you want Timeous to schedule from (e.g., `Work`, `Research`, `Personal`).
   - *(Tip: Later in **Settings → Calendars & Lists**, you can assign each Reminder list a domain—**Work Hours**, **Personal / Off-Hours**, or **Anytime**—so work tasks stay inside your workday and home tasks stay outside it.)*
4. **Step 3 — Set Your Rhythm:**
   - Choose your **Peak Focus Style**: *Morning Person*, *Balanced*, or *Afternoon / Evening Peak*. Timeous places `Deep Focus` tasks during your peak hours and `Light Admin` tasks during natural energy dips.
   - Adjust **Day starts / Day ends**, **Buffer around meetings** (default `10m` breathing room before and after every meeting), and **Min free slot** (default `25m`).
   - Verify **Automatically delete remaining future Timeous blocks when I check off a Reminder early** is checked (on by default).
   - Protected blocks for **Lunch (`12:30–13:30`)** and **Sports / Exercise (`18:00–19:15`, Mon/Wed/Fri)** are pre-configured and editable anytime in **Settings → Routines**.
5. **Step 4 — AI Provider (Optional):** Enter your OpenAI-compatible Base URL, Model, and API Key, click **Test Connection**, and click **Finish & Open Planner**.

---

### Part 2: Monday-Morning "Plan Ahead"

Imagine sitting down on Monday morning with 12 items in Apple Reminders and a week full of scattered meetings.

1. In the left **Tasks** sidebar, review your imported Reminders. If your AI provider is configured, Timeous automatically assesses new or edited items (you'll see a small duration pill like `1h 30m`, an energy icon, and a priority badge like `P88`). You can also click **AI Assess** (sparkle icon) in the toolbar at any time.
2. Click **Plan Ahead** (`⇧⌘P`) in the top toolbar—or click the small dropdown arrow beside it to pick **Plan Today (1d)**, **Next 3 Days**, **Work Week (5d)**, **Full Week (7d)**, **Next 14 Days**, or **Next 30 Days**.
   - Switch between **Day**, **3 Days**, **5 Days**, **Week**, **Month**, and **30-Day Agenda** views in the toolbar, and swipe horizontally with two fingers on your trackpad or Magic Mouse to move forward and backward in time.
   - Use the **Sort (`⇅`)** button next to the sidebar filter to order reminders by **Priority / Urgency**, **Deadline**, **Reminders List**, **Duration**, or **Title**.
3. Timeous runs its local scheduling engine across all consolidated free slots and renders **dashed ghost proposals** directly on the timeline—nothing has been written to Apple Calendar yet.
4. Inspect the proposals:
   - Each ghost card shows *why* Timeous picked that slot (e.g., *"Due within 24h • Matches your morning peak"*).
   - Click the green **✓** on an individual ghost card to accept just that block, or **✕** to dismiss it.
   - When you're happy with the plan, click **Commit All** in the top review banner.
5. Timeous writes every accepted block to your dedicated **`Timeous`** calendar. Open Apple Calendar—your week is now cleanly time-blocked, while every single item remains safely in Apple Reminders!

---

### Part 3: Splitting a Long Task Across Multiple Slots

Suppose you have a Reminder called **"Write Grant Proposal"** that needs 3 hours, but your calendar only has scattered 60-minute gaps.

1. **Automatic Splitting:** Click the task in the left sidebar to open the **Task Inspector** on the right. Notice:
   - **Estimated Duration:** `3h` (you can tap quick presets `25m / 45m / 60m / 90m / 2h / 3h` or fine-tune in 5-minute steps).
   - **Allow splitting across multiple slots:** Enabled (`Preferred chunk: 60m`, `Min chunk: 30m`).
   - Whenever you edit a field manually, Timeous sets **Lock manual edits** so future automatic AI refreshes won't overwrite your judgment.
   - When you run **Plan Ahead**, Timeous automatically breaks the 3-hour task into three unfragmented 60-minute blocks labeled `(1/3)`, `(2/3)`, and `(3/3)` across your best open slots.
2. **Manual Splitting:** In the Inspector's **Quick Schedule / Split** section:
   - Choose when you'd like the first session to start.
   - Pick **Subdivide into: `2 slots`, `3 slots`, or `4 slots`**.
   - Click **Split into 3 × ~1h**. Timeous places Part 1 at your chosen time and automatically slots Parts 2 and 3 into the next optimal free gaps!
3. **Drag-and-Drop:** You can also drag any Reminder directly from the left sidebar and drop it onto any day and hour on the timeline. Once placed, drag any `Timeous` block vertically to shift it in 15-minute increments, or right-click it to **Extend +15 min**, **Shorten -15 min**, **Start Focus Timer**, or **Unschedule (Keep Reminder)**.

---

### Part 4: Proactive "Free Slot Now" Nudges & Menu Bar Focus Timer

Timeous doesn't just plan ahead—it watches for unexpected open gaps while you're working at your Mac.

1. **How Automatic Awakening Works:** Every minute, Timeous quietly checks five gates:
   - Your Mac is awake, unlocked, and you've moved the mouse or typed recently (within your idle threshold, default 5 minutes).
   - Another app isn't occupying fullscreen (e.g., a video call or Keynote presentation, when fullscreen suppression is enabled).
   - No Focus Timer is currently running.
   - Your consolidated calendars show an open gap right now of at least your minimum slot length (default `25m`).
   - Your nudge cooldown (default `35m`) hasn't been triggered.
2. **When a Gap Opens:** A subtle, non-activating card floats near the top-right corner of your screen without stealing keyboard focus:
   - *"Open Slot Detected — 50m free until 11:00"*
   - Displays the highest-ranked task (or first chunk of a splittable task) that fits right now.
   - Choose:
     - **Start Now:** Immediately schedules the block on your `Timeous` calendar and starts the live Focus Timer in the menu bar (`44:59`).
     - **Next:** Cycles to the next best option (and teaches Timeous you didn't want that first suggestion at this hour).
     - **Later → Snooze 30m / 1h / Open Planner:** Pauses nudges quietly.
3. **Try It Immediately:** Press **`⇧⌘K`** (or click **Suggest Now** in the toolbar, or **Settings → Nudges → Preview Floating Nudge Now**) to preview a live free-slot nudge anytime!
4. **Using the Menu Bar Focus Timer:** Click the Timeous countdown in your menu bar to:
   - **Pause / Resume** (automatically shifts the planned end time so pause time isn't lost).
   - **+15m** (extends both the countdown and the linked Calendar event).
   - **Complete Task** (marks the Apple Reminder completed *and* automatically cleans up any remaining future unstarted blocks for that task!).
   - **Block Done** (finishes this work session while keeping the Apple Reminder open for future chunks).
   - **Reschedule Rest** (if you get interrupted early, truncates the current block to `now` and automatically schedules the remaining minutes into the next best free slot!).

---

### Part 5: Building Timeful-Style Recurring Habits

Just like Timeful's heart-icon habits, Timeous helps protect recurring goals (exercise, reading, mindfulness, weekly reviews) from getting crowded out by meetings.

1. Switch the left sidebar tab from **Tasks** to **Habits**.
2. Click one of the starter habits (e.g., **Exercise / Run — 3×/week • 45m • Evening**) or click **`+`** to create your own.
3. **Pro Tip — Matching Protected Routine Windows:** Give your habit a **Routine window tag** matching one of your Protected Blocks in **Settings → Routines** (for example, `sports` matches your protected `Sports / Exercise 18:00–19:15` window; `lunch` matches your `Lunch` window).
   - Regular work tasks stay *out* of your Sports window.
   - Your `#sports` habit gets a strong scoring bonus to slide *right into* your Sports window—spaced across distinct days of the week!
4. Watch the circular progress ring fill up as weekly sessions are scheduled and completed.

---

### Part 6: Seamless Bi-Directional Sync with Apple Calendar & Reminders

Timeous is designed to feel like a native extension of Apple Calendar and Apple Reminders:

- **Your Reminders stay intact:** Timeous never deletes a Reminder when scheduling it and never appends clutter to your Reminder's `notes` field.
- **Edit in Apple Calendar:** Open Apple Calendar on your Mac or iPhone and drag a `Timeous` block to a different hour, or resize it. Timeous listens to `.EKEventStoreChanged`, updates its internal schedule, and records a *moved* signal so it learns your preferred hour!
- **Delete in Apple Calendar:** Delete a `Timeous` event directly in Apple Calendar, and Timeous immediately returns those minutes to the Reminder's unscheduled pool.
- **Deep-Link Back to Timeous:** Every `Timeous` calendar event includes a clickable `timeous://` link in its URL field—clicking it in Apple Calendar jumps straight to that task in the Timeous Inspector.
- **Check Off Early on iPhone or Mac:** Complete a Reminder in Apple Reminders before all its scheduled chunks have occurred. Timeous detects the completion on sync and **automatically deletes remaining future unstarted blocks** in your `Timeous` calendar (while keeping past completed blocks as history). You can toggle this behavior anytime in **Settings → General**.

---

### Part 7: Reviewing What Timeous Has Learned

Open the **Insights** tab in the Planner sidebar (or **Settings → Learning**) to see plain-English summaries of the patterns Timeous has learned from your behavior—for example:
- *"You thrive on Deep Focus tasks around 09:00–11:00."*
- *"You usually defer Deep Focus tasks around 14:00–16:00."*

All behavioral data stays 100% local on your Mac and can be reset with one click in **Settings → Learning**.

---

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⇧⌘P` | Run **Plan Ahead** (generate ghost proposals) |
| `⌘R` | Sync Apple Calendars & Reminders |
| `⇧⌘K` | **Suggest Now** (evaluate current free slot & show Nudge HUD) |
| `⌘,` | Open Settings |

---

## Privacy & Security Guarantees

- **100% Local Scheduling & Learning:** Free-slot consolidation, splitting, habit placement, and adaptive learning run entirely on your Mac using local `SwiftData` storage.
- **Minimal AI Data Exposure:** If you enable an OpenAI-compatible AI provider, Timeous sends **only** Reminder title, notes (truncated to 400 chars), list name, due date, and Apple priority. Calendar event titles, attendees, and locations are **never** sent.
- **Keychain Protection:** Your API key is stored encrypted in macOS Keychain (`Security.framework`), never in `UserDefaults` or plain text files.
- **App Sandbox & Strict Write Safety:** No Accessibility, Screen Recording, or Input Monitoring permissions are ever requested. Because macOS EventKit does not offer an OS-level read-only or per-calendar permission tier, Timeous must request Full Access to read busy slots and Reminders—but enforces a **hard calendar-ID write guard** in code so it can never edit or delete events on any calendar other than its dedicated **`Timeous`** calendar, plus an optional **Strictly read-only Reminders** toggle in **Settings → General**.

---

## Troubleshooting & FAQ

- **Calendars or Reminders don't appear:** Open **System Settings → Privacy & Security → Calendars** and **Reminders**, verify **Timeous** is allowed, then press `⌘R` in Timeous.
- **"No writable Calendar account" error:** Ensure at least one writable calendar account (iCloud, CalDAV, or "On My Mac") is enabled in Apple Calendar.
- **Local Ollama / LM Studio connection fails:** Make sure the local server is running (`ollama serve`) and that the Base URL includes `/v1` (e.g., `http://localhost:11434/v1`). Plain HTTP on `localhost` is explicitly permitted via `NSAllowsLocalNetworking`.
- **Nudges aren't appearing automatically:** Check **Settings → Nudges** to confirm nudges are enabled, not currently paused, you have an open calendar gap ≥ minimum slot length, and you aren't currently running a Focus Timer or in a fullscreen app.
- **Want Timeous to launch automatically?** Enable **Settings → General → Launch Timeous automatically at login** (powered by Apple's `SMAppService`).
