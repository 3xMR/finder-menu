#!/bin/bash
# Builds "Finder Menu.app" into the given directory.
# Usage: scripts/build.sh <output-dir>
set -euo pipefail
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"
cd "$(dirname "$0")/.."

APP="$OUT/Finder Menu.app"
EXT="$APP/Contents/PlugIns/FinderMenuExtension.appex"
TARGET="$(uname -m)-apple-macos13.0"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$EXT/Contents/MacOS" "$EXT/Contents/Resources"
cp Resources/App-Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Resources/Extension-Info.plist "$EXT/Contents/Info.plist"
for lproj in Resources/*.lproj; do
  [ -d "$lproj" ] || continue
  cp -R "$lproj" "$APP/Contents/Resources/"
  cp -R "$lproj" "$EXT/Contents/Resources/"
done

xcrun swiftc -swift-version 5 -O -sdk "$SDK" -target "$TARGET" \
  -module-name FinderMenuExtension -parse-as-library -application-extension \
  -framework Cocoa -framework FinderSync -Xlinker -e -Xlinker _NSExtensionMain \
  Sources/FinderMenuExtension/*.swift Sources/Shared/*.swift -o "$EXT/Contents/MacOS/FinderMenuExtension"
xcrun swiftc -swift-version 5 -O -sdk "$SDK" -target "$TARGET" \
  -module-name FinderMenu -framework Cocoa \
  Sources/FinderMenu/*.swift Sources/Shared/*.swift -o "$APP/Contents/MacOS/FinderMenu"

# Pin the exact certificate, including when another certificate has the same name.
# Existing source builds and CI can still run ad hoc until setup is requested.
pin="$HOME/Library/Application Support/local.findermenu/signing-identity"
identity=-
if [[ -e "$pin" ]]; then
    identity=$(cat "$pin")
    if ! [[ "$identity" =~ ^[0-9A-F]{40}$ ]] ||
       ! security find-identity -v -p codesigning | grep -F "$identity " >/dev/null; then
        echo "Finder Menu signing identity unavailable. Check your keychain and run scripts/setup-signing.sh." >&2
        exit 1
    fi
elif security find-certificate -c "Finder Menu Local Signing" >/dev/null 2>&1; then
    echo "Local certificate found without a configured fingerprint. Run scripts/setup-signing.sh." >&2
    exit 1
fi
codesign --force -s "$identity" --entitlements Resources/Extension.entitlements "$EXT"
codesign --force -s "$identity" "$APP"
codesign --verify --deep --strict "$APP"
if [[ "$identity" != "-" ]]; then
    codesign --verify -R="identifier \"local.findermenu\" and certificate leaf = H\"$identity\"" "$APP"
    codesign --verify -R="identifier \"local.findermenu.extension\" and certificate leaf = H\"$identity\"" "$EXT"
fi
