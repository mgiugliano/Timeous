# Installation, Local Development & Mac App Store Release Guide

This guide covers installing **Timeous** on your Mac, configuring local development tooling, diagnosing macOS permission quirks, and preparing a build for TestFlight or the Mac App Store.

---

## 1. Local Installation (End Users Building From Source)

### Prerequisites
- macOS 15.0 or later
- Xcode 16+ (with macOS Command Line Tools configured via `xcode-select -s /Applications/Xcode.app`)

### Method 1: Launch Directly From Xcode
```bash
cd Timeous
open Timeous.xcodeproj
```
Select the **Timeous** scheme → **My Mac** → press **⌘R**.

### Method 2: Build a Standalone Release `.app` and Copy to `/Applications`
```bash
cd Timeous

# Apple Silicon (use arch=x86_64 on Intel Macs)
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

> **Note on ad-hoc signing:** By default, `project.yml` uses `CODE_SIGN_IDENTITY: "-"` (local ad-hoc signing) so anyone can build and run immediately without an Apple Developer account. macOS Keychain prompts or TCC permissions may re-prompt after rebuilding an ad-hoc signed binary because the code signature CDHash changes on each build. To preserve Keychain/TCC grants across rebuilds during daily development, select your free personal **Apple Development** signing team in Xcode (**Target → Signing & Capabilities → Team**).

---

## 2. Regenerating the Xcode Project & Running Tests

If you edit `project.yml` or add/remove `.swift` source files:

```bash
# Install XcodeGen once if needed
brew install xcodegen

# Regenerate Timeous.xcodeproj
cd Timeous
xcodegen generate

# Run unit tests
xcodebuild -project Timeous.xcodeproj -scheme Timeous -destination 'platform=macOS,arch=arm64' test
```

### Verify Embedded Sandbox Entitlements & Privacy Manifest
```bash
codesign -d --entitlements - ./build/Build/Products/Release/Timeous.app
ls -la ./build/Build/Products/Release/Timeous.app/Contents/Resources/PrivacyInfo.xcprivacy
```

Expected entitlements:
- `com.apple.security.app-sandbox = true`
- `com.apple.security.network.client = true`
- `com.apple.security.personal-information.calendars = true`

---

## 3. Resetting Permissions or Local Data During Testing

### Reset Calendar & Reminders TCC Prompts
If you want to test the first-run permission dialog again:
```bash
tccutil reset Calendar com.timeous.app
tccutil reset Reminders com.timeous.app
```

### Reset SwiftData Store (Fresh Onboarding)
Because Timeous is sandboxed, its local SwiftData database lives inside its sandbox container:
```text
~/Library/Containers/com.timeous.app/Data/Library/Application Support/
```
Quit Timeous, move `default.store*` to Trash, and relaunch to re-enter the Onboarding wizard. (Your Apple Calendars and Apple Reminders are never affected.)

---

## 4. Preparing for TestFlight & Mac App Store Submission

Timeous was architected to be Mac App Store–compliant from day one. When you are ready to publish:

1. **Bundle Identifier & Team:**
   - Update `PRODUCT_BUNDLE_IDENTIFIER` in `project.yml` (currently `com.timeous.app`) to your registered reverse-DNS identifier in App Store Connect.
   - Remove `CODE_SIGN_IDENTITY: "-"` from `project.yml` and set `DEVELOPMENT_TEAM: <YOUR_TEAM_ID>` (or select your Apple Developer Team in Xcode's **Signing & Capabilities**).
   - Ensure `ENABLE_HARDENED_RUNTIME: YES` remains enabled (already set in `project.yml`).
2. **App Icon Artwork:**
   - Complete 16×16 through 1024×1024 PNG assets are already bundled in `Timeous/Resources/Assets.xcassets/AppIcon.appiconset/`.
3. **Privacy Manifest (`PrivacyInfo.xcprivacy`):**
   - Already bundled at `Timeous/Resources/PrivacyInfo.xcprivacy` declaring `NSPrivacyTracking = false`, no collected developer data, and `UserDefaults` (`CA92.1`).
   - Update App Store Connect App Privacy questionnaire to match: **Data Not Collected** (user data goes only to Apple's local EventKit store and, if opted in, directly to the user's own chosen AI endpoint).
4. **App Review Notes (Recommended Text for Submission):**
   - Explain that Timeous works completely offline without an API key via its built-in heuristic task estimator, and that the OpenAI-compatible AI provider in Settings is an optional BYOK enhancement.
   - Explain that Calendar & Reminders full access is required to consolidate free slots across user calendars and write non-destructive blocks to the dedicated `Timeous` calendar (and that Timeous enforces a hard calendar-ID write guard in code).
   - Explain that `NSAllowsArbitraryLoads` is enabled solely so users connecting to arbitrary self-hosted OpenAI-compatible servers over localhost, private LAN, or Tailscale (`100.64.0.0/10` CGNAT IPs, which macOS's `NSAllowsLocalNetworking` excludes) can reach plain-HTTP local servers. *(Tip: If you prefer strict ATS on the Mac App Store later, expose your Tailscale endpoint over HTTPS using `tailscale serve` and replace `NSAllowsArbitraryLoads` with `NSAllowsLocalNetworking`.)*
5. **Archive & Upload:**
   - In Xcode: **Product → Archive** → **Distribute App → App Store Connect**.
