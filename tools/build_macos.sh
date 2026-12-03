#!/usr/bin/env bash
# Native macOS build (Intel, macOS 11 Big Sur, Xcode 13 is the target; docs/BUILD_MACOS.md).
# Needs the recompiler output first (tools/docker_run.sh bash tools/recomp.sh).
#
#   tools/build_macos.sh                 # configure (first time) and build
#   tools/build_macos.sh --reconfigure   # run CMake's configure step again
#   tools/build_macos.sh --clean         # delete build-macos/ and start over
#
# Environment:
#   SDL2_FRAMEWORK  path to SDL2.framework (default: .local/macos/SDL2.framework)
#   BUILD_TYPE      CMake build type (default: RelWithDebInfo)
#   JOBS            parallel jobs (default: number of CPUs)
#
# Submodules stay untouched: lib/ is copied to build-macos/lib, where the patches in
# tools/macos/patches/ are applied (the same pattern tools/build_android.sh uses for Android), and
# CMake reads that copy through -DROBOTRON_LIB_DIR. RT64's Metal fixes are applied separately, at
# configure time, by cmake/macos-rt64-patches.cmake.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=$ROOT/build-macos
LIBCOPY=$OUT/lib
BUILD=$OUT/build
SDL2_FRAMEWORK=${SDL2_FRAMEWORK:-$ROOT/.local/macos/SDL2.framework}
BUILD_TYPE=${BUILD_TYPE:-RelWithDebInfo}
JOBS=${JOBS:-$(sysctl -n hw.ncpu 2>/dev/null || echo 4)}

RECONFIGURE=0
for arg in "$@"; do
    case "$arg" in
        --reconfigure) RECONFIGURE=1 ;;
        --clean) rm -rf "$OUT"; echo "== removed build-macos/" ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done

fail() { echo "error: $*" >&2; exit 1; }

echo "== checks"
[ "$(uname -s)" = Darwin ] || fail "this script is for macOS"
xcrun -sdk macosx metal --version >/dev/null 2>&1 \
    || fail "the Metal compiler is missing. Install the full Xcode and run: sudo xcode-select -s /Applications/Xcode.app"
command -v cmake >/dev/null || fail "cmake not found (docs/BUILD_MACOS.md, step 1)"
command -v ninja >/dev/null || fail "ninja not found (docs/BUILD_MACOS.md, step 1)"
[ -f "$SDL2_FRAMEWORK/Resources/CMake/sdl2-config.cmake" ] || [ -f "$SDL2_FRAMEWORK/Resources/CMake/SDL2Config.cmake" ] \
    || fail "SDL2.framework not found at $SDL2_FRAMEWORK (docs/BUILD_MACOS.md, step 2), or set SDL2_FRAMEWORK"
/usr/bin/python3 -c "import macholib" 2>/dev/null \
    || fail "the linker wrapper needs macholib. Run: /usr/bin/python3 -m pip install --user macholib"
for input in RecompiledFuncs rsp/aspMain.cpp patches/patches.elf syms/robotron64.us.syms.toml; do
    [ -e "$ROOT/$input" ] || fail "$input missing; run the recompile steps first (docs/BUILD_MACOS.md, step 4)"
done
for sub in N64ModernRuntime RecompFrontend rt64; do
    [ -f "$ROOT/lib/$sub/CMakeLists.txt" ] || fail "lib/$sub is empty; run: git submodule update --init --recursive"
done

# Copy lib/ and apply the patches. The copy is only redone when a patch or a submodule pin changed,
# so incremental builds stay incremental.
stamp=$( { cat "$ROOT"/tools/macos/patches/*/*.patch; git -C "$ROOT" submodule status --recursive lib; } \
         | shasum -a 256 | cut -d' ' -f1)
if [ "$(cat "$LIBCOPY/.stamp" 2>/dev/null || true)" != "$stamp" ]; then
    echo "== copy lib/ to build-macos/lib and apply tools/macos/patches"
    mkdir -p "$LIBCOPY"
    rm -f "$LIBCOPY/.stamp"
    rsync -a --delete --exclude .git --exclude .stamp "$ROOT/lib/" "$LIBCOPY/"
    apply_patches() {
        local name=$1 dir=$2 patch
        for patch in "$ROOT/tools/macos/patches/$name"/*.patch; do
            [ -e "$patch" ] || continue
            echo "   $name: $(basename "$patch")"
            # GIT_CEILING_DIRECTORIES keeps git from finding this repository around the copy;
            # inside it, git apply would treat the paths as relative to the repository root.
            (cd "$LIBCOPY/$dir" && GIT_CEILING_DIRECTORIES="$OUT" git apply --whitespace=nowarn -p1 "$patch") \
                || fail "patch $(basename "$patch") no longer applies to lib/$dir; report this"
        done
    }
    apply_patches N64ModernRuntime N64ModernRuntime
    apply_patches N64Recomp N64ModernRuntime/N64Recomp
    apply_patches RecompFrontend RecompFrontend
    echo "$stamp" > "$LIBCOPY/.stamp"
fi

if [ ! -f "$BUILD/build.ninja" ] || [ "$RECONFIGURE" = 1 ]; then
    echo "== configure"
    cmake -S "$ROOT" -B "$BUILD" -G Ninja \
        -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
        -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ \
        -DCMAKE_OSX_ARCHITECTURES=x86_64 \
        -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0 \
        -DROBOTRON_LIB_DIR="$LIBCOPY" \
        -DPATCHES_BUILD_ELF=OFF \
        -DSDL2_DIR="$SDL2_FRAMEWORK/Resources/CMake"
fi

echo "== build"
cmake --build "$BUILD" --target Robotron64Recompiled -j "$JOBS"

echo "== done: $BUILD/Robotron64Recompiled"
echo "   run it with:  $BUILD/Robotron64Recompiled"
