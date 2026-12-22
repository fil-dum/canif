#!/bin/zsh
# Compile Canif et assemble build/Canif.app.
# Usage: scripts/bundle.sh [debug|release]   (défaut: release)
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
APP="${APP:-build/Canif.app}"

# Sans Xcode, le SDK macOS 27 ne compile pas SwiftUI (@State y est une macro dont le
# plugin n'est livré qu'avec Xcode). On compile alors avec les outils en ligne de commande
# contre leur SDK 26.5, même si xcode-select pointe encore vers un Xcode désinstallé.
SDK_FLAGS=()
if [ ! -d "$(xcode-select -p 2>/dev/null)" ] || ! xcode-select -p | grep -q "Xcode"; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
    SDK_FLAGS=(--sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk)
fi

swift build -c "$CONFIG" --product Canif "${SDK_FLAGS[@]}"
swift build -c "$CONFIG" --product claude-signal "${SDK_FLAGS[@]}"
BIN="$(swift build -c "$CONFIG" --show-bin-path "${SDK_FLAGS[@]}")/Canif"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Canif"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
mkdir -p "$APP/Contents/Resources/en.lproj" "$APP/Contents/Resources/fr.lproj"
# Textes des demandes de permission de macOS (l'anglais est dans Info.plist).
cp Resources/Info/fr.lproj/InfoPlist.strings "$APP/Contents/Resources/fr.lproj/"

# Le relais vers la piste en cours est chargé par `perl`, qui est en arm64e: SwiftPM ne sait pas
# compiler une seule cible pour cette architecture.
mkdir -p "$APP/Contents/Frameworks"
swiftc -O -target arm64e-apple-macos26.0 "${SDK_FLAGS[@]/#--sdk/-sdk}" -emit-library -module-name NowPlayingRelay \
    -Xlinker -install_name -Xlinker @rpath/libNowPlayingRelay.dylib \
    -o "$APP/Contents/Frameworks/libNowPlayingRelay.dylib" Sources/NowPlayingRelay/Relay.swift

# Le messager de Claude Code; canif le copie dans Application Support (module Claude).
mkdir -p "$APP/Contents/Helpers"
cp "$(dirname "$BIN")/claude-signal" "$APP/Contents/Helpers/"

# Les licences de l'app et de ses composants accompagnent l'app, comme elles le demandent.
{
    cat LICENSE
    for dep in FluidAudio WhisperKit; do
        printf '\n\n===== %s =====\n\n' "$dep"
        find ".build/checkouts/$dep" -maxdepth 3 -type f \( -name 'LICENSE*' -o -name 'NOTICES*' -o -path '*/ThirdPartyLicenses/*' \) \
            -not -path '*/Examples/*' -not -path '*/Sources/*' -exec cat {} +
    done
} > "$APP/Contents/Resources/LICENCES.txt"

# Signature: l'identité « Canif Dev » si elle existe dans le trousseau (permissions
# conservées d'un build à l'autre), sinon signature ad hoc (macOS redemande
# Accessibilité après chaque build).
IDENTITY="-"
if security find-identity -p codesigning 2>/dev/null | grep -q "Canif Dev"; then
    IDENTITY="Canif Dev"
fi
codesign --force --sign "$IDENTITY" "$APP/Contents/Frameworks/libNowPlayingRelay.dylib"
codesign --force --sign "$IDENTITY" --identifier com.dumelix.canif.claude-signal "$APP/Contents/Helpers/claude-signal"
codesign --force --sign "$IDENTITY" --identifier com.dumelix.canif "$APP"

echo "OK: $APP (signature: $IDENTITY)"
