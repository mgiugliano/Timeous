#!/usr/bin/env bash
set -euo pipefail

# Timeous iOS / iPadOS One-Command CLI Sideload Script
# Builds, signs, installs, and launches Timeous on a connected iPhone or iPad
# using xcodebuild + xcrun devicectl — no Xcode GUI required.
#
# Usage:
#   ./iOS/scripts/deploy_ios.sh [options]
#
# Options:
#   --device <name|udid>     Target device name or UDID (auto-detected if 1 device is connected)
#   --team <TEAM_ID>         Apple Development Team ID (auto-detected from local Keychain if omitted)
#   --bundle-id <id>         Bundle identifier override (default: com.timeous.ios)
#   --config <Debug|Release> Build configuration (default: Release)
#   --no-launch              Install without launching the app
#   --list                   List connected iOS/iPadOS devices and detected signing team, then exit
#   -h, --help               Show this help

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$IOS_DIR/.." && pwd)"
PROJECT_PATH="$IOS_DIR/TimeousiOS.xcodeproj"
BUILD_DIR="$REPO_ROOT/build/ios-device-deploy"

# Optional gitignored local overrides (DEVELOPMENT_TEAM, PRODUCT_BUNDLE_IDENTIFIER, TIMEOUS_IOS_DEVICE)
if [[ -f "$IOS_DIR/.env.local" ]]; then
  # shellcheck disable=SC1091
  source "$IOS_DIR/.env.local"
fi

DEVICE_QUERY="${TIMEOUS_IOS_DEVICE:-}"
TEAM_ID="${DEVELOPMENT_TEAM:-}"
BUNDLE_ID="${PRODUCT_BUNDLE_IDENTIFIER:-com.timeous.ios}"
CONFIG="Release"
LAUNCH_APP=true
LIST_ONLY=false

usage() {
  sed -n '3,18p' "$0" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --device)
      DEVICE_QUERY="${2:-}"
      shift 2
      ;;
    --team)
      TEAM_ID="${2:-}"
      shift 2
      ;;
    --bundle-id)
      BUNDLE_ID="${2:-}"
      shift 2
      ;;
    --config)
      CONFIG="${2:-Release}"
      shift 2
      ;;
    --no-launch)
      LAUNCH_APP=false
      shift
      ;;
    --list)
      LIST_ONLY=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage
      exit 1
      ;;
  esac
done

detect_team_id() {
  # Extract the Organizational Unit (OU = Apple Team ID) from the first valid Apple Development certificate
  local cert_pem
  cert_pem="$(security find-certificate -c "Apple Development" -p 2>/dev/null || true)"
  if [[ -z "$cert_pem" ]]; then
    return 1
  fi
  echo "$cert_pem" | openssl x509 -noout -subject 2>/dev/null \
    | sed -n 's/.*OU=\([A-Z0-9]\{10\}\).*/\1/p' | head -n 1
}

if [[ -z "$TEAM_ID" ]]; then
  TEAM_ID="$(detect_team_id || true)"
fi

# Query connected physical iOS / iPadOS devices via devicectl
TMP_JSON="$(mktemp -t timeous_devices.XXXXXX.json)"
trap 'rm -f "$TMP_JSON"' EXIT

if ! xcrun devicectl list devices --json-output "$TMP_JSON" >/dev/null 2>&1; then
  echo "Error: 'xcrun devicectl' failed. Ensure Xcode Command Line Tools are installed." >&2
  exit 1
fi

if [[ "$LIST_ONLY" == true ]]; then
  echo "Detected Apple Development Team ID: ${TEAM_ID:-<none found in Keychain>}"
  echo "Bundle ID: $BUNDLE_ID"
  echo ""
  echo "Available iOS / iPadOS devices:"
  python3 - "$TMP_JSON" <<'PY'
import json, sys
with open(sys.argv[1]) as f:
    data = json.load(f)
devices = data.get("result", {}).get("devices", [])
found = False
for d in devices:
    hw = d.get("hardwareProperties", {})
    if hw.get("platform") != "iOS" or hw.get("reality") != "physical":
        continue
    found = True
    name = d.get("deviceProperties", {}).get("name", "Unknown")
    model = d.get("hardwareProperties", {}).get("marketingName", d.get("hardwareProperties", {}).get("productType", ""))
    os_ver = d.get("deviceProperties", {}).get("osVersionNumber", "?")
    udid = d.get("hardwareProperties", {}).get("udid", "")
    dev_id = d.get("identifier", "")
    conn = d.get("connectionProperties", {}).get("tunnelState", "unknown")
    pairing = d.get("connectionProperties", {}).get("pairingState", "unknown")
    print(f"  - {name} ({model}, iOS {os_ver}) | UDID: {udid} | state: {conn}/{pairing}")
if not found:
    print("  (No iPhone or iPad detected. Connect via USB, unlock, and tap Trust.)")
PY
  exit 0
fi

if [[ -z "$TEAM_ID" ]]; then
  echo "Error: Could not auto-detect an Apple Development Team ID from your Keychain." >&2
  echo "Pass --team <YOUR_10_CHAR_TEAM_ID> or sign in once in Xcode -> Settings -> Accounts." >&2
  exit 1
