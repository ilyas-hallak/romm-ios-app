#!/bin/bash
# Fetches a tvOS libretro core from the libretro buildbot and wraps it as
# Vendor/Libretro/<core>_libretro_tvos.xcframework.
#
# Usage: scripts/fetch-tvos-core.sh <core> [sha256] [remote_name]
#   scripts/fetch-tvos-core.sh pcsx_rearmed
#
# Most cores are published as "<core>_libretro_tvos.dylib.zip". A few, like
# mgba, ship without the "_tvos" suffix in their file name; pass the actual
# remote stem as the third argument for those, e.g.:
#   scripts/fetch-tvos-core.sh mgba "" mgba_libretro
# The local output is always named "<core>_libretro_tvos", whatever the
# remote name was, so the app's lookup convention (LibretroCore.dylibName)
# stays uniform across cores.
#
# The buildbot only keeps "latest", so record the date and hash this prints in
# Vendor/Libretro/README.md. Passing the hash makes the script refuse any other
# build.
#
# Loose dylibs in Frameworks/ trigger ITMS-90426, hence the framework wrapper.
# The buildbot ships device binaries only. The simulator slice is the same
# arm64 code with its platform rewritten, good enough for development on Apple
# silicon, never shipped.
set -euo pipefail

CORE="${1:?usage: $0 <core> [sha256] [remote_name]}"
EXPECTED_SHA="${2:-}"
NAME="${CORE}_libretro_tvos"
REMOTE_NAME="${3:-$NAME}"
URL="https://buildbot.libretro.com/nightly/apple/tvos-arm64/latest/${REMOTE_NAME}.dylib.zip"
MIN_OS="18.0"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUTPUT="$ROOT/Vendor/Libretro/${NAME}.xcframework"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "Downloading $URL"
curl -sSfL -D "$WORK/headers" -o "$WORK/core.zip" "$URL"
SHA="$(shasum -a 256 "$WORK/core.zip" | cut -d' ' -f1)"
MODIFIED="$(grep -i '^last-modified:' "$WORK/headers" | cut -d' ' -f2- | tr -d '\r' || true)"
MODIFIED="${MODIFIED:-unknown}"

if [[ -n "$EXPECTED_SHA" && "$SHA" != "$EXPECTED_SHA" ]]; then
    echo "Hash mismatch: expected $EXPECTED_SHA, got $SHA" >&2
    exit 1
fi

unzip -q "$WORK/core.zip" -d "$WORK"

# $1 slice directory, $2 vtool platform, $3 CFBundleSupportedPlatforms value
make_framework() {
    local framework="$WORK/$1/${NAME}.framework"
    mkdir -p "$framework"
    xcrun vtool -set-build-version "$2" "$MIN_OS" "$MIN_OS" -replace \
        -output "$framework/$NAME" "$WORK/${REMOTE_NAME}.dylib"
    install_name_tool -id "@rpath/${NAME}.framework/${NAME}" "$framework/$NAME" 2>/dev/null
    cat > "$framework/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>${NAME}</string>
	<key>CFBundleIdentifier</key>
	<string>org.libretro.${CORE//_/-}</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>${NAME}</string>
	<key>CFBundlePackageType</key>
	<string>FMWK</string>
	<key>CFBundleShortVersionString</key>
	<string>1.0</string>
	<key>CFBundleSupportedPlatforms</key>
	<array>
		<string>$3</string>
	</array>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>MinimumOSVersion</key>
	<string>${MIN_OS}</string>
</dict>
</plist>
PLIST
    codesign --force --sign - "$framework" >/dev/null 2>&1
}

# Platform 8 is the tvOS simulator, vtool has no name for it.
make_framework device tvos AppleTVOS
make_framework simulator 8 AppleTVSimulator

rm -rf "$OUTPUT"
xcodebuild -create-xcframework \
    -framework "$WORK/device/${NAME}.framework" \
    -framework "$WORK/simulator/${NAME}.framework" \
    -output "$OUTPUT" >/dev/null

echo "Wrote $OUTPUT"
echo "Source:        $URL"
echo "Last-Modified: $MODIFIED"
echo "SHA-256 (zip): $SHA"
