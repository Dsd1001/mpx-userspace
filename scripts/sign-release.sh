#!/usr/bin/env bash
# Writes the signed update files the installed apps look for, on macOS:
#   dist/appcast.xml          for dist/MPX-Userspace-VERSION-macOS.dmg
#   dist/windows-update.json  for dist/MPX-Userspace-VERSION-Windows-Setup.exe
# MPX_UPDATE_KEY names the file with the private update key. Its public half is
# in macos/Info.plist and windows/main.go.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
KEY=${MPX_UPDATE_KEY:?the file with the private update key}
VERSION=$(cat "$ROOT/VERSION")
BUILD=$(plutil -extract CFBundleVersion raw -o - "$ROOT/macos/Info.plist")
SIGN=$("$ROOT/scripts/sparkle.sh")/bin/sign_update
REPO=https://github.com/Dsd1001/mpx-userspace
cd "$ROOT/dist"
DMG=MPX-Userspace-$VERSION-macOS.dmg
EXE=MPX-Userspace-$VERSION-Windows-Setup.exe
sign() { "$SIGN" --ed-key-file "$KEY" -p "$1"; }
size() { stat -f %z "$1"; }
if [[ -f $DMG ]]; then
    cat > appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>MPX Userspace</title>
    <item>
      <title>$VERSION</title>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
      <sparkle:releaseNotesLink>$REPO/releases/tag/v$VERSION</sparkle:releaseNotesLink>
      <enclosure url="$REPO/releases/download/v$VERSION/$DMG" length="$(size "$DMG")" type="application/octet-stream" sparkle:edSignature="$(sign "$DMG")" />
    </item>
  </channel>
</rss>
XML
    xmllint --noout appcast.xml
    echo dist/appcast.xml
fi
if [[ -f $EXE ]]; then
    printf '{\n  "version": "%s",\n  "url": "%s",\n  "sha256": "%s",\n  "size": %s,\n  "ed25519_signature": "%s"\n}\n' \
        "$VERSION" "$REPO/releases/download/v$VERSION/$EXE" "$(shasum -a 256 "$EXE" | cut -d' ' -f1)" "$(size "$EXE")" "$(sign "$EXE")" > windows-update.json
    echo dist/windows-update.json
fi
