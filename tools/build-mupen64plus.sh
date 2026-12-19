#!/bin/sh
# Builds the Mupen64Plus-Next (N64) libretro core for the Apple TV and wraps
# it as Vendor/Libretro/mupen64plus_next_libretro_tvos.xcframework.
#
# Usage: build-mupen64plus.sh
#
# Upstream's own tvos-arm64 Makefile target already does what we need: no
# dynamic recompiler (WITH_DYNAREC empty) and GLideN64 on GLES3. The CPU core
# is picked at runtime, the frontend answers mupen64plus-cpucore with
# cached_interpreter since the app has no JIT entitlement.
#
# Unlike cabinet we keep the plain retro_* exports: every core is its own
# dylib loaded with RTLD_LOCAL, so there is nothing to collide with.
#
# License: GPLv2, see https://github.com/libretro/mupen64plus-libretro-nx
set -e

COMMIT=8623e490a8773fcb6c10f424cebbdb0ac44e88ea
REPO=$(cd "$(dirname "$0")/.." && pwd)
WORK="${WORK:-$REPO/Vendor/Libretro/.build/mupen64plus}"
SRC="$WORK/src"
OUT="$REPO/Vendor/Libretro"
NAME=mupen64plus_next_libretro_tvos
MIN_TVOS=17.0
JOBS=$(sysctl -n hw.ncpu)

if [ ! -d "$SRC" ]; then
    mkdir -p "$WORK"
    git clone https://github.com/libretro/mupen64plus-libretro-nx "$SRC"
fi
git -C "$SRC" fetch -q origin "$COMMIT" || true
git -C "$SRC" checkout -q "$COMMIT"
git -C "$SRC" submodule update --init --recursive

# The Makefile bakes -arch/-isysroot into CC, so a CC override would drop the
# target. A PATH shim adds our flags around every compiler call instead.
#   -fno-common after "$@": the Makefile appends -fcommon, last flag wins.
#   -D__MATH_H__ (C only): the vendored libpng picks the classic Mac fp.h
#     header under TARGET_OS_MAC, which no Apple SDK ships. C++ must not see
#     it, libc++'s <cmath> needs what that guard hides.
#   -Dfdopen=fdopen: the vendored zlib defines fdopen to NULL under
#     TARGET_OS_MAC and breaks <stdio.h>.
#   The min version: the Makefile says tvOS 8.0, which Xcode 27 refuses.
SDK=$(xcrun -sdk appletvos --show-sdk-path)
WRAP="$WORK/ccwrap"
mkdir -p "$WRAP"
CC_REAL=$(xcrun -sdk appletvos -find clang)
CXX_REAL=$(xcrun -sdk appletvos -find clang++)
for tool in cc clang; do
    printf '#!/bin/sh\nexec "%s" -D__MATH_H__ -Dfdopen=fdopen "$@" -fno-common -mappletvos-version-min=%s\n' \
        "$CC_REAL" "$MIN_TVOS" > "$WRAP/$tool"
done
for tool in c++ clang++; do
    printf '#!/bin/sh\nexec "%s" -Dfdopen=fdopen "$@" -fno-common -mappletvos-version-min=%s\n' \
        "$CXX_REAL" "$MIN_TVOS" > "$WRAP/$tool"
done
chmod +x "$WRAP"/*

PATH="$WRAP:$PATH" make -C "$SRC" -f Makefile platform=tvos-arm64 TVOSSDK="$SDK" -j"$JOBS"

DYLIB="$SRC/mupen64plus_next_libretro_tvos.dylib"
[ -f "$DYLIB" ] || { echo "no dylib at $DYLIB" >&2; exit 1; }

# Same layout as the buildbot cores from scripts/fetch-tvos-core.sh: a device
# slice and a simulator slice that is the same arm64 binary with its platform
# rewritten, for development on Apple Silicon only.
STAGE="$WORK/stage"
rm -rf "$STAGE"
make_framework() {
    fw="$STAGE/$1/$NAME.framework"
    mkdir -p "$fw"
    cp "$2" "$fw/$NAME"
    install_name_tool -id "@rpath/$NAME.framework/$NAME" "$fw/$NAME"
    cat > "$fw/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key><string>en</string>
	<key>CFBundleExecutable</key><string>$NAME</string>
	<key>CFBundleIdentifier</key><string>org.libretro.mupen64plus-next</string>
	<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
	<key>CFBundleName</key><string>$NAME</string>
	<key>CFBundlePackageType</key><string>FMWK</string>
	<key>CFBundleShortVersionString</key><string>1.0</string>
	<key>CFBundleSupportedPlatforms</key><array><string>$3</string></array>
	<key>CFBundleVersion</key><string>1</string>
	<key>MinimumOSVersion</key><string>$MIN_TVOS</string>
</dict>
</plist>
PLIST
    codesign --force --sign - "$fw" >/dev/null 2>&1
}

make_framework device "$DYLIB" AppleTVOS
SIM_DYLIB="$WORK/$NAME-sim.dylib"
# Platform 8 is the tvOS simulator, vtool has no name for it.
xcrun vtool -set-build-version 8 "$MIN_TVOS" "$MIN_TVOS" -replace -output "$SIM_DYLIB" "$DYLIB"
make_framework simulator "$SIM_DYLIB" AppleTVSimulator

rm -rf "$OUT/$NAME.xcframework"
xcodebuild -create-xcframework \
    -framework "$STAGE/device/$NAME.framework" \
    -framework "$STAGE/simulator/$NAME.framework" \
    -output "$OUT/$NAME.xcframework"

echo "Wrote $OUT/$NAME.xcframework"
nm -g "$DYLIB" | grep -c ' T _retro_' | xargs echo "retro_* exports:"
