#!/usr/bin/env bash
# Capture App Store screenshots on one simulator. Intended for the
# `screenshots.yml` GitHub Actions workflow (macos-26, no signing).
#
# Usage:
#   DEVICE_TAG=iphone-69 bash scripts/appstore_screenshots.sh
#   DEVICE_TAG=iphone-63 bash scripts/appstore_screenshots.sh
#   DEVICE_TAG=ipad-13 bash scripts/appstore_screenshots.sh
#   DEVICE_TAG=watch-ultra bash scripts/appstore_screenshots.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

BUILD_DIR="${CM_BUILD_DIR:-$ROOT}/build"
SCREENSHOTS_DIR="$BUILD_DIR/screenshots"
TESTS_DIR="$BUILD_DIR/tests"
DEVICE_TAG="${DEVICE_TAG:-iphone-69}"
if [ "$DEVICE_TAG" = "ipad-qa" ]; then
  # QA walkthrough (tabs in both orientations, sheets, flows, narrow column).
  ONLY_TESTING="${ONLY_TESTING:-ErdahlFamilyHubUITests/IPadWalkthroughTests}"
elif [ "$DEVICE_TAG" = "iphone-qa" ]; then
  ONLY_TESTING="${ONLY_TESTING:-ErdahlFamilyHubUITests/IPhoneQAScreenshotTests}"
else
  ONLY_TESTING="${ONLY_TESTING:-ErdahlFamilyHubUITests/AppStoreScreenshotTests}"
fi

mkdir -p "$SCREENSHOTS_DIR" "$TESTS_DIR"
LOG="$TESTS_DIR/appstore-screenshots-$DEVICE_TAG.log"
: > "$LOG"

pick_simulator() {
  local preferred="$1" pattern="$2" list name
  list="$(xcrun simctl list devices available 2>/dev/null)"
  if echo "$list" | grep -qF "$preferred"; then
    echo "$preferred"
    return 0
  fi
  name="$(echo "$list" | grep -E "$pattern" | sed -E 's/^[[:space:]]+//; s/ \(.*$//' | sort -V | tail -1)"
  if [ -n "$name" ]; then
    echo "$name"
    return 0
  fi
  return 1
}

simulator_udid() {
  local name="$1"
  xcrun simctl list devices available | grep -F "$name" | head -1 \
    | grep -oE '[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}'
}

boot_simulator() {
  local name="$1" udid
  udid="$(simulator_udid "$name")"
  if [ -z "$udid" ]; then
    echo "Could not find a UDID for simulator: $name" >&2
    return 1
  fi
  xcrun simctl boot "$udid" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$udid" -b >/dev/null 2>&1 || true
  echo "$udid"
}

override_status_bar() {
  local udid="$1"
  # Apple's canonical marketing look. Best-effort: a failure must not stop the run.
  xcrun simctl status_bar "$udid" override \
    --time "9:41" \
    --dataNetwork wifi \
    --wifiMode active \
    --wifiBars 3 \
    --cellularMode active \
    --cellularBars 4 \
    --operatorName '' \
    --batteryState charged \
    --batteryLevel 100 \
    >/dev/null 2>&1 || true
}

