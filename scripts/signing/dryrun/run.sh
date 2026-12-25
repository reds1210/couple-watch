#!/bin/bash
# Temporary: runs testflight.sh with a self-signed certificate and a made-up App Store Connect to see how far it gets.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here/../../.."
work="$(mktemp -d)"
mkdir -p "$work/mock"
password=dry-run
unset GITHUB_STEP_SUMMARY

cat > "$work/openssl.cnf" << 'CNF'
[req]
distinguished_name = dn
x509_extensions = ext
[dn]
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
/usr/bin/openssl version
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 30 -config "$work/openssl.cnf" \
  -subj "/C=US/O=Test Person/OU=ABCDE12345/CN=Apple Distribution: Test Person (ABCDE12345)" \
  -keyout "$work/key.pem" -out "$work/cert.pem" 2> /dev/null
P12_PASSWORD=$password /usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" \
  -out "$work/distribution.p12" -name "Apple Distribution" -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 \
  -passout env:P12_PASSWORD
/usr/bin/openssl ecparam -name prime256v1 -genkey -noout 2> /dev/null |
  /usr/bin/openssl pkcs8 -topk8 -nocrypt -out "$work/key.p8"
node -e '
  const fs = require("fs"), { X509Certificate } = require("crypto");
  const x = new X509Certificate(fs.readFileSync(process.argv[1]));
  fs.writeFileSync(process.argv[2], JSON.stringify({ bundleIds: [], capabilities: {}, profiles: [], calls: [], certificates: [
    { type: "certificates", id: "CERT1", attributes: { certificateType: "DISTRIBUTION", certificateContent: x.raw.toString("base64") } }] }));
' "$work/cert.pem" "$work/mock/state.json"

echo; echo "######## 1. codesign with a temporary keychain"
keychain="$work/test.keychain-db"
security create-keychain -p "" "$keychain" && echo "create ok"
security set-keychain-settings "$keychain" && echo "settings ok"
security unlock-keychain -p "" "$keychain" && echo "unlock ok"
security import "$work/distribution.p12" -k "$keychain" -f pkcs12 -P "$password" -T /usr/bin/codesign && echo "import ok"
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "" "$keychain" > /dev/null && echo "partition ok"
before="$(security list-keychains -d user | tr -d '"')"
# shellcheck disable=SC2086
security list-keychains -d user -s "$keychain" $before
security find-identity -p codesigning "$keychain"
cp /bin/ls "$work/ls"
perl -e 'alarm shift; exec @ARGV' 60 codesign --force --sign "Apple Distribution: Test Person (ABCDE12345)" \
  --timestamp=none "$work/ls"; echo "codesign exit $?"
codesign -dvv "$work/ls" 2>&1 | grep -E "Authority|TeamIdentifier|Signature"
# shellcheck disable=SC2086
security list-keychains -d user -s $before
security delete-keychain "$keychain"

echo; echo "######## 1b. a name in another alphabet"
cat > "$work/utf8.cnf" << 'CNF'
[req]
distinguished_name = dn
prompt = no
utf8 = yes
string_mask = utf8only
[dn]
CN = Apple Distribution: 測試 Person (ABCDE12345)
CNF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 30 -config "$work/utf8.cnf" -keyout "$work/k.pem" -out "$work/c.pem" 2> /dev/null
/usr/bin/openssl x509 -in "$work/c.pem" -noout -subject -nameopt multiline,utf8,-esc_msb |
  sed -n -e 's/^ *commonName *= *//' -e 's/^Apple Distribution: \(.*\) (.*)$/\1/p'

echo; echo "######## 2. testflight.sh"
APP_BUNDLE_ID=dev.example.couple DEVELOPMENT_TEAM=ABCDE12345 BUILD_NUMBER=7.1 LOCATION_PUSH=false \
  ASC_KEY_ID=KEY0000001 ASC_ISSUER_ID=issuer ASC_KEY_P8="$(cat "$work/key.p8")" \
  DISTRIBUTION_P12_BASE64="$(base64 < "$work/distribution.p12")" DISTRIBUTION_P12_PASSWORD=$password \
  MOCK_DIR="$work/mock" NODE_OPTIONS="--import=file://$here/mock.mjs" scripts/testflight.sh
echo "testflight.sh exit $?"
security list-keychains -d user
ls "${RUNNER_TEMP:-/tmp}" | grep signing || echo "temporary folder is gone"
ls "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" | head -3

echo; echo "######## 3. unsigned archive without the location push extension"
export LOCATION_PUSH=false
APPSTORE_SIGNING=true scripts/generate-project.sh > /dev/null
for target in Couple CoupleWidgets CoupleNotify CoupleWatch CoupleWatchWidgets CoupleWatchNotify; do
  xcodebuild -project Couple.xcodeproj -target "$target" -configuration Release -showBuildSettings 2> /dev/null |
    grep -E "^ +(CODE_SIGN_STYLE|CODE_SIGN_IDENTITY|PROVISIONING_PROFILE_SPECIFIER|CODE_SIGN_ENTITLEMENTS|SKIP_INSTALL|ARCHS) ="
done
scripts/generate-project.sh > /dev/null
xcodebuild archive -project Couple.xcodeproj -scheme Couple -configuration Release -destination "generic/platform=iOS" \
  -archivePath "$work/Couple.xcarchive" -derivedDataPath build/DerivedDataArchive CODE_SIGNING_ALLOWED=NO \
  COMPILER_INDEX_STORE_ENABLE=NO 2>&1 | grep -E "(error|warning): |^\*\* " | sort -u | head -20
plutil -p "$work/Couple.xcarchive/Info.plist"
find "$work/Couple.xcarchive/Products" -maxdepth 4
ls "$work/Couple.xcarchive/dSYMs"
scripts/check-bundle.sh "$work/Couple.xcarchive/Products/Applications/Couple.app"

find "$work/Couple.xcarchive/Products" -name Info.plist -path "*CoupleW*" -o -name Info.plist -path "*Couple.app/Info.plist" | while read -r f; do
  echo "== ${f#*Applications/}"
  plutil -p "$f" | grep -v -E "BuildMachine|DTCompiler|DTSDK|DTXcode|DTPlatformBuild"
done
for f in build/generated/*.entitlements; do echo "== $f"; plutil -p "$f"; done

echo; echo "######## 4. export options"
xcodebuild -help | sed -n '/Available keys for -exportOptionsPlist/,$p'
exit 0
