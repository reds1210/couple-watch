#!/bin/bash
# Checks that a built iPhone app contains the watch app and every extension in the right place.
#
# usage: check-bundle.sh <Couple.app> [base bundle identifier]
#
# Environment: LOCATION_PUSH=false when the location push extension was left out.
set -euo pipefail

app="${1:?path to Couple.app}"
base="${2:-${APP_BUNDLE_ID:-dev.example.couple}}"
failures=0

fail() { echo "error: $1" >&2; failures=$((failures + 1)); }
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Info.plist" 2> /dev/null || true; }

expect() {
  local actual
  actual=$(plist "$1" "$2")
  if [ "$actual" != "$3" ]; then fail "$(basename "$1"): $2 is '$actual', expected '$3'"; fi
}

# <bundle> <identifier> <platform> <extension point or ->
check_bundle() {
  local bundle=$1 executable
  if [ ! -d "$bundle" ]; then fail "missing $bundle"; return; fi
  expect "$bundle" CFBundleIdentifier "$2"
  expect "$bundle" DTPlatformName "$3"
  expect "$bundle" MinimumOSVersion 27.0
  expect "$bundle" CFBundleShortVersionString "$(plist "$app" CFBundleShortVersionString)"
  expect "$bundle" CFBundleVersion "$(plist "$app" CFBundleVersion)"
  if [ "$4" != "-" ]; then expect "$bundle" NSExtension:NSExtensionPointIdentifier "$4"; fi
  if [ ! -f "$bundle/PrivacyInfo.xcprivacy" ]; then fail "$(basename "$bundle"): no privacy manifest"; fi
  executable="$bundle/$(plist "$bundle" CFBundleExecutable)"
  if [ -f "$executable" ]; then
    echo "ok: ${bundle#"$(dirname "$app")/"} ($2, $(lipo -archs "$executable"))"
  else
    fail "$(basename "$bundle"): no executable"
  fi
}

# <directory> <expected names...>: nothing missing, nothing extra
check_contents() {
  local directory=$1 actual expected
  shift
  actual=$(ls "$directory" 2> /dev/null | sort | tr '\n' ' ')
  expected=$(printf '%s\n' "$@" | sort | tr '\n' ' ')
  if [ "$actual" != "$expected" ]; then fail "$directory contains '$actual', expected '$expected'"; fi
}

watch="$app/Watch/CoupleWatch.app"

check_bundle "$app" "$base" iphoneos -
check_bundle "$app/PlugIns/CoupleWidgets.appex" "$base.widgets" iphoneos com.apple.widgetkit-extension
check_bundle "$app/PlugIns/CoupleNotify.appex" "$base.notify" iphoneos com.apple.usernotifications.service
check_bundle "$watch" "$base.watchkitapp" watchos -
check_bundle "$watch/PlugIns/CoupleWatchWidgets.appex" "$base.watchkitapp.widgets" watchos com.apple.widgetkit-extension
check_bundle "$watch/PlugIns/CoupleWatchNotify.appex" "$base.watchkitapp.notify" watchos com.apple.usernotifications.service

if [ "${LOCATION_PUSH:-true}" = false ]; then
  check_contents "$app/PlugIns" CoupleNotify.appex CoupleWidgets.appex
else
  check_bundle "$app/PlugIns/CoupleLocation.appex" "$base.location" iphoneos com.apple.location.push.service
  check_contents "$app/PlugIns" CoupleLocation.appex CoupleNotify.appex CoupleWidgets.appex
fi
check_contents "$app/Watch" CoupleWatch.app
check_contents "$watch/PlugIns" CoupleWatchNotify.appex CoupleWatchWidgets.appex

expect "$watch" WKApplication true
expect "$watch" WKCompanionAppBundleIdentifier "$base"
expect "$watch" WKRunsIndependentlyOfCompanionApp true

if [ "$failures" -gt 0 ]; then
  echo "$failures problem(s) in $app" >&2
  exit 1
fi
echo "All bundles are in place."
