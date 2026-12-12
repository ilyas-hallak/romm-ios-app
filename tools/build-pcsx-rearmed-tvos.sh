#!/bin/sh
# Builds PCSX ReARMed (PS1) for tvOS straight from upstream source, as a
# replacement for the libretro buildbot's nightly dylib in
# Vendor/Libretro/pcsx_rearmed_libretro_tvos.xcframework.
#
# Why: the buildbot tvOS binary has the ARM64 dynamic recompiler (new_dynarec,
# "ari64") compiled in and declares pcsx_rearmed_drc, defaulting to "enabled".
# Upstream's OWN Makefile.libretro does the opposite for both ios-arm64 and
# tvos-arm64 (`DYNAREC = 0`, which also adds -DDRC_DISABLE and compiles out
# new_dynarec.c/linkage_arm64.o entirely, so the option is not even declared),
# because iOS/tvOS app processes have no JIT entitlement. The buildbot must be
# overriding DYNAREC=ari64 on its own command line for every Apple platform
# alike, ignoring that per-platform default. Building straight from the
# Makefile here, with no override, gets the interpreter-only build upstream
# itself intends for tvOS.
#
# Usage: tools/build-pcsx-rearmed-tvos.sh
#
# Output: Vendor/Libretro/pcsx_rearmed_libretro_tvos.xcframework
#         (same name/structure the buildbot fetch produced: tvos-arm64 device
#         slice, tvos-arm64-simulator slice relabeled from the same binary)
#
# ---------------------------------------------------------------------------
# WHY THIS DIFFERS FROM CABINET
#
# Cabinet's tools/build-core.sh (case pcsx_rearmed) builds the same upstream
# Makefile.libretro the same way (platform=tvos-arm64, no MAKEARGS, so the
# Makefile's own DYNAREC=0 stands) but links the result into one static
# archive with cabinet-prefixed retro_* wrappers, because Cabinet statically
# links ~18 cores into a single app binary. romm-app dlopen()s each core at
# runtime with RTLD_LOCAL as its own dylib, so there is no symbol collision
# and no prefix wrapper is needed; this script keeps the plain retro_* exports
# the Makefile already produces, same as every other core under Vendor/Libretro.
# Only the build recipe (platform flag, SDK, deployment target) is taken from
# Cabinet's script; no Cabinet code or patches are used.
# ---------------------------------------------------------------------------
set -e

# --- Locate romm-app repo (edit ROMM_APP if this script lives elsewhere) ---
ROMM_APP="${ROMM_APP:-/Users/ilyashallak/Privat/Projects/romm-app}"
WORK="${WORK:-$ROMM_APP/Vendor/Libretro/.build/pcsx_rearmed-tvos}"
SRC="$WORK/src"
OUT="$ROMM_APP/Vendor/Libretro"
NAME=pcsx_rearmed_libretro_tvos
JOBS=$(sysctl -n hw.ncpu)
MIN_OS=18.0

DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-27.2.0.app/Contents/Developer}"
export DEVELOPER_DIR

# Pinned to the revision Cabinet already validated for this exact codepath
# (ios-arm64 / tvos-arm64 through this same Makefile.libretro, interpreter
# only, see cabinet/docs/core-manifest.json). Not a Cabinet fork: this clones
# plain upstream at that SHA, same as Cabinet's own build-core.sh does.
PCSX_REARMED_COMMIT="${PCSX_REARMED_COMMIT:-da2cb8ecd17fd0932ab6d94774c0522beebce6e3}"

if [ ! -d "$SRC" ]; then
    mkdir -p "$WORK"
    git -C "$WORK" init -q src 2>/dev/null || true
    git -C "$SRC" remote add origin https://github.com/libretro/pcsx_rearmed.git 2>/dev/null || true
    git -C "$SRC" fetch -q --depth 1 origin "$PCSX_REARMED_COMMIT"
    git -C "$SRC" checkout -q FETCH_HEAD
    git -C "$SRC" submodule update -q --init --recursive --depth 1
fi

HAVE="$(git -C "$SRC" rev-parse HEAD 2>/dev/null || echo unknown)"
if [ "$HAVE" != "$PCSX_REARMED_COMMIT" ]; then
    echo "pcsx_rearmed: $SRC is at $HAVE but this script pins $PCSX_REARMED_COMMIT." >&2
    echo "rm -rf $SRC and re-run to rebuild at the pinned revision." >&2
    exit 1
fi

make -C "$SRC" -f Makefile.libretro platform=tvos-arm64 -j"$JOBS"

DYLIB="$SRC/${NAME}.dylib"
[ -f "$DYLIB" ] || { echo "$DYLIB not produced" >&2; exit 1; }

echo "Declared core options (checking pcsx_rearmed_drc is gone):"
if strings "$DYLIB" | grep -q '^pcsx_rearmed_drc$'; then
    echo "pcsx_rearmed_drc is still declared, DYNAREC was not disabled as expected" >&2
    exit 1
fi
echo "pcsx_rearmed_drc: not declared (interpreter-only build confirmed)"
strings "$DYLIB" | grep -E '^pcsx_rearmed_(gpu_thread_rendering|spu_thread)$' | sed 's/^/kept: /'

mkdir -p "$OUT"

# $1 slice directory, $2 vtool platform, $3 CFBundleSupportedPlatforms value
make_framework() {
    local framework="$WORK/$1/${NAME}.framework"
    mkdir -p "$framework"
    xcrun vtool -set-build-version "$2" "$MIN_OS" "$MIN_OS" -replace \
        -output "$framework/$NAME" "$DYLIB"
    install_name_tool -id "@rpath/${NAME}.framework/${NAME}" "$framework/$NAME"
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
	<string>org.libretro.pcsx-rearmed</string>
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

# Platform 8 is the tvOS simulator, vtool has no name for it. Same arm64 code,
# relabeled, same trick fetch-tvos-core.sh uses for the buildbot binary.
make_framework device tvos AppleTVOS
make_framework simulator 8 AppleTVSimulator

rm -rf "$OUT/${NAME}.xcframework"
xcodebuild -create-xcframework \
    -framework "$WORK/device/${NAME}.framework" \
    -framework "$WORK/simulator/${NAME}.framework" \
    -output "$OUT/${NAME}.xcframework" >/dev/null

echo "Wrote $OUT/${NAME}.xcframework"
echo "Source:  https://github.com/libretro/pcsx_rearmed at $PCSX_REARMED_COMMIT"
