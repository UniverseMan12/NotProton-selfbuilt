#!/bin/bash
# Builds NotProton.app from this tree, taking the prebuilt components (notproton.dylib,
# lsteamclient, steam.exe shim, fonts) from the official v1.3.0 release instead of
# running 'make bridge' and 'make fonts'.
#
#   ./build-app.sh
#
# Output: $WORK/app-out/NotProton.app. Automatic Sparkle updates are off, since the
# official update does not know the self-built runner.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
WORK=${WORK:-$repo/wine-build}
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

TAG=v1.3.0
ZIP_SHA256=e00bbdef74e4300678f768262cabbb7a7bd6b56bc9e9ccc29cd2bb20d266639a

say() { echo "==> $*"; }

rel="$WORK/release-1.3.0"
mkdir -p "$rel"
if [ ! -f "$rel/NotProton.zip" ]; then
    say "downloading the official $TAG release"
    curl -fL -o "$rel/NotProton.zip" "https://github.com/NotProtonNot/NotProton/releases/download/$TAG/NotProton.zip"
fi
echo "$ZIP_SHA256  $rel/NotProton.zip" | shasum -a 256 -c -
rm -rf "$rel/extracted"
mkdir -p "$rel/extracted"
ditto -x -k "$rel/NotProton.zip" "$rel/extracted"
REL="$rel/extracted/NotProton.app"
RELRES="$REL/Contents/Resources/NotProtonApp_NotProtonApp.bundle/Contents/Resources"

# The release components only fit if the release was built from this source.
cmp "$RELRES/payload/run" "$repo/dylib/feats/compat_run.sh"
diff -rq "$RELRES/payload/signatures/macos.arm64" "$repo/signatures/macos.arm64"

say "staging the release payload"
rm -rf "$repo/app/Sources/NotProtonApp/Resources/payload"
ditto "$RELRES/payload" "$repo/app/Sources/NotProtonApp/Resources/payload"

say "swift build"
rm -rf "$repo/app/.build/out"
swift build --package-path "$repo/app" -c release
BIN=$(swift build --package-path "$repo/app" -c release --show-bin-path)

B="$WORK/app-out/NotProton.app"
rm -rf "$B"
mkdir -p "$B/Contents/MacOS" "$B/Contents/Resources" "$B/Contents/Frameworks"
cp "$repo/app/Info.plist" "$B/Contents/Info.plist"
/usr/libexec/PlistBuddy \
    -c "Set :CFBundleShortVersionString 1.3.0-selfbuilt" -c "Set :CFBundleVersion 1.3.0" \
    -c "Add :SUEnableAutomaticChecks bool false" -c "Add :SUAutomaticallyUpdate bool false" \
    "$B/Contents/Info.plist"
cp "$BIN/NotProtonApp" "$B/Contents/MacOS/NotProtonApp"
ditto "$BIN/Sparkle.framework" "$B/Contents/Frameworks/Sparkle.framework"
install_name_tool -add_rpath @executable_path/../Frameworks "$B/Contents/MacOS/NotProtonApp"
xcrun vtool -set-build-version macos 15.0 "$(xcrun --sdk macosx --show-sdk-version)" \
    -replace -output "$B/Contents/MacOS/NotProtonApp" "$B/Contents/MacOS/NotProtonApp"
cp -R "$BIN/NotProtonApp_NotProtonApp.bundle" "$B/Contents/Resources/"
# English only: English is the development language, so dropping the translations
# leaves every string in English regardless of the system language.
rm -rf "$B/Contents/Resources/NotProtonApp_NotProtonApp.bundle/Contents/Resources/"*.lproj
cp "$REL/Contents/Resources/Assets.car" "$REL/Contents/Resources/NotProton.icns" "$B/Contents/Resources/"
diff -rq "$repo/app/Sources/NotProtonApp/Resources/payload" \
    "$B/Contents/Resources/NotProtonApp_NotProtonApp.bundle/Contents/Resources/payload"
codesign -f -s - "$B"
codesign --verify --strict "$B"
say "done: $B"
