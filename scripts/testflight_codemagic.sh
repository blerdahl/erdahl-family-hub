#!/usr/bin/env bash
# TestFlight steps for the Codemagic workflow in codemagic.yaml.
#
# Signing is scripts/asc_api.py, the same sequence as the disabled GitHub
# Actions workflow: a throwaway Apple Distribution certificate and an App
# Store profile. The team has no registered devices, so automatic
# Development signing cannot create a profile.
#
# The .p8 private key arrives as ASC_API_KEY_P8. This script never prints it.
#
# The GitHub Actions workflow (.github/workflows/testflight.yml) runs these
# same steps with CM_ENV=$GITHUB_ENV and CM_BUILD_DIR=$GITHUB_WORKSPACE.
#
# Temp files:
#   $HOME/asc-private       API key, certificate, keychain, export options
#   $CM_BUILD_DIR/build     archive, IPA, Swift package checkouts
# Values the next step needs are appended to $CM_ENV.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ASC_PY="${ROOT}/scripts/asc_api.py"

# GitHub Actions gives every step its own GITHUB_ENV file, so a CM_ENV
# copied from an earlier step points at a stale file. Use this step's.
if [ -n "${GITHUB_ENV:-}" ]; then
  CM_ENV="$GITHUB_ENV"
fi

# Last build uploaded by the disabled GitHub Actions workflow.
LAST_TESTFLIGHT_BUILD=6701
# PROJECT_BUILD_NUMBER starts at 1 on a new Codemagic app, so
# PROJECT_BUILD_NUMBER * 100 + 1 alone would be 101 and App Store Connect
# would reject it. 7000 sits above 6701 and above the next Actions-shaped
# numbers (6801, 6901). First Codemagic upload is 7101, then 7201, ...
# CM_BUILD_ID is a UUID, and Apple wants a numeric build number.
BUILD_NUMBER_OFFSET=7000

usage() {
  echo "Usage: testflight_codemagic.sh check-secrets | verify-xcode | prepare-key-dir | write-key | register-bundle-id | revoke-distribution-certs | prepare-signing | resolve-packages | archive | export-ipa | upload | cleanup | report-store-setup | unit-tests | ui-smoke | ui-scenarios | ui-screenshots | print-build-number" >&2
  exit 1
}

drop_private_key() {
  unset ASC_API_KEY_P8 || true
}

require_env_file() {
  if [ -z "${CM_ENV:-}" ]; then
    echo "CM_ENV is not set. Run this step on Codemagic." >&2
    exit 1
  fi
}

require_build_dir() {
  if [ -z "${CM_BUILD_DIR:-}" ] || [ ! -d "$CM_BUILD_DIR" ]; then
    echo "CM_BUILD_DIR is not a directory. Run this step on Codemagic." >&2
    exit 1
  fi
}

require_key_dir() {
  if [ -z "${ASC_KEY_DIR:-}" ] || [ ! -d "$ASC_KEY_DIR" ]; then
    echo "ASC_KEY_DIR is missing. The prepare-key-dir step has to run first." >&2
    exit 1
  fi
}

# Keep KEY=value lines for the next Codemagic step. Show anything else.
# Refuse to copy a private key into CM_ENV.
persist_assignments() {
  local line
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      *PRIVATE\ KEY*|*BEGIN\ *)
        echo "Refusing to store key material in the environment file." >&2
        exit 1
        ;;
      [A-Z_]*=*)
        printf '%s\n' "$line" >> "$CM_ENV"
        ;;
      "")
        ;;
      *)
        printf '%s\n' "$line"
        ;;
    esac
  done
}

# Last Codemagic TestFlight build before the GitHub path came back. A GitHub Actions run passes
# BUILD_NUMBER_OVERRIDE (20000 + GITHUB_RUN_NUMBER * 100 + GITHUB_RUN_ATTEMPT)
# and has to stay above it.
LAST_CODEMAGIC_BUILD=12301

