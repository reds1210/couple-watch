#!/bin/bash
# Temporary. Builds a small watch app around the package, without an Xcode project, and runs it on two simulators.
set -uo pipefail
cd "$(dirname "$0")/.."

with_timeout() { perl -e 'alarm shift; exec @ARGV or die "cannot run $ARGV[0]: $!\n"' "$@"; }

xcodebuild build -scheme CoupleUI -destination "generic/platform=watchOS Simulator" -derivedDataPath "$DERIVED_DATA" \
  ARCHS=arm64 WATCHOS_DEPLOYMENT_TARGET=26.0 > "$LOGS/probe-build.log" 2>&1 || { grep -E "error:" "$LOGS/probe-build.log"; tail -30 "$LOGS/probe-build.log"; exit 1; }
products="$DERIVED_DATA/Build/Products/Debug-watchsimulator"
ls "$products"
package=$(grep -o -E -- '-package-name [^ ]+' "$LOGS/probe-build.log" | sort -u | head -1)
echo "package option: $package"

app="$RUNNER_TEMP/Probe.app"
mkdir -p "$app"
sed 's/#if os(macOS)/#if true/' Sources/CoupleUISnapshots/Proofs.swift > "$RUNNER_TEMP/Proofs.swift"
# shellcheck disable=SC2086
xcrun --sdk watchsimulator swiftc -target arm64-apple-watchos26.0-simulator -swift-version 5 -parse-as-library $package \
  -I "$products" -o "$app/Probe" Probe/ProbeApp.swift "$RUNNER_TEMP/Proofs.swift" "$products/CoupleUI.o" || exit 1
cp -R "$products/CoupleUI_CoupleUI.bundle" "$app/"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>Probe</string>
  <key>CFBundleIdentifier</key><string>com.example.uiprobe</string>
  <key>CFBundleName</key><string>Probe</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleSupportedPlatforms</key><array><string>WatchSimulator</string></array>
  <key>CFBundleDevelopmentRegion</key><string>zh-Hant</string>
  <key>DTPlatformName</key><string>watchsimulator</string>
  <key>MinimumOSVersion</key><string>26.0</string>
  <key>UIDeviceFamily</key><array><integer>4</integer></array>
  <key>WKApplication</key><true/>
  <key>WKWatchOnly</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"

run() {
  local name=$1 slug=$2 type_id runtime udid
  shift 2
  type_id=$(xcrun simctl list devicetypes -j | jq -r --arg name "$name" '.devicetypes[] | select(.name == $name) | .identifier')
  runtime=$(xcrun simctl list runtimes -j | jq -r --arg type "$type_id" '
    [.runtimes[] | select(.isAvailable) | select(any(.supportedDeviceTypes[]?; .identifier == $type))]
    | sort_by(.version | split(".") | map(tonumber)) | last // empty | .identifier')
  echo "$name: $type_id on $runtime"
  udid=$(xcrun simctl create "$slug" "$type_id" "$runtime") || return 1
  with_timeout 420 xcrun simctl bootstatus "$udid" -b > "$LOGS/boot-$slug.log" 2>&1 || echo "::warning::$name did not boot"
  with_timeout 240 xcrun simctl install "$udid" "$app" || return 1
  local screen log launcher waited
  for screen in "$@"; do
    log="$LOGS/probe-$slug-$screen.log"
    xcrun simctl launch --console --terminate-running-process "$udid" com.example.uiprobe -screen "$screen" \
      -AppleLanguages "(zh-Hant-TW)" -AppleLocale zh_TW > "$log" 2>&1 &
    launcher=$!
    waited=0
    until grep -q "probe: ready" "$log" || ! kill -0 "$launcher" 2> /dev/null || [ "$waited" -ge 180 ]; do
      sleep 1
      waited=$((waited + 1))
    done
    sleep 2
    grep "probe:" "$log" || head -20 "$log"
    with_timeout 90 xcrun simctl io "$udid" screenshot --type=png "$PICTURES/simulator-$slug-$screen.png" > /dev/null 2>&1 || echo "no picture"
    xcrun simctl terminate "$udid" com.example.uiprobe > /dev/null 2>&1
    wait "$launcher" 2> /dev/null
  done
  xcrun simctl shutdown "$udid"
  xcrun simctl delete "$udid"
}

run "Apple Watch Series 11 (46mm)" watch-46 type partner numbers
run "Apple Watch Series 11 (42mm)" watch-42 type partner numbers
run "Apple Watch SE 3 (44mm)" watch-44 type partner
run "Apple Watch SE 3 (40mm)" watch-40 type partner
run "Apple Watch Ultra 3 (49mm)" watch-49 type partner