extract_xcresult_screenshots() {
  local xcresult="$1" dest="$2" staging manifest
  if [ ! -d "$xcresult" ]; then
    echo "No xcresult at $xcresult; skipping screenshot extract."
    return 0
  fi
  mkdir -p "$dest"
  staging="$(mktemp -d -t xcresult-extract-XXXXXX)"
  if ! xcrun xcresulttool export attachments --path "$xcresult" --output-path "$staging"; then
    echo "xcresulttool export attachments failed for $xcresult" >&2
    rm -rf "$staging"
    return 1
  fi
  manifest="$staging/manifest.json"
  if [ ! -f "$manifest" ]; then
    echo "xcresulttool produced no manifest.json for $xcresult" >&2
    rm -rf "$staging"
    return 1
  fi
  python3 - "$staging" "$dest" "$manifest" <<'PY'
import json, shutil, sys
from pathlib import Path
staging, dest, manifest_path = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
data = json.loads(manifest_path.read_text())
if isinstance(data, dict):
    tests = data.get("tests") or data.get("attachments") or data.get("records") or [data]
else:
    tests = data
copied = 0
for test in tests or []:
    attachments = test.get("attachments") if isinstance(test, dict) else None
    if attachments is None and isinstance(test, dict) and "exportedFileName" in test:
        attachments = [test]
    for att in attachments or []:
        if not isinstance(att, dict):
            continue
        src_name = att.get("exportedFileName") or att.get("fileName") or ""
        suggested = att.get("suggestedHumanReadableName") or att.get("name") or src_name
        src = staging / src_name
        if not src.is_file():
            continue
        name = suggested.strip()
        lower = name.lower()
        # Only the named screenshots/notes: the xcresult also holds UI
        # hierarchy dumps and "Debug description" files whose names contain
        # quotes and backticks, which upload-artifact rejects.
        if not (lower.startswith("appstore__") or lower.startswith("qa__")):
            continue
        if not (lower.endswith(".png") or lower.endswith(".jpg") or lower.endswith(".jpeg")):
            if src.suffix.lower() in {".png", ".jpg", ".jpeg", ".txt"}:
                if not lower.endswith(".txt"):
                    name = name + src.suffix
            else:
                continue
        base = "".join(c if (c.isalnum() or c in "._-") else "_" for c in Path(name).name)
        dest_path = dest / base
        shutil.copyfile(src, dest_path)
        copied += 1
        print(f"extracted {dest_path.name}")
print(f"extracted {copied} screenshots from xcresult")
PY
  local extracted=$?
  rm -rf "$staging"
  return "$extracted"
}

pick_ios_simulator() {
  case "$DEVICE_TAG" in
    iphone-69)
      pick_simulator "iPhone 17 Pro Max" 'iPhone 1[7-9] Pro Max' \
        || pick_simulator "iPhone 16 Pro Max" 'iPhone 1[6-9] Pro Max'
      ;;
    iphone-63|iphone-qa)
      # Prefer a Pro (not Pro Max) so the logical size is 6.3".
      pick_simulator "iPhone 17 Pro" 'iPhone 1[7-9] Pro \(' \
        || pick_simulator "iPhone 16 Pro" 'iPhone 1[6-9] Pro \('
      ;;
    ipad-13|ipad-qa)
      pick_simulator "iPad Pro 13-inch (M5)" 'iPad Pro 13-inch' \
        || pick_simulator "iPad Pro 13-inch (M4)" 'iPad Pro 13-inch' \
        || pick_simulator "iPad Pro (13-inch) (M4)" 'iPad Pro \(13-inch\)'
      ;;
    *)
      echo "Unknown iOS device tag: $DEVICE_TAG" >&2
      return 1
      ;;
  esac
}

run_ios() {
  local sim udid xcresult rc=0 dest
  sim="$(pick_ios_simulator)"
  echo "Using simulator: $sim ($DEVICE_TAG)"
  udid="$(boot_simulator "$sim")"
  override_status_bar "$udid"
  dest="$SCREENSHOTS_DIR/$DEVICE_TAG"
  mkdir -p "$dest"
  xcresult="$TESTS_DIR/AppStoreScreenshots-$DEVICE_TAG.xcresult"
  rm -rf "$xcresult"
  set +e
  TEST_RUNNER_SCREENSHOT_DIR="$dest" \
  TEST_RUNNER_SCREENSHOT_DEVICE="$DEVICE_TAG" \
  SCREENSHOT_DIR="$dest" SCREENSHOT_DEVICE="$DEVICE_TAG" \
  xcodebuild test \
    -project ErdahlFamilyHub.xcodeproj \
    -scheme ErdahlFamilyHubUITests \
    -destination "platform=iOS Simulator,id=$udid" \
    -only-testing:"$ONLY_TESTING" \
    -derivedDataPath "$BUILD_DIR/DerivedData-$DEVICE_TAG" \
    -resultBundlePath "$xcresult" \
    -clonedSourcePackagesDirPath "$BUILD_DIR/SourcePackages" \
    -skipPackagePluginValidation \
    -skipMacroValidation \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    >> "$LOG" 2>&1
  rc=$?
  set -e
  grep -E "Test Case .*failed|error:|Executed [0-9]+ test|TEST (SUCCEEDED|FAILED)|BUILD FAILED" "$LOG" | tail -200 || true
  echo "xcodebuild test ($DEVICE_TAG / $sim) exit code: $rc"
  extract_xcresult_screenshots "$xcresult" "$dest" >> "$LOG" 2>&1 || true
  ls -la "$dest" || true
  return "$rc"
}