compute_build_number() {
  if [ -n "${BUILD_NUMBER_OVERRIDE:-}" ]; then
    if ! [[ "$BUILD_NUMBER_OVERRIDE" =~ ^[0-9]+$ ]]; then
      echo "BUILD_NUMBER_OVERRIDE must be a positive integer." >&2
      exit 1
    fi
    build_number=$((10#$BUILD_NUMBER_OVERRIDE))
    if [ "$build_number" -le "$LAST_CODEMAGIC_BUILD" ]; then
      echo "Build number $build_number is not above the last Codemagic TestFlight build $LAST_CODEMAGIC_BUILD." >&2
      exit 1
    fi
    return 0
  fi
  if ! [[ "${PROJECT_BUILD_NUMBER:-}" =~ ^[0-9]+$ ]]; then
    echo "PROJECT_BUILD_NUMBER must be a positive integer. Codemagic sets it for each build." >&2
    exit 1
  fi
  # 10# keeps a leading zero from being read as octal.
  local project_build=$((10#$PROJECT_BUILD_NUMBER))
  if [ "$project_build" -lt 1 ]; then
    echo "PROJECT_BUILD_NUMBER must be a positive integer. Codemagic sets it for each build." >&2
    exit 1
  fi
  # 7000 + PROJECT_BUILD_NUMBER * 100 + 1
  build_number=$((BUILD_NUMBER_OFFSET + project_build * 100 + 1))
  if [ "$build_number" -le "$LAST_TESTFLIGHT_BUILD" ]; then
    echo "Build number $build_number is not above the last TestFlight build $LAST_TESTFLIGHT_BUILD." >&2
    exit 1
  fi
}

check_secrets() {
  # Explicit tests, not ${!name}. macOS bash 3.2 mishandles that form.
  local missing=0
  if [ -z "${ASC_ISSUER_ID:-}" ]; then
    echo "Missing Codemagic variable: ASC_ISSUER_ID"
    missing=1
  fi
  if [ -z "${ASC_KEY_ID:-}" ]; then
    echo "Missing Codemagic variable: ASC_KEY_ID"
    missing=1
  fi
  if [ -z "${ASC_TEAM_ID:-}" ]; then
    echo "Missing Codemagic variable: ASC_TEAM_ID"
    missing=1
  fi
  if [ -z "${ASC_API_KEY_P8:-}" ]; then
    echo "Missing Codemagic variable: ASC_API_KEY_P8"
    missing=1
  fi
  if [ "$missing" -ne 0 ]; then
    echo "Add them in the Codemagic UI, group app_store_connect, and mark each one Secret. The private key stays in ASC_API_KEY_P8."
    exit 1
  fi
  echo "The four App Store Connect variables are set."
}

verify_xcode() {
  drop_private_key
  if ! command -v xcodebuild >/dev/null 2>&1; then
    echo "xcodebuild is not on this machine." >&2
    exit 1
  fi
  xcode-select -p || true
  xcodebuild -version
  local version major
  version="$(xcodebuild -version | awk 'NR==1 { print $2 }')"
  major="${version%%.*}"
  if ! [[ "$major" =~ ^[0-9]+$ ]] || [ "$major" -lt 26 ]; then
    echo "App Store Connect requires an iOS build from Xcode 26 or later. This machine selected Xcode $version." >&2
    exit 1
  fi
  if [ "$major" -lt 27 ]; then
    echo "Note: Starting April 2027, App Store Connect will require Xcode 27 (iOS 27 SDK). This machine selected Xcode $version."
  fi
}

prepare_key_dir() {
  drop_private_key
  require_env_file
  local dir="${HOME}/asc-private"
  umask 077
  rm -rf "$dir"
  mkdir -p "$dir"
  chmod 700 "$dir"
  printf 'ASC_KEY_DIR=%s\n' "$dir" >> "$CM_ENV"
  echo "Private signing directory is ready."
}

write_key() {
  require_env_file
  require_key_dir
  umask 077
  python3 "$ASC_PY" write-key | persist_assignments
  # The key file is written. Drop the PEM so later steps do not keep it.
  printf 'ASC_API_KEY_P8=\n' >> "$CM_ENV"
  drop_private_key
}

register_bundle_id() {
  drop_private_key
  require_key_dir
  python3 "$ASC_PY" register-bundle-id
}

revoke_distribution_certs() {
  drop_private_key
  require_key_dir
  python3 "$ASC_PY" revoke-distribution-certs
}

prepare_signing() {
  drop_private_key
  require_env_file
  require_key_dir
  python3 "$ASC_PY" prepare-app-store-signing | persist_assignments
}

resolve_packages() {
  drop_private_key
  require_build_dir
  cd "$ROOT"
  if grep -q "XCRemoteSwiftPackageReference" ErdahlFamilyHub.xcodeproj/project.pbxproj; then
    echo "Resolving Swift packages."
    mkdir -p "$CM_BUILD_DIR/build/SourcePackages"
    xcodebuild -resolvePackageDependencies \
      -project ErdahlFamilyHub.xcodeproj \
      -scheme ErdahlFamilyHub \
      -clonedSourcePackagesDirPath "$CM_BUILD_DIR/build/SourcePackages" \
      -skipPackagePluginValidation \
      -skipMacroValidation
  else
    echo "No Swift packages in this revision. Resolution runs once a package dependency is added."
  fi
}

unlock_signing_keychain() {
  require_key_dir
  if [ -z "${KEYCHAIN_PATH:-}" ] || [ ! -f "$ASC_KEY_DIR/keychain.pass" ]; then
    echo "The signing keychain is missing. The prepare-signing step has to run first." >&2
    exit 1
  fi
  security unlock-keychain -p "$(cat "$ASC_KEY_DIR/keychain.pass")" "$KEYCHAIN_PATH"
}

assert_archived_app() {
  local app="$1"
  local built_id built_version short_version
  if [ ! -d "$app" ]; then
    echo "The archive does not contain ErdahlFamilyHub.app." >&2
    exit 1
  fi
  built_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")"
  built_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Info.plist")"
  short_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Info.plist")"
  if [ "$built_id" != "com.erdahl.familyhub" ]; then
    echo "Archive bundle ID is $built_id, expected com.erdahl.familyhub." >&2
    exit 1
  fi
  if [ "$built_version" != "$build_number" ]; then
    echo "Archive build number is $built_version, expected $build_number." >&2
    exit 1
  fi
  if [ "$short_version" != "1.0.0" ]; then
    echo "Marketing version is $short_version, expected 1.0.0." >&2
    exit 1
  fi
  local key
  for key in NSCalendarsFullAccessUsageDescription NSRemindersFullAccessUsageDescription; do
    if ! /usr/libexec/PlistBuddy -c "Print :$key" "$app/Info.plist" >/dev/null; then
      echo "Built app is missing $key." >&2
      exit 1
    fi
  done
  if ! /usr/libexec/PlistBuddy -c 'Print :ITSAppUsesNonExemptEncryption' "$app/Info.plist" >/dev/null; then
    echo "Built app is missing ITSAppUsesNonExemptEncryption." >&2
    exit 1
  fi
  if [ ! -f "$app/Assets.car" ]; then
    echo "The archive has no asset catalog, so the app icon did not get compiled in." >&2
    exit 1
  fi
}

archive() {
  drop_private_key
  require_env_file
  require_build_dir
  require_key_dir
  compute_build_number
  printf 'BUILD_NUMBER=%s\n' "$build_number" >> "$CM_ENV"
  echo "Marketing version stays 1.0.0. Build number is $build_number."
  unlock_signing_keychain
  mkdir -p "$CM_BUILD_DIR/build/SourcePackages"
  cd "$ROOT"
  # Signing settings stay in the app target. Putting them on this command
  # would force Firebase and the other Swift packages to use the same
  # profile. The App Store profile has no device list.
  # CURRENT_PROJECT_VERSION is the build number. Marketing version stays
  # 1.0.0 in the Xcode project; the archive check rejects anything else.
  xcodebuild archive \
    -project ErdahlFamilyHub.xcodeproj \
    -scheme ErdahlFamilyHub \
    -configuration Release \
    -sdk iphoneos \
    -destination "generic/platform=iOS" \
    -archivePath "$CM_BUILD_DIR/build/ErdahlFamilyHub.xcarchive" \
    -clonedSourcePackagesDirPath "$CM_BUILD_DIR/build/SourcePackages" \
    -skipPackagePluginValidation \
    -skipMacroValidation \
    CURRENT_PROJECT_VERSION="$build_number"

  assert_archived_app "$CM_BUILD_DIR/build/ErdahlFamilyHub.xcarchive/Products/Applications/ErdahlFamilyHub.app"
}

export_ipa() {
  drop_private_key
  require_env_file
  require_build_dir
  require_key_dir
  if [ -z "${EXPORT_OPTIONS_PATH:-}" ] || [ ! -f "$EXPORT_OPTIONS_PATH" ]; then
    echo "EXPORT_OPTIONS_PATH is missing. The prepare-signing step has to run first." >&2
    exit 1
  fi
  unlock_signing_keychain
  local export_dir="$CM_BUILD_DIR/build/export"
  rm -rf "$export_dir"
  mkdir -p "$export_dir"
  xcodebuild -exportArchive \
    -archivePath "$CM_BUILD_DIR/build/ErdahlFamilyHub.xcarchive" \
    -exportPath "$export_dir" \
    -exportOptionsPlist "$EXPORT_OPTIONS_PATH"
  local ipa
  ipa="$(/usr/bin/find "$export_dir" -name '*.ipa' -type f)"
  if [ -z "$ipa" ]; then
    echo "Export did not produce an IPA." >&2
    exit 1
  fi
  ipa="${ipa%%$'\n'*}"
  printf 'IPA_PATH=%s\n' "$ipa" >> "$CM_ENV"
  if [ -n "${CM_EXPORT_DIR:-}" ]; then
    cp "$ipa" "$CM_EXPORT_DIR/"
  fi
  local bytes
  bytes="$(stat -f%z "$ipa")"
  echo "Exported $(basename "$ipa") ($((bytes / 1024 / 1024)) MB)."
}

upload() {
  drop_private_key
  require_build_dir
  require_key_dir
  if [ -z "${IPA_PATH:-}" ] || [ ! -f "$IPA_PATH" ]; then
    echo "IPA_PATH is missing. The export step has to run first." >&2
    exit 1
  fi
  if [ -z "${BUILD_NUMBER:-}" ]; then
    echo "BUILD_NUMBER is missing. The archive step has to run first." >&2
    exit 1
  fi
  if [ -z "${ASC_KEY_ID:-}" ] || [ -z "${ASC_ISSUER_ID:-}" ]; then
    echo "ASC_KEY_ID or ASC_ISSUER_ID is missing." >&2
    exit 1
  fi
  # altool looks for AuthKey_<id>.p8 in this directory. The same file
  # is also copied to ~/.appstoreconnect/private_keys when the key is written.
  export API_PRIVATE_KEYS_DIR="$ASC_KEY_DIR"
  local log="$CM_BUILD_DIR/build/upload.log"
  local code
  set +o pipefail
  xcrun altool --upload-app \
    -f "$IPA_PATH" \
    -t ios \
    --apiKey "$ASC_KEY_ID" \
    --apiIssuer "$ASC_ISSUER_ID" \
    2>&1 | tee "$log"
  code="${PIPESTATUS[0]}"
  set -o pipefail
  if [ "$code" -ne 0 ]; then
    if grep -q -i "No suitable application records" "$log"; then
      echo "Create the app in App Store Connect before the next run: name Erdahl Family Hub, bundle ID com.erdahl.familyhub, SKU erdahl-family-hub, platform iOS."
    fi
    exit "$code"
  fi
  echo "Upload finished. Build number $BUILD_NUMBER will show in TestFlight after Apple finishes processing."
}

cleanup() {
  # Publishing runs this after success and after failure. Always exit 0.
  set +e
  local dir="${HOME}/asc-private"
  if [ -n "${KEYCHAIN_PATH:-}" ]; then
    case "$KEYCHAIN_PATH" in
      "$dir"/*)
        security delete-keychain "$KEYCHAIN_PATH" >/dev/null 2>&1
        ;;
    esac
  fi
  rm -rf "$dir"
  rm -rf "$HOME/.appstoreconnect/private_keys" "$HOME/.private_keys" "$HOME/private_keys"
  exit 0
}

# Read-only. Prints the subscription products, intro offers, and bundle ID
# capabilities App Store Connect has, so Premium and push setup can be
# checked without opening the website. Only GET requests.
report_store_setup() {
  drop_private_key
  require_key_dir
  python3 "$ASC_PY" report-store-setup
}

# Read-only. Prints recent TestFlight crash submissions and crash logs.
report_crashes() {
  drop_private_key
  require_key_dir
  python3 "$ASC_PY" report-crashes
}

# Informational unit-test run on a simulator, without code signing. The
# Codemagic step is ignore_failure, so a test failure is reported but does
# not stop the TestFlight upload.
unit_tests() {
  drop_private_key
  require_build_dir
  cd "$ROOT"
  local sim
  sim="$(xcrun simctl list devices available | grep -E '^\s+iPhone' | head -1 | sed -E 's/^ +//; s/ \(.*$//')"
  if [ -z "$sim" ]; then
    echo "No available iPhone simulator on this machine." >&2
    exit 1
  fi
  echo "Running unit tests on $sim."
  mkdir -p "$CM_BUILD_DIR/build/tests"
  local log="$CM_BUILD_DIR/build/tests/unit-tests.log"
  local rc=0
  xcodebuild test \
    -project ErdahlFamilyHub.xcodeproj \
    -scheme ErdahlFamilyHub \
    -destination "platform=iOS Simulator,name=$sim" \
    -only-testing:ErdahlFamilyHubTests \
    -resultBundlePath "$CM_BUILD_DIR/build/tests/UnitTests.xcresult" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    > "$log" 2>&1 || rc=$?
  grep -E "Test Case .*failed|error:|Executed [0-9]+ test|TEST (SUCCEEDED|FAILED)|BUILD FAILED" "$log" | tail -200 || true
  echo "xcodebuild test exit code: $rc"
  return "$rc"
}

# XCUITest smoke run (SmokeTests only): launch, every tab, Ask open/close,
# feed/diaper/sleep logs, completing a to-do and a grocery, and the paywall.
# Informational, like unit-tests; never blocks the upload.
ui_smoke() {
  drop_private_key
  cd "$ROOT"
  local build_dir="${CM_BUILD_DIR:-$ROOT}/build"
  mkdir -p "$build_dir/tests"
  local sim
  sim="$(xcrun simctl list devices available | grep -E '^\s+iPhone' | head -1 | sed -E 's/^ +//; s/ \(.*$//')"
  if [ -z "$sim" ]; then
    echo "No available iPhone simulator on this machine." >&2
    exit 1
  fi
  echo "Running UI smoke tests on $sim."
  # Boot the simulator and wait until it has fully finished booting before
  # the first launch: on a cold runner the first XCUITest launch could time
  # out ("Failed to launch", "Failed to get background assertion") and take
  # the next test down with it.
  xcrun simctl boot "$sim" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$sim" -b >/dev/null 2>&1 || true
  local log="$build_dir/tests/ui-smoke.log"
  local rc=0
  # A test that fails is retried (up to 3 runs in all); only one that fails
  # every time counts as a failure.
  xcodebuild test \
    -project ErdahlFamilyHub.xcodeproj \
    -scheme ErdahlFamilyHubUITests \
    -destination "platform=iOS Simulator,name=$sim" \
    -only-testing:ErdahlFamilyHubUITests/SmokeTests \
    -retry-tests-on-failure -test-iterations 3 \
    -resultBundlePath "$build_dir/tests/UISmoke.xcresult" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    > "$log" 2>&1 || rc=$?
  grep -E "Test Case .*(passed|failed)|error:|Executed [0-9]+ test|TEST (SUCCEEDED|FAILED)|BUILD FAILED" "$log" | tail -200 || true
  echo "xcodebuild UI smoke exit code: $rc"
  return "$rc"
}


ui_scenarios() {
  drop_private_key
  cd "$ROOT"
  local build_dir="${CM_BUILD_DIR:-$ROOT}/build"
  mkdir -p "$build_dir/tests"
  local sim
  sim="$(xcrun simctl list devices available | grep -E '^\s+iPhone' | head -1 | sed -E 's/^ +//; s/ \(.*$//')"
  if [ -z "$sim" ]; then
    echo "No available iPhone simulator on this machine." >&2
    exit 1
  fi
  echo "Running UI scenario tests on $sim."
  xcrun simctl boot "$sim" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$sim" -b >/dev/null 2>&1 || true
  local log="$build_dir/tests/ui-scenarios.log"
  local rc=0
  xcodebuild test \
    -project ErdahlFamilyHub.xcodeproj \
    -scheme ErdahlFamilyHubUITests \
    -destination "platform=iOS Simulator,name=$sim" \
    -only-testing:ErdahlFamilyHubUITests/ScenarioUITests \
    -retry-tests-on-failure -test-iterations 1 \
    -resultBundlePath "$build_dir/tests/UIScenarios.xcresult" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    > "$log" 2>&1 || rc=$?
  echo "===== UI scenario results (iPhone) ====="
  grep -E "Test Case .*(passed|failed|skipped)|error:|Executed [0-9]+ test|TEST (SUCCEEDED|FAILED)|BUILD FAILED" "$log" | tail -200 || true
  echo "xcodebuild UI scenarios (iPhone) exit code: $rc"

  if [ "${UI_SCENARIOS_IPAD:-}" = "1" ]; then
  local ipad_id ipad_name ipad_line
  ipad_line="$(python3 - <<'PY'
import json, subprocess
data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
for runtime, devices in data.get("devices", {}).items():
    if "iOS" not in runtime:
        continue
    for device in devices:
        if device.get("isAvailable") and "iPad" in device.get("name", ""):
            print(device["udid"] + "\t" + device["name"])
            raise SystemExit
PY
)"
  if [ -n "$ipad_line" ]; then
    ipad_id="${ipad_line%%	*}"
    ipad_name="${ipad_line#*	}"
    echo "Running iPad launch scenario on $ipad_name ($ipad_id)."
    xcrun simctl boot "$ipad_id" >/dev/null 2>&1 || true
    xcrun simctl bootstatus "$ipad_id" -b >/dev/null 2>&1 || true
    local ipad_log="$build_dir/tests/ui-scenarios-ipad.log"
    local ipad_rc=0
    xcodebuild test \
      -project ErdahlFamilyHub.xcodeproj \
      -scheme ErdahlFamilyHubUITests \
      -destination "platform=iOS Simulator,id=$ipad_id" \
      -only-testing:ErdahlFamilyHubUITests/ScenarioUITests/testIPadLaunchShowsTabs \
      -retry-tests-on-failure -test-iterations 2 \
      -resultBundlePath "$build_dir/tests/UIScenariosIPad.xcresult" \
      CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
      > "$ipad_log" 2>&1 || ipad_rc=$?
    echo "===== UI scenario results (iPad) ====="
    grep -E "Test Case .*(passed|failed|skipped)|error:|Executed [0-9]+ test|TEST (SUCCEEDED|FAILED)|BUILD FAILED" "$ipad_log" | tail -80 || true
    echo "xcodebuild UI scenarios (iPad) exit code: $ipad_rc"
    if [ "$ipad_rc" -ne 0 ]; then
      if grep -q "Unable to find a device matching the provided destination" "$ipad_log"; then
        echo "iPad destination not usable on this runner; skipped testIPadLaunchShowsTabs."
      else
        rc=$ipad_rc
      fi
    fi
  else
    echo "No available iPad simulator; skipped testIPadLaunchShowsTabs."
  fi
  else
    echo "Skipping the extra iPad destination (set UI_SCENARIOS_IPAD=1 to run testIPadLaunchShowsTabs). The test still skips itself on iPhone."
  fi
  return "$rc"
}

# Finds an available simulator name for the screenshot run: the exact
# preferred name if it exists on this machine's runtimes, otherwise the
# newest-sounding simulator matching the fallback pattern (`sort -V` on the
# stripped name, so "iPhone 16 Pro" outranks "iPhone 15 Pro"). Prints
# nothing and returns non-zero if neither is found.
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

# Creates a compact iPhone simulator (SE, or the closest available compact
# type such as an "e" or mini model) when the machine has none already.
# Prints the simulator name, or returns non-zero if nothing can be created.
ensure_small_simulator() {
  local existing created
  existing="$(pick_simulator "iPhone SE (3rd generation)" 'iPhone SE' || true)"
  if [ -n "$existing" ]; then
    echo "$existing"
    return 0
  fi
  existing="$(pick_simulator "iPhone SE" 'iPhone SE|iPhone [0-9]+e' || true)"
  if [ -n "$existing" ]; then
    echo "$existing"
    return 0
  fi
  created="$(python3 - <<'PY'
import json, subprocess, sys

def load(kind):
    return json.loads(subprocess.check_output(["xcrun", "simctl", "list", "-j", kind]))

types = load("devicetypes").get("devicetypes") or []
runtimes = [
    r for r in (load("runtimes").get("runtimes") or [])
    if r.get("isAvailable") and "iOS" in (r.get("name") or "")
]

def score(name: str) -> int:
    n = name.lower()
    if "iphone se" in n:
        return 0
    if "iphone" in n and n.rstrip().endswith("e") and "pro" not in n and "max" not in n:
        return 1
    if "mini" in n:
        return 2
    return 99

candidates = [t for t in types if score(t.get("name") or "") < 99]
candidates.sort(key=lambda t: (score(t.get("name") or ""), t.get("name") or ""))
runtimes.sort(key=lambda r: r.get("version") or "", reverse=True)
if not candidates or not runtimes:
    sys.exit(1)
dtype, runtime = candidates[0], runtimes[0]
name, ident, rid = dtype["name"], dtype["identifier"], runtime["identifier"]
try:
    subprocess.check_output(["xcrun", "simctl", "create", name, ident, rid], stderr=subprocess.STDOUT, text=True)
except subprocess.CalledProcessError as exc:
    # A leftover device with this name is fine — use it.
    if "already exists" not in (exc.output or "").lower():
        sys.stderr.write(exc.output or str(exc))
        sys.exit(1)
print(name)
PY
  )" || true
  if [ -n "$created" ]; then
    echo "$created"
    return 0
  fi
  return 1
}

# Boots the named simulator ahead of time so `xcodebuild test` doesn't pay
# the boot time inside its own timeout. Best-effort: `xcodebuild test`
# boots the destination itself if this doesn't, so a failure here never
# blocks the run.
boot_simulator_if_needed() {
  local name="$1" udid
  udid="$(xcrun simctl list devices available | grep -F "$name" | head -1 | grep -oE '[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}')"
  if [ -z "$udid" ]; then
    return 0
  fi
  xcrun simctl boot "$udid" >/dev/null 2>&1 || true
}

# Pull XCTAttachment screenshots out of an xcresult and save them under
# their attachment names (scenario__device__mode__screen.png) in $2.
# Uses `xcresulttool export attachments` (Xcode 16+ / 26). Best-effort:
# a failure here is logged and does not overwrite the test exit code.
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
        if not (lower.endswith(".png") or lower.endswith(".jpg") or lower.endswith(".jpeg")):
            if src.suffix.lower() in {".png", ".jpg", ".jpeg"}:
                name = name + src.suffix
            else:
                continue
        base = Path(name).name.replace(" ", "_")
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

# Runs the full `ErdahlFamilyHubUITests` plan on one simulator, appending to
# the shared log. `device_tag` is the fixed label (`iphone-16-pro` /
# `iphone-se`) `ScreenshotTests.swift` uses to decide which device is "the
# large phone" for its night-mode/Dynamic-Type-only passes — independent of
# whichever exact simulator model `pick_simulator` actually found.
run_screenshot_pass() {
  local sim="$1" device_tag="$2" screenshots_dir="$3" tests_dir="$4"
  local only="${5:-ErdahlFamilyHubUITests}"
  echo "Running UI screenshot tests on \"$sim\" ($device_tag) only-testing:$only."
  boot_simulator_if_needed "$sim"
  local log="$tests_dir/ui-screenshots.log"
  local rc=0
  {
    echo "=== $device_tag ($sim) ==="
  } >> "$log"
  # TEST_RUNNER_* is how xcodebuild forwards env vars into the XCUITest
  # runner (a simulator process that does not inherit the host environment).
  TEST_RUNNER_SCREENSHOT_DIR="$screenshots_dir" \
  TEST_RUNNER_SCREENSHOT_DEVICE="$device_tag" \
  SCREENSHOT_DIR="$screenshots_dir" SCREENSHOT_DEVICE="$device_tag" \
  xcodebuild test \
    -project ErdahlFamilyHub.xcodeproj \
    -scheme ErdahlFamilyHubUITests \
    -destination "platform=iOS Simulator,name=$sim" \
    -only-testing:"$only" \
    -resultBundlePath "$tests_dir/UITests-$device_tag.xcresult" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    >> "$log" 2>&1 || rc=$?
  grep -E "Test Case .*failed|error:|Executed [0-9]+ test|TEST (SUCCEEDED|FAILED)|BUILD FAILED" "$log" | tail -200 || true
  echo "xcodebuild test ($device_tag) exit code: $rc"
  extract_xcresult_screenshots "$tests_dir/UITests-$device_tag.xcresult" "$screenshots_dir" >> "$log" 2>&1 || true
  return "$rc"
}

# UI screenshot run on two simulators (a large phone + an SE), without code
# signing or upload. The `ui-screenshots` Codemagic workflow calls this.
# `CM_BUILD_DIR` is empty when run locally, so this defaults to the repo's
# own `build/` directory the same way a Codemagic build would under
# `$CM_BUILD_DIR/build`.
ui_screenshots() {
  drop_private_key
  cd "$ROOT"
  local build_dir="${CM_BUILD_DIR:-$ROOT}/build"
  local screenshots_dir="$build_dir/screenshots"
  local tests_dir="$build_dir/tests"
  mkdir -p "$screenshots_dir" "$tests_dir"
  : > "$tests_dir/ui-screenshots.log"

  local large_sim se_sim
  # Prefer a Pro (not Pro Max) so the "large" pass is close to iPhone 16 Pro.
  # The first Codemagic run only had an iPhone 17 Pro Max preinstalled and
  # no SE, so we also create a compact simulator when one is missing.
  large_sim="$(pick_simulator "iPhone 16 Pro" 'iPhone [0-9]+ Pro \(' || true)"
  if [ -z "$large_sim" ]; then
    large_sim="$(pick_simulator "iPhone 17 Pro" 'iPhone [0-9]+ Pro \(' || true)"
  fi
  if [ -z "$large_sim" ]; then
    large_sim="$(pick_simulator "iPhone 16" 'iPhone [0-9]+ \(' || true)"
  fi
  se_sim="$(ensure_small_simulator || true)"

  if [ -z "$large_sim" ]; then
    echo "No iPhone simulator is available on this machine." >&2
    exit 1
  fi
  echo "Large phone simulator: $large_sim"
  echo "SE simulator: ${se_sim:-none available, skipping}"

  local overall_rc=0
  # Full UAT + screenshots on the large phone only. The SE pass is a
  # short key-screen capture so this workflow stays under ~40 minutes
  # (Codemagic free-tier minutes are limited; TestFlight needs ~25 more).
  run_screenshot_pass "$large_sim" "iphone-16-pro" "$screenshots_dir" "$tests_dir" || overall_rc=$?
  if [ -n "$se_sim" ]; then
    run_screenshot_pass "$se_sim" "iphone-se" "$screenshots_dir" "$tests_dir" \
      "ErdahlFamilyHubUITests/ScreenshotTests/testKeyScreensSE" || overall_rc=$?
  fi

  if [ "$overall_rc" -ne 0 ]; then
    echo "ui-screenshots had failures (exit $overall_rc); see $tests_dir/ui-screenshots.log. Any screenshots already written under $screenshots_dir are kept." >&2
  else
    echo "ui-screenshots finished. Screenshots are under $screenshots_dir."
  fi
  return "$overall_rc"
}

command="${1:-}"
case "$command" in
  check-secrets) check_secrets ;;
  verify-xcode) verify_xcode ;;
  prepare-key-dir) prepare_key_dir ;;
  write-key) write_key ;;
  register-bundle-id) register_bundle_id ;;
  revoke-distribution-certs) revoke_distribution_certs ;;
  prepare-signing) prepare_signing ;;
  resolve-packages) resolve_packages ;;
  archive) archive ;;
  export-ipa) export_ipa ;;
  upload) upload ;;
  cleanup) cleanup ;;
  report-store-setup) report_store_setup ;;
  unit-tests) unit_tests ;;
  ui-smoke) ui_smoke ;;
  ui-scenarios) ui_scenarios ;;
  ui-screenshots) ui_screenshots ;;
  report-crashes) report_crashes ;;
  print-build-number)
    compute_build_number
    echo "$build_number"
    ;;
  *) usage ;;
esac
