# Installation, Device Deployment & iOS App Store Release Guide

This guide covers building and installing **Timeous for iPhone & iPad (`iOS/`)**, configuring Xcode signing for physical devices, testing with Tailscale/LAN AI servers, and submitting to TestFlight and the iOS App Store.

---

## 1. Prerequisites

- **macOS** with **Xcode 16+** (verified with Xcode 27.3 / `iOS 27.3` SDK)
- **iPhone or iPad** running **iOS / iPadOS 17.0+**
- *(Optional)* **XcodeGen** (`brew install xcodegen`) if you modify `iOS/project.yml` or add/remove Swift files

---

## 2. Installing on Your Own iPhone or iPad

### Fast CLI Sideload (No Xcode GUI)

```bash
cd Timeous
./iOS/scripts/deploy_ios.sh --list   # verify device & signing team
./iOS/scripts/deploy_ios.sh          # build, sign, install & launch
```

If `com.timeous.ios` is unavailable for your Apple ID, pass `--bundle-id com.yourname.timeous.ios` (or save `PRODUCT_BUNDLE_IDENTIFIER=com.yourname.timeous.ios` in `iOS/.env.local`, which is `.gitignore`d).

### Via Xcode GUI

1. Open the iOS Xcode project:
   ```bash
   cd Timeous/iOS
   open TimeousiOS.xcodeproj
   ```
2. Click the **TimeousiOS** project in the Project Navigator → select the **TimeousiOS** target → **Signing & Capabilities**.
3. Check **Automatically manage signing** and pick your **Team** (your free Apple ID personal team works for local device testing; a paid Apple Developer Program team is required for TestFlight / App Store).
4. If Xcode reports that `com.timeous.ios` is already taken globally, change **Bundle Identifier** to your own unique reverse-DNS identifier (e.g., `com.yourname.timeous.ios`).
5. Connect your iPhone or iPad via USB (or Wi-Fi debugging), enable **Developer Mode** on the device (**Settings → Privacy & Security → Developer Mode**), select your device in Xcode's destination picker, and press **⌘R**.
6. On first launch with a free Apple ID, trust your developer certificate in iOS **Settings → General → VPN & Device Management**.

---

## 3. Terminal Build & Project Regeneration

```bash
cd Timeous/iOS

# Regenerate TimeousiOS.xcodeproj from project.yml
xcodegen generate

# Verify compilation for iOS Simulator
xcodebuild \
  -project TimeousiOS.xcodeproj \
  -scheme TimeousiOS \
  -destination 'generic/platform=iOS Simulator' \
  build

# Verify compilation for physical iOS devices (unsigned compile check)
xcodebuild \
  -project TimeousiOS.xcodeproj \
  -scheme TimeousiOS \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

Because `TimeousiOS` shares its entire core engine (`Models/` and `Services/`) with the macOS app, run the core unit test suite from the repository root whenever modifying shared files:

```bash
cd Timeous
xcodebuild -project Timeous.xcodeproj -scheme Timeous -destination 'platform=macOS,arch=arm64' test
```

---

## 4. Connecting iPhone/iPad to a Tailscale or LAN AI Server

- `iOS/TimeousiOS/Resources/Info.plist` includes `NSAllowsArbitraryLoads = true` so your iPhone/iPad can reach plain-HTTP OpenAI-compatible servers on Tailscale (`http://100.x.x.x:8000/v1`) or your home LAN (`http://192.168.x.x:11434/v1`).
- Make sure the **Tailscale** app is installed and connected on your iPhone/iPad when targeting a `100.x.x.x` address.
- Your API key is stored in the **iOS Keychain** (`com.timeous.ios.ai`) and is never written to SwiftData or iCloud backups in plain text.

---

## 5. TestFlight & iOS App Store Submission Checklist

1. **Bundle Identifier & Signing:** Set your registered App Store Connect Bundle ID and `DEVELOPMENT_TEAM` in `iOS/project.yml` (then re-run `xcodegen generate`).
2. **Universal App Icon:** A 1024×1024 universal PNG is already bundled at `iOS/TimeousiOS/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`.
3. **Privacy Manifest (`PrivacyInfo.xcprivacy`):** Already bundled at `iOS/TimeousiOS/Resources/PrivacyInfo.xcprivacy` (`NSPrivacyTracking = false`, `UserDefaults` `CA92.1`). Set App Store Connect App Privacy to **Data Not Collected**.
4. **Permissions & App Review Notes:**
   - **Calendars & Reminders Full Access:** Explain that iOS EventKit offers no read-only tier, that Timeous reads calendars/reminders to compute consolidated free slots, and that a hard calendar-ID guard restricts all event writes exclusively to the dedicated `Timeous` calendar.
   - **Optional BYOK AI:** Note that Timeous delivers full scheduling functionality completely offline using its built-in heuristic estimator—an external OpenAI-compatible API key is optional.
   - **ATS (`NSAllowsArbitraryLoads`):** Explain that users may connect to arbitrary self-hosted local/LAN/Tailscale OpenAI-compatible endpoints (or switch to `tailscale serve` HTTPS + `NSAllowsLocalNetworking` for stricter ATS).
5. **Archive & Distribute:**
   - Select **Any iOS Device (arm64)** in Xcode → **Product → Archive** → **Distribute App → App Store Connect**.
