#!/bin/bash
# Generates Couple.xcodeproj from project.yml with a pinned XcodeGen.
#
# Environment (all optional):
#   APP_BUNDLE_ID      base bundle identifier, default dev.example.couple
#   DEVELOPMENT_TEAM   Apple team id, default empty
#   BUILD_NUMBER       CFBundleVersion, default 1
#   APPSTORE_SIGNING   true adds project-signing.yml
#   LOCATION_PUSH      false leaves out the location push extension
set -euo pipefail

XCODEGEN_VERSION=2.49.1
XCODEGEN_SHA256=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b
XCODEGEN_URL="https://github.com/yonaskolb/XcodeGen/releases/download/$XCODEGEN_VERSION/xcodegen.zip"

export APP_BUNDLE_ID="${APP_BUNDLE_ID:-dev.example.couple}"
export DEVELOPMENT_TEAM="${DEVELOPMENT_TEAM:-}"
export BUILD_NUMBER="${BUILD_NUMBER:-1}"
export APPSTORE_SIGNING="${APPSTORE_SIGNING:-false}"
export LOCATION_PUSH="${LOCATION_PUSH:-true}"

root="$(cd "$(dirname "$0")/.." && pwd)"
tools="$root/build/tools/xcodegen-$XCODEGEN_VERSION"

if [ ! -x "$tools/xcodegen/bin/xcodegen" ]; then
  mkdir -p "$tools"
  curl --fail --silent --show-error --location --retry 3 --output "$tools/xcodegen.zip" "$XCODEGEN_URL"
  echo "$XCODEGEN_SHA256  $tools/xcodegen.zip" | shasum -a 256 --check --status || {
    echo "error: checksum of XcodeGen $XCODEGEN_VERSION does not match" >&2
    rm -f "$tools/xcodegen.zip"
    exit 1
  }
  unzip -q -o "$tools/xcodegen.zip" -d "$tools"
fi

cd "$root"
"$tools/xcodegen/bin/xcodegen" generate --spec project.yml
echo "Generated Couple.xcodeproj for $APP_BUNDLE_ID"
