#!/bin/bash
# Takes the pictures of both apps on all sizes that matter, one simulator at a time.
#
# Environment: WATCH_SCREENS and PHONE_SCREENS, lists of screen names.
#
# Only a failure of the app or its extensions makes this script fail. When a simulator does not start, which happens
# on the hosted image, the run continues with a warning.
set -uo pipefail
cd "$(dirname "$0")/.."

products=build/DerivedData/Build/Products
watch_app=$products/Debug-watchsimulator/CoupleWatch.app
phone_app=$products/Debug-iphonesimulator/Couple.app
app_failed=0

take() {
  local app=$1 device=$2 status=0
  shift 2
  echo "::group::$device"
  scripts/screenshots.sh "$app" "$device" build/screenshots "$@" || status=$?
  if [ "$status" -eq 75 ]; then
    # A second, fresh simulator usually works.
    status=0
    scripts/screenshots.sh "$app" "$device" build/screenshots "$@" || status=$?
  fi
  echo "::endgroup::"
  case $status in
    0) ;;
    75) echo "::warning title=Screenshots incomplete::$device failed twice for reasons outside the app" ;;
    *) echo "::error title=App failed::$device, see the log of this step"; app_failed=1 ;;
  esac
}

# The lists are meant to split into words.
# shellcheck disable=SC2086
{
  take "$watch_app" "Apple Watch Series 12 (42mm)" $WATCH_SCREENS
  take "$watch_app" "Apple Watch Series 12 (46mm)" $WATCH_SCREENS
  take "$phone_app" "iPhone 13 mini" $PHONE_SCREENS
  take "$phone_app" "iPhone 18 Pro Max" $PHONE_SCREENS
}

# The system also starts the widget extensions. If one of them crashes, no picture shows it.
for report in "$HOME/Library/Logs/DiagnosticReports"/Couple*.ips; do
  [ -e "$report" ] || continue
  cp "$report" build/logs/
  echo "::error title=Crash::$(basename "$report"), see the artifact logs-simulator"
  app_failed=1
done

exit "$app_failed"
