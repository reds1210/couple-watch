#!/bin/bash
# Boots one fresh simulator, opens every listed screen of an app in demo mode and takes a picture of it.
#
# usage: screenshots.sh <app bundle> <device type name> <output directory> <screen>...
#
# exit codes: 0   all pictures taken
#             1   the app crashed, or a screen never appeared
#             75  the simulator itself failed (known to happen on hosted runners)
set -uo pipefail

app="${1:?app bundle}"; device_name="${2:?device type name}"; output="${3:?output directory}"
shift 3

readonly INFRASTRUCTURE=75
slug=$(echo "$device_name" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-//; s/-$//')
bundle_id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Info.plist") || exit 1
mkdir -p "$output" build/logs

# macOS has no timeout(1).
with_timeout() { perl -e 'alarm shift; exec @ARGV or die "cannot run $ARGV[0]: $!\n"' "$@"; }

summary() {
  echo "$1"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then echo "- $1" >> "$GITHUB_STEP_SUMMARY"; fi
}

# The newest installed runtime that supports this device type. Xcode 27.3 has no 27.3 runtime on the image.
type_id=$(xcrun simctl list devicetypes -j |
  jq -r --arg name "$device_name" '.devicetypes[] | select(.name == $name) | .identifier')
runtime=$(xcrun simctl list runtimes -j | jq -c --arg type "$type_id" '
  [.runtimes[] | select(.isAvailable) | select(any(.supportedDeviceTypes[]?; .identifier == $type))]
  | sort_by(.version | split(".") | map(tonumber)) | last // empty | {identifier, name}')
if [ -z "$type_id" ] || [ -z "$runtime" ]; then
  summary "$device_name: no simulator runtime supports it"
  exit $INFRASTRUCTURE
fi
runtime_id=$(echo "$runtime" | jq -r .identifier)
runtime_name=$(echo "$runtime" | jq -r .name)

udid=$(xcrun simctl create "couple-$slug" "$type_id" "$runtime_id") || exit $INFRASTRUCTURE
trap 'xcrun simctl shutdown "$udid" > /dev/null 2>&1; xcrun simctl delete "$udid" > /dev/null 2>&1' EXIT

started=$(date +%s)
if ! with_timeout 420 xcrun simctl bootstatus "$udid" -b > "build/logs/boot-$slug.log" 2>&1; then
  summary "$device_name ($runtime_name): did not boot within 7 minutes"
  exit $INFRASTRUCTURE
fi
echo "$device_name booted after $(($(date +%s) - started)) s, load $(sysctl -n vm.loadavg)"

if ! with_timeout 240 xcrun simctl install "$udid" "$app"; then
  summary "$device_name ($runtime_name): could not install the app"
  exit $INFRASTRUCTURE
fi

result=0
taken=0
for screen in "$@"; do
  log="build/logs/app-$slug-$screen.log"
  xcrun simctl launch --console --terminate-running-process "$udid" "$bundle_id" \
    -demo -screen "$screen" -AppleLanguages "(zh-Hant-TW)" -AppleLocale zh_TW > "$log" 2>&1 &
  launcher=$!

  waited=0
  until grep -q "couple-screen-ready $screen" "$log" || ! kill -0 "$launcher" 2> /dev/null || [ "$waited" -ge 240 ]; do
    sleep 1
    waited=$((waited + 1))
  done

  if grep -q "couple-screen-ready $screen" "$log" && kill -0 "$launcher" 2> /dev/null; then
    sleep 2
    if with_timeout 90 xcrun simctl io "$udid" screenshot --type=png "$output/$slug-$screen.png" > /dev/null 2>&1; then
      echo "$slug-$screen.png after $waited s"
      taken=$((taken + 1))
    else
      summary "$device_name ($runtime_name): no picture of $screen"
      result=$INFRASTRUCTURE
    fi
  elif grep -q "An error was encountered processing the command" "$log"; then
    summary "$device_name ($runtime_name): the simulator could not launch $screen"
    sed 's/^/    /' "$log" | head -20
    result=$INFRASTRUCTURE
  else
    summary "$device_name ($runtime_name): **the app failed on screen $screen** after $waited s"
    sed 's/^/    /' "$log" | tail -40
    result=1
  fi

  xcrun simctl terminate "$udid" "$bundle_id" > /dev/null 2>&1
  wait "$launcher" 2> /dev/null
  [ "$result" -eq 1 ] && break
done

# What the system logged about our processes, the extensions included.
with_timeout 120 xcrun simctl spawn "$udid" log show --last 30m --style compact \
  --predicate 'process BEGINSWITH "Couple"' > "build/logs/system-$slug.log" 2>&1

summary "$device_name ($runtime_name): $taken of $# screens, $(($(date +%s) - started)) s"
exit "$result"