fi

# Resolve target device (returns: "<name>|<udid>|<devicectl_identifier>|<pairingState>")
RESOLVED="$(python3 - "$TMP_JSON" "$DEVICE_QUERY" <<'PY'
import json, sys
with open(sys.argv[1]) as f:
    data = json.load(f)
query = sys.argv[2].strip().lower()
devices = [
    d for d in data.get("result", {}).get("devices", [])
    if d.get("hardwareProperties", {}).get("platform") == "iOS"
    and d.get("hardwareProperties", {}).get("reality") == "physical"
]

def fmt(d):
    name = d.get("deviceProperties", {}).get("name", "Unknown")
    udid = d.get("hardwareProperties", {}).get("udid", "")
    ident = d.get("identifier", "")
    pairing = d.get("connectionProperties", {}).get("pairingState", "")
    tunnel = d.get("connectionProperties", {}).get("tunnelState", "")
    return f"{name}|{udid}|{ident}|{pairing}|{tunnel}"

if not devices:
    sys.exit(2)

if query:
    matches = [
        d for d in devices
        if query in d.get("deviceProperties", {}).get("name", "").lower()
        or query == d.get("hardwareProperties", {}).get("udid", "").lower()
        or query == d.get("identifier", "").lower()
        or query in d.get("hardwareProperties", {}).get("marketingName", "").lower()
    ]
    if len(matches) == 1:
        print(fmt(matches[0]))
        sys.exit(0)
    elif len(matches) > 1:
        print("AMBIGUOUS:" + ", ".join(d.get("deviceProperties", {}).get("name", "?") for d in matches))
        sys.exit(3)
    else:
        sys.exit(4)

# Prefer currently connected/paired devices if multiple exist
connected = [
    d for d in devices
    if d.get("connectionProperties", {}).get("tunnelState") in ("connected", "available")
    or d.get("connectionProperties", {}).get("transportType") in ("wired", "localNetwork")
]
pool = connected if connected else devices
if len(pool) == 1:
    print(fmt(pool[0]))
    sys.exit(0)

print("AMBIGUOUS:" + ", ".join(d.get("deviceProperties", {}).get("name", "?") for d in pool))
sys.exit(3)
PY
)" || {
  rc=$?
  if [[ $rc -eq 2 ]]; then
    echo "Error: No iPhone or iPad detected." >&2
    echo "Connect your iPhone 14 via USB, unlock it, tap 'Trust This Computer', and re-run." >&2
  elif [[ $rc -eq 3 ]]; then
    echo "Error: Multiple iOS devices found (${RESOLVED#AMBIGUOUS:})." >&2
    echo "Re-run with --device \"<Device Name>\" (or run with --list to see all devices)." >&2
  elif [[ $rc -eq 4 ]]; then
    echo "Error: No connected iOS device matched '$DEVICE_QUERY'. Run with --list to see available devices." >&2
  fi
  exit 1
}

IFS='|' read -r DEVICE_NAME DEVICE_UDID DEVICE_CTL_ID PAIRING_STATE TUNNEL_STATE <<< "$RESOLVED"

echo "Target Device : $DEVICE_NAME (UDID: $DEVICE_UDID, state: $TUNNEL_STATE/$PAIRING_STATE)"
echo "Signing Team  : $TEAM_ID"
echo "Bundle ID     : $BUNDLE_ID"
echo "Configuration : $CONFIG"
echo ""

if [[ ! -d "$PROJECT_PATH" ]]; then
  echo "Generating TimeousiOS.xcodeproj via xcodegen..."
  (cd "$IOS_DIR" && xcodegen generate)
fi

echo "==> Building and signing Timeous for $DEVICE_NAME..."
xcodebuild \
  -project "$PROJECT_PATH" \
  -scheme TimeousiOS \
  -configuration "$CONFIG" \
  -destination "id=$DEVICE_UDID" \
  -derivedDataPath "$BUILD_DIR" \
  -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
  build

APP_PATH="$BUILD_DIR/Build/Products/${CONFIG}-iphoneos/Timeous.app"
if [[ ! -d "$APP_PATH" ]]; then
  echo "Error: Built app not found at $APP_PATH" >&2
  exit 1
fi

echo ""
echo "==> Installing Timeous onto $DEVICE_NAME..."
xcrun devicectl device install app --device "$DEVICE_CTL_ID" "$APP_PATH"

if [[ "$LAUNCH_APP" == true ]]; then
  echo ""
  echo "==> Launching Timeous on $DEVICE_NAME..."
  if ! xcrun devicectl device process launch --device "$DEVICE_CTL_ID" "$BUNDLE_ID"; then
    echo ""
    echo "Note: Timeous is installed! If iOS blocked launch on first install:"
    echo "  On your iPhone go to: Settings -> General -> VPN & Device Management -> Trust your Developer App."
    echo "  Also ensure Settings -> Privacy & Security -> Developer Mode is turned ON."
  fi
fi

echo ""
echo "Done! Timeous is installed on $DEVICE_NAME."
