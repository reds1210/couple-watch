#!/bin/bash
# Builds the iPhone app with the embedded watch app and all extensions.
#
# usage: build.sh simulator   Debug, for the iOS and watchOS simulators
#        build.sh device      Release, for real devices, not signed
set -euo pipefail

mode="${1:?usage: build.sh simulator|device}"
cd "$(dirname "$0")/.."

case "$mode" in
  simulator)
    # An ad-hoc signature keeps the entitlements, so app groups and HealthKit work in the simulator.
    settings=(
      -configuration Debug -destination "generic/platform=iOS Simulator"
      ARCHS=arm64 CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=-
    )
    ;;
  device)
    settings=(-configuration Release -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO)
    ;;
  *)
    echo "error: unknown mode $mode" >&2
    exit 64
    ;;
esac

mkdir -p build/logs
log="build/logs/build-$mode.log"

set +e
xcodebuild build -project Couple.xcodeproj -scheme Couple -derivedDataPath build/DerivedData \
  COMPILER_INDEX_STORE_ENABLE=NO "${settings[@]}" 2>&1 |
  tee "$log" | grep --line-buffered -E "(error|warning): |^\*\* "
status=${PIPESTATUS[0]}
set -e

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  if [ "$status" -eq 0 ]; then
    echo "**Build for $mode: ok**" >> "$GITHUB_STEP_SUMMARY"
  else
    {
      echo "**Build for $mode: FAILED**"
      echo '```'
      grep -E "error: " "$log" | sed "s|$PWD/||g" | sort -u | head -60
      echo '```'
    } >> "$GITHUB_STEP_SUMMARY"
  fi
fi
exit "$status"
