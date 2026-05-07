#!/usr/bin/env bash
#
# Build, sign, notarize, staple, and zip SC Drop for distribution.
#
# Prereqs (one-time):
#   1. Secrets.xcconfig must exist with DEVELOPMENT_TEAM set to your 10-char
#      Apple Team ID. Copy from Secrets.example.xcconfig if you haven't yet.
#   2. Developer ID Application certificate in your login keychain.
#      Xcode -> Settings -> Accounts -> [your Apple ID] -> Manage Certificates -> +
#   3. App-specific password from https://appleid.apple.com -> Sign-In & Security
#   4. Stored notary profile so this script never asks for your password:
#        xcrun notarytool store-credentials scdrop-notary \
#          --apple-id "you@example.com" \
#          --team-id <YOUR_TEAM_ID> \
#          --password "abcd-efgh-ijkl-mnop"
#
# Usage:
#   ./scripts/dist.sh
#
# Override the keychain profile name with NOTARY_PROFILE=<name> if you used a
# different name in step 4.

set -euo pipefail

cd "$(dirname "$0")/.."

SCHEME="ScDrop"
PROJECT="SC Drop.xcodeproj"
ARCHIVE_PATH="build/SC Drop.xcarchive"
EXPORT_DIR="build/export"
EXPORT_OPTIONS="build/ExportOptions.plist"
APP_PATH="$EXPORT_DIR/SC Drop.app"
ZIP_PATH="build/SC Drop.zip"
NOTARY_PROFILE="${NOTARY_PROFILE:-scdrop-notary}"
SECRETS_FILE="Secrets.xcconfig"

if [[ ! -f "$SECRETS_FILE" ]]; then
  echo "$SECRETS_FILE not found. Copy Secrets.example.xcconfig to $SECRETS_FILE and fill in your values."
  exit 1
fi

TEAM_ID=$(grep -E '^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=' "$SECRETS_FILE" \
          | head -1 | sed -E 's/^[^=]*=[[:space:]]*//; s/[[:space:]]*$//')

if [[ -z "$TEAM_ID" || "$TEAM_ID" == "your_apple_team_id_here" ]]; then
  echo "DEVELOPMENT_TEAM is not set in $SECRETS_FILE."
  echo "Set it to your 10-character Apple Team ID (developer.apple.com -> Membership)."
  exit 1
fi

if [[ ! -d "$PROJECT" ]]; then
  echo "$PROJECT not found. Run xcodegen first."
  exit 1
fi

if ! security find-identity -v -p codesigning | grep -q "Developer ID Application"; then
  echo "No 'Developer ID Application' certificate found in keychain."
  echo "Create one in Xcode -> Settings -> Accounts -> Manage Certificates -> +."
  exit 1
fi

if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
  echo "Notary keychain profile '$NOTARY_PROFILE' not found."
  echo "Create it once with:"
  echo "  xcrun notarytool store-credentials $NOTARY_PROFILE \\"
  echo "    --apple-id \"you@example.com\" \\"
  echo "    --team-id $TEAM_ID \\"
  echo "    --password \"<app-specific-password>\""
  exit 1
fi

rm -rf build
mkdir -p build

# Generate ExportOptions.plist with the team ID baked in. We don't commit this
# file because it would otherwise leak the team ID into the public repo.
cat > "$EXPORT_OPTIONS" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>developer-id</string>
    <key>signingStyle</key>
    <string>manual</string>
    <key>teamID</key>
    <string>${TEAM_ID}</string>
    <key>signingCertificate</key>
    <string>Developer ID Application</string>
    <key>destination</key>
    <string>export</string>
</dict>
</plist>
EOF

echo "==> Archiving..."
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -archivePath "$ARCHIVE_PATH" \
  archive

echo "==> Exporting..."
xcodebuild \
  -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportOptionsPlist "$EXPORT_OPTIONS" \
  -exportPath "$EXPORT_DIR"

if [[ ! -d "$APP_PATH" ]]; then
  echo "Export did not produce $APP_PATH"
  exit 1
fi

echo "==> Zipping for notary..."
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"

echo "==> Submitting to Apple notary (this can take a few minutes)..."
xcrun notarytool submit "$ZIP_PATH" \
  --keychain-profile "$NOTARY_PROFILE" \
  --wait

echo "==> Stapling..."
xcrun stapler staple "$APP_PATH"
xcrun stapler validate "$APP_PATH"

echo "==> Re-zipping stapled .app for distribution..."
rm "$ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"

echo
echo "Done."
echo "  Notarized .app: $APP_PATH"
echo "  Distributable:  $ZIP_PATH"
echo
echo "Send the .zip to your colleagues. They drag the .app to /Applications and double-click."