pick_watch_simulator() {
  if [ "$DEVICE_TAG" = "watch-small" ]; then
    # Smallest case: a 40/41/42 mm watch, where text and buttons clip first.
    pick_simulator "Apple Watch SE 3 (40mm)" 'Apple Watch SE 3 \(40mm\)' \
      || pick_simulator "Apple Watch SE (40mm) (2nd generation)" 'Apple Watch SE.*40mm' \
      || pick_simulator "Apple Watch Series 11 (42mm)" 'Apple Watch Series 1[0-9] \(42mm\)' \
      || pick_simulator "Apple Watch Series 10 (42mm)" 'Apple Watch Series 10 \(42mm\)'
    return
  fi
  pick_simulator "Apple Watch Ultra 3 (49mm)" 'Apple Watch Ultra 3' \
    || pick_simulator "Apple Watch Ultra 2 (49mm)" 'Apple Watch Ultra 2' \
    || pick_simulator "Apple Watch Ultra (49mm)" 'Apple Watch Ultra' \
    || pick_simulator "Apple Watch Series 11 (46mm)" 'Apple Watch Series 1[0-9] \(46mm\)' \
    || pick_simulator "Apple Watch Series 10 (46mm)" 'Apple Watch Series 10 \(46mm\)'
}

find_watch_app() {
  local found
  found="$(find "$BUILD_DIR" -type d -name 'BrightDoorWatch.app' 2>/dev/null | head -1 || true)"
  if [ -n "$found" ]; then
    echo "$found"
    return 0
  fi
  found="$(find "$BUILD_DIR" -path '*.app/Watch/*.app' -type d 2>/dev/null | head -1 || true)"
  if [ -n "$found" ]; then
    echo "$found"
    return 0
  fi
  return 1
}

