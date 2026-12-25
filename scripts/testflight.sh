#!/bin/bash
# Signs, archives and uploads one build to TestFlight. Meant for testflight.yml: it runs on a throwaway machine.
#
# Environment (from GitHub secrets, never from the repo):
#   APP_BUNDLE_ID, DEVELOPMENT_TEAM, BUILD_NUMBER
#   LOCATION_PUSH                                  false until Apple has granted the location push entitlement
#   ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8          App Store Connect API key
#   DISTRIBUTION_P12_BASE64, DISTRIBUTION_P12_PASSWORD
#
# The logs of this public repo can be read by everybody, and a certificate carries the legal name of its owner.
# So xcodebuild writes to a file, and only filtered error lines are shown.
#
# Written from Apple's documentation, with https://github.com/martinkearn/wiggle-room (MIT License) as a reference.
set -euo pipefail
cd "$(dirname "$0")/.."

for name in APP_BUNDLE_ID DEVELOPMENT_TEAM BUILD_NUMBER ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8 \
  DISTRIBUTION_P12_BASE64 DISTRIBUTION_P12_PASSWORD; do
  if [ -z "${!name:-}" ]; then
    echo "::error title=Missing setting::$name is not set, see docs/testflight-setup.md"
    exit 1
  fi
done

umask 077
work="$(mktemp -d "${RUNNER_TEMP:-/tmp}/signing.XXXXXX")"
keychain="$work/signing.keychain-db"
installed_profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"

cleanup() {
  security delete-keychain "$keychain" > /dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

step() { echo "==> $1"; }

# <description> <command...>: runs quietly and shows only filtered errors when it fails.
quietly() {
  local description=$1 log
  shift
  log="$work/$(echo "$description" | tr -cs '[:alnum:]' '-').log"
  step "$description"
  if ! "$@" > "$log" 2>&1; then
    echo "::error title=$description failed::see the filtered errors below"
    grep -i -E "error|unable|denied|doesn't|invalid" "$log" | sort -u | redact | head -40 || true
    exit 1
  fi
}

redact() { OWNER="$owner" perl -pe 's/\Q$ENV{OWNER}\E/<owner>/g; s/\Q$ENV{DEVELOPMENT_TEAM}\E/<team>/g'; }

# MARK: Certificate

step "Import the certificate"
printf '%s' "$ASC_KEY_P8" > "$work/api-key.p8"
printf '%s' "$DISTRIBUTION_P12_BASE64" | base64 --decode > "$work/distribution.p12"
/usr/bin/openssl pkcs12 -in "$work/distribution.p12" -passin env:DISTRIBUTION_P12_PASSWORD -clcerts -nokeys \
  > "$work/certificate.pem" 2> /dev/null
# The common name is "Apple Distribution: <legal name> (<team>)". The name must never reach the log, whatever its
# alphabet, so it is read without escapes.
owner="$(/usr/bin/openssl x509 -in "$work/certificate.pem" -noout -subject -nameopt multiline,utf8,-esc_msb |
  sed -n -e 's/^ *commonName *= *//' -e 's/^Apple Distribution: \(.*\) (.*)$/\1/p')"
if [ -z "$owner" ]; then
  echo "::error::DISTRIBUTION_P12_BASE64 does not contain an Apple Distribution certificate"
  exit 1
fi
echo "::add-mask::$owner"

# A password is of no use here: it would sit next to the keychain on a machine that is deleted after this job. An
# empty one also avoids https://github.com/actions/runner-images/issues/14837.
security create-keychain -p "" "$keychain"
security set-keychain-settings "$keychain"
security unlock-keychain -p "" "$keychain"
security import "$work/distribution.p12" -k "$keychain" -f pkcs12 -P "$DISTRIBUTION_P12_PASSWORD" \
  -T /usr/bin/codesign > /dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "" "$keychain" > /dev/null
# shellcheck disable=SC2046 # the list is one quoted path per line
security list-keychains -d user -s "$keychain" $(security list-keychains -d user | tr -d '"')

# MARK: Profiles

step "Prepare the provisioning profiles"
ASC_KEY_PATH="$work/api-key.p8" node scripts/signing/appstoreconnect.mjs profiles "$work/certificate.pem" "$work/profiles"
mkdir -p "$installed_profiles"
cp "$work"/profiles/*.mobileprovision "$installed_profiles/"

# MARK: Archive

export APPSTORE_SIGNING=true
quietly "Generate the project" scripts/generate-project.sh
archive="$work/Couple.xcarchive"
quietly "Archive" xcodebuild archive -project Couple.xcodeproj -scheme Couple -configuration Release \
  -destination "generic/platform=iOS" -archivePath "$archive" -derivedDataPath build/DerivedData \
  COMPILER_INDEX_STORE_ENABLE=NO
quietly "Check the bundles" scripts/check-bundle.sh "$archive/Products/Applications/Couple.app" "$APP_BUNDLE_ID"
quietly "Check the signatures" codesign --verify --deep --strict "$archive/Products/Applications/Couple.app"

# MARK: Upload

suffixes=("" .widgets .notify .watchkitapp .watchkitapp.widgets .watchkitapp.notify)
if [ "${LOCATION_PUSH:-true}" != false ]; then suffixes+=(.location); fi

options="$work/ExportOptions.plist"
{
  cat << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$DEVELOPMENT_TEAM</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Apple Distribution</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
  <key>provisioningProfiles</key>
  <dict>
PLIST
  for suffix in "${suffixes[@]}"; do
    echo "    <key>$APP_BUNDLE_ID$suffix</key><string>Couple CI $APP_BUNDLE_ID$suffix</string>"
  done
  cat << PLIST
  </dict>
</dict>
</plist>
PLIST
} > "$options"
plutil -lint "$options" > /dev/null

quietly "Upload to App Store Connect" xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$options" \
  -exportPath "$work/export" -authenticationKeyPath "$work/api-key.p8" -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID"

echo "Uploaded build $BUILD_NUMBER. App Store Connect needs some minutes to process it."
