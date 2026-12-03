#!/bin/bash
# Builds a personal "Robotron 64 Recompiled.app" from a finished macOS build (docs/BUILD_MACOS.md,
# step 7). Adapted from the Beetle Adventure Racing macOS port (scripts/macos-make-app.sh there).
#
# The app runs without a Terminal window. Settings and saves stay in
# ~/Library/Application Support/Robotron64Recompiled, outside the app, so rebuilding or replacing the
# app keeps them. The game's output goes to ~/Library/Logs/Robotron64Recompiled/game.log.
#
# The app contains game code recompiled from your ROM: keep it for yourself and do not share or
# publish it.
#
# Usage (from the repository root):
#   tools/macos/make_app.sh [--build DIR] [--output DIR] [--install]
#     --build DIR   folder with the built executable (default build-macos/build)
#     --output DIR  where to create the app (default .local)
#     --install     also copy the app to /Applications
#
# Layout, and why each file goes where it does:
#   Contents/MacOS/Robotron64Recompiled       the game (its rpath is @executable_path/lib)
#   Contents/MacOS/lib/SDL2.framework         found through that rpath
#   Contents/MacOS/Robotron64                 launcher script (CFBundleExecutable)
#   Contents/Resources/assets/                recompui loads fonts, stylesheets and images from
#                                             [NSBundle mainBundle].resourcePath + "/assets"
#   Contents/Resources/recompcontrollerdb.txt main.cpp loads both controller databases from that same
#   Contents/Resources/gamecontrollerdb.txt   folder (recompui::file::get_program_path)
#
# The CMake option ROBOTRON_MACOS_BUNDLE builds the template's own bundle instead; that path has not
# been tried on macOS 11.
set -euo pipefail
cd "$(dirname "$0")/../.."

BUILD="build-macos/build"
OUTPUT=".local"
INSTALL=0
while [ $# -gt 0 ]; do
    case "$1" in
        --build) BUILD="$2"; shift 2 ;;
        --output) OUTPUT="$2"; shift 2 ;;
        --install) INSTALL=1; shift ;;
        *) echo "Unknown option: $1" >&2; exit 2 ;;
    esac
done

NAME="Robotron 64 Recompiled"
EXE="Robotron64Recompiled"
DATA_NAME="Robotron64Recompiled"   # programconfig program_id, include/robotron64_config.h
LAUNCHER="Robotron64"
GAME="$BUILD/$EXE"
APP="$OUTPUT/$NAME.app"
ICON_SOURCE="icons/app.png"
VERSION=$(sed -n 's/^project(Robotron64Recompiled VERSION \([0-9.]*\).*/\1/p' CMakeLists.txt)
VERSION=${VERSION:-1.0.0}

[ -x "$GAME" ] || { echo "No game executable at $GAME; run tools/build_macos.sh first." >&2; exit 1; }
for item in lib/SDL2.framework assets recompcontrollerdb.txt gamecontrollerdb.txt; do
    [ -e "$BUILD/$item" ] || { echo "No $item in $BUILD; run tools/build_macos.sh first." >&2; exit 1; }
done

echo "Creating $APP"
mkdir -p "$OUTPUT"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS/lib" "$APP/Contents/Resources"
cp "$GAME" "$APP/Contents/MacOS/$EXE"
ditto "$BUILD/lib/SDL2.framework" "$APP/Contents/MacOS/lib/SDL2.framework"
ditto "$BUILD/assets" "$APP/Contents/Resources/assets"
rm -rf "$APP/Contents/Resources/assets/scss"   # stylesheet sources, not loaded at run time
cp "$BUILD/recompcontrollerdb.txt" "$BUILD/gamecontrollerdb.txt" "$APP/Contents/Resources/"

# The launcher only sends the output to a log file. Finder starts apps with "/" as the working
# directory; the data folder is a safer place for anything that writes relative to it.
cat > "$APP/Contents/MacOS/$LAUNCHER" <<LAUNCHER_SCRIPT
#!/bin/bash
DATA="\$HOME/Library/Application Support/$DATA_NAME"
LOGS="\$HOME/Library/Logs/$DATA_NAME"
mkdir -p "\$DATA" "\$LOGS"
HERE="\$(cd "\$(dirname "\$0")" && pwd)"
cd "\$DATA"
exec "\$HERE/$EXE" "\$@" >"\$LOGS/game.log" 2>&1
LAUNCHER_SCRIPT
chmod +x "$APP/Contents/MacOS/$LAUNCHER"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$NAME</string>
    <key>CFBundleDisplayName</key><string>$NAME</string>
    <key>CFBundleIdentifier</key><string>local.robotron64recompiled</string>
    <key>CFBundleExecutable</key><string>$LAUNCHER</string>
    <key>CFBundleIconFile</key><string>$LAUNCHER</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>11.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.arcade-games</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# icons/app.png is 512x512, so the iconset stops at 512 instead of scaling it up to 1024.
if [ -f "$ICON_SOURCE" ]; then
    TMP="$(mktemp -d)"
    ICONSET="$TMP/$LAUNCHER.iconset"
    mkdir -p "$ICONSET"
    for size in 16 32 128 256; do
        sips -z $size $size "$ICON_SOURCE" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
        double=$((size * 2))
        sips -z $double $double "$ICON_SOURCE" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
    done
    cp "$ICON_SOURCE" "$ICONSET/icon_512x512.png"
    iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/$LAUNCHER.icns"
    rm -rf "$TMP"
else
    echo "Note: no $ICON_SOURCE; the app gets the default icon."
fi

# Sign locally (ad hoc) so macOS treats the bundle as one consistent app.
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "Note: ad hoc signing failed; the app should still run."

if [ "$INSTALL" = 1 ]; then
    rm -rf "/Applications/$NAME.app"
    ditto "$APP" "/Applications/$NAME.app"
    echo "Installed /Applications/$NAME.app"
fi
echo "Done. Settings and saves: ~/Library/Application Support/$DATA_NAME"
echo "Log: ~/Library/Logs/$DATA_NAME/game.log"