run_watch() {
  local sim udid dest app_path rc=0 bundle="com.erdahl.familyhub.watchkitapp"
  sim="$(pick_watch_simulator)"
  echo "Using watch simulator: $sim"
  # Build the watch target for the watch simulator. Fall back to building
  # the iOS app (which embeds the watch app) if the direct target build
  # cannot produce a watch .app.
  set +e
  xcodebuild build \
    -project ErdahlFamilyHub.xcodeproj \
    -target BrightDoorWatch \
    -sdk watchsimulator \
    -configuration Debug \
    -derivedDataPath "$BUILD_DIR/DerivedData-$DEVICE_TAG" \
    -clonedSourcePackagesDirPath "$BUILD_DIR/SourcePackages" \
    -skipPackagePluginValidation \
    -skipMacroValidation \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    >> "$LOG" 2>&1
  rc=$?
  set -e
  echo "watch target build exit code: $rc"
  dest="$SCREENSHOTS_DIR/$DEVICE_TAG"
  mkdir -p "$dest"
  if ! app_path="$(find_watch_app)"; then
    echo "BrightDoorWatch.app was not found after the watch target build; trying the iOS scheme." | tee -a "$LOG"
    set +e
    xcodebuild build \
      -project ErdahlFamilyHub.xcodeproj \
      -scheme ErdahlFamilyHub \
      -destination "generic/platform=iOS Simulator" \
      -derivedDataPath "$BUILD_DIR/DerivedData-$DEVICE_TAG" \
      -clonedSourcePackagesDirPath "$BUILD_DIR/SourcePackages" \
      -skipPackagePluginValidation \
      -skipMacroValidation \
      CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
      >> "$LOG" 2>&1
    rc=$?
    set -e
    echo "iOS scheme build exit code: $rc"
    if ! app_path="$(find_watch_app)"; then
      echo "Could not locate BrightDoorWatch.app. Watch screenshots were not captured." | tee -a "$LOG"
      return 1
    fi
  fi
  echo "Watch app: $app_path"
  udid="$(boot_simulator "$sim")"
  override_status_bar "$udid"
  xcrun simctl install "$udid" "$app_path" >> "$LOG" 2>&1

  local failures=0
  capture_watch() {
    local suffix="$1"
    shift
    local delay=4
    if [ "$suffix" = "nursing-timer" ]; then
      delay=8
    fi
    xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
    local out pid
    out="$(xcrun simctl launch "$udid" "$bundle" "$@" 2>&1 || true)"
    echo "$out" >> "$LOG"
    pid="$(echo "$out" | grep -oE ': [0-9]+$' | tr -dc '0-9' || true)"
    sleep "$delay"
    # The app must still be running after the delay: a crash on launch
    # (bad snapshot, empty state, long text) leaves no process behind.
    if [ -n "$pid" ] && ps -p "$pid" >/dev/null 2>&1; then
      echo "ALIVE: $suffix (pid $pid)"
    else
      echo "NOT RUNNING after launch: $suffix (crash?) [$out]" | tee -a "$LOG"
      failures=$((failures + 1))
    fi
    xcrun simctl io "$udid" screenshot "$dest/qa__${DEVICE_TAG}__${suffix}.png"
    echo "wrote $dest/qa__${DEVICE_TAG}__${suffix}.png"
  }

  capture_watch "quick-log" -SeedWatchDemo
  capture_watch "quick-log-bottom" -SeedWatchDemo -SeedWatchScrollEnd
  capture_watch "two-kids" -SeedWatchDemo -SeedWatchTwoKids
  capture_watch "asleep" -SeedWatchDemo -SeedWatchAsleep -SeedWatchScrollEnd
  capture_watch "long-text" -SeedWatchDemo -SeedWatchLongText
  capture_watch "long-text-bottom" -SeedWatchDemo -SeedWatchLongText -SeedWatchScrollEnd
  capture_watch "nursing-timer" -SeedWatchDemo -SeedWatchNursing
  capture_watch "premium-upsell" -SeedWatchDemo -SeedWatchFree
  capture_watch "no-kids" -SeedWatchDemo -SeedWatchNoKids
  # Crash reports written by the simulator for the watch app, if any.
  if ls "$HOME/Library/Logs/DiagnosticReports/" 2>/dev/null | grep -qi "BrightDoorWatch"; then
    echo "Crash report(s) found for BrightDoorWatch:" | tee -a "$LOG"
    ls "$HOME/Library/Logs/DiagnosticReports/" | grep -i BrightDoorWatch | tee -a "$LOG"
    failures=$((failures + 1))
  fi
  echo "watch screens captured on $sim; failures: $failures"
  ls -la "$dest" || true
  [ "$failures" -eq 0 ]
}

echo "App Store screenshots: DEVICE_TAG=$DEVICE_TAG"
xcodebuild -version | tee -a "$LOG"
echo "Available simulators:" | tee -a "$LOG"
xcrun simctl list devices available | tee -a "$LOG" || true

if [ "$DEVICE_TAG" = "watch-ultra" ] || [ "$DEVICE_TAG" = "watch-small" ]; then
  run_watch
else
  run_ios
fi
