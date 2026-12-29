#!/usr/bin/env bash
# Builds dist/MPX-Userspace-VERSION-macOS.dmg for Apple silicon and Intel.
#   GO                  the go command (default: go)
#   MPX_SIGN_IDENTITY   a code signing identity (default: ad-hoc)
#   MPX_NOTARY_PROFILE  a notarytool profile; needs a Developer ID identity
#   MPX_BUILD_DIR       build folder (default: build/). codesign refuses files in
#                       folders that iCloud or a similar service keeps in sync.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
GO=${GO:-go}
IDENTITY=${MPX_SIGN_IDENTITY:--}
NOTARY=${MPX_NOTARY_PROFILE:-}
export MPX_BUILD_DIR=${MPX_BUILD_DIR:-$ROOT/build}
VERSION=$(cat "$ROOT/VERSION")
[[ $(plutil -extract CFBundleShortVersionString raw -o - "$ROOT/macos/Info.plist") == "$VERSION" ]] || { echo "Info.plist and VERSION differ" >&2; exit 1; }
SPARKLE=$("$ROOT/scripts/sparkle.sh")
COMMIT=$(git -C "$ROOT" describe --always --dirty --abbrev=12 --exclude='*')
SDK=$(xcrun --sdk macosx --show-sdk-path)
WORK=$MPX_BUILD_DIR/macos
APP="$WORK/stage/MPX Userspace.app"
rm -rf "$WORK"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Licenses" "$APP/Contents/Frameworks" "$ROOT/dist"
SOURCES=()
for name in Lifecycle Profile TunnelStore UpdateController App; do SOURCES+=("$ROOT/macos/$name.swift"); done
for arch in arm64 amd64; do
    swift=$arch; [[ $arch != amd64 ]] || swift=x86_64
    xcrun swiftc -O -swift-version 5 -parse-as-library -target "$swift-apple-macosx13.0" -module-cache-path "$WORK/modules" \
        -file-prefix-map "$ROOT"=. -F "$SPARKLE" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks "${SOURCES[@]}" -o "$WORK/app-$arch"
    (cd "$ROOT/engine" && CGO_ENABLED=1 GOOS=darwin GOARCH=$arch CC="clang -arch $swift -isysroot $SDK -mmacosx-version-min=13.0" \
        "$GO" build -trimpath -buildvcs=false -ldflags="-s -w -X github.com/Dsd1001/mpx-userspace/engine/multipath.SourceID=$COMMIT" -o "$WORK/engine-$arch" ./cmd/mpx-client)
done
lipo -create "$WORK/app-arm64" "$WORK/app-amd64" -output "$APP/Contents/MacOS/MPXUserspace"
strip -S "$APP/Contents/MacOS/MPXUserspace"
lipo -create "$WORK/engine-arm64" "$WORK/engine-amd64" -output "$APP/Contents/Resources/mpx-engine"
ditto "$SPARKLE/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
xattr -cr "$APP/Contents/Frameworks/Sparkle.framework"
cp "$ROOT/macos/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/LICENSE" "$APP/Contents/Resources/Licenses/mpx-userspace.txt"
cp "$SPARKLE/LICENSE" "$APP/Contents/Resources/Licenses/sparkle.txt"
license="$("$GO" env GOROOT)/LICENSE"
[[ -f $license ]] || license="$("$GO" env GOROOT)/../LICENSE" # Homebrew
cp "$license" "$APP/Contents/Resources/Licenses/go.txt"
xcrun swiftc "$ROOT/macos/Icon.swift" -module-cache-path "$WORK/modules" -o "$WORK/icon"
"$WORK/icon" "$WORK/AppIcon.iconset"
iconutil -c icns "$WORK/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
SIGN=(codesign --force --sign "$IDENTITY")
[[ $IDENTITY != "Developer ID"* ]] || SIGN+=(--options runtime --timestamp)
"${SIGN[@]}" "$APP/Contents/Resources/mpx-engine"
"${SIGN[@]}" --deep "$APP"
codesign --verify --deep --strict "$APP"
ln -s /Applications "$WORK/stage/Applications"
DMG=$ROOT/dist/MPX-Userspace-$VERSION-macOS.dmg
hdiutil create -quiet -ov -volname "MPX Userspace" -srcfolder "$WORK/stage" -format UDZO "$DMG"
hdiutil verify -quiet "$DMG"
if [[ -n $NOTARY ]]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY" --wait
    xcrun stapler staple "$DMG"
fi
(cd "$ROOT/dist" && shasum -a 256 "${DMG##*/}" | tee "${DMG##*/}.sha256")
