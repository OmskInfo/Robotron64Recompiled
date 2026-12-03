# 011 — macOS port for Intel Macs on Big Sur

Date: 2026-12-03. Status: proposed (not yet built on a Mac).

## Context
The target Mac is Intel, macOS 11.7 Big Sur, so Xcode 13.2.1 is the newest toolchain. Its libc++
lacks several C++20 pieces the pinned submodules use, and RT64's Metal backend (plume) assumes newer
macOS APIs and Apple GPU drivers. Two earlier ports from the same template already solved this on
the same Mac: Tetrisphere (OmskInfo/Blocksphere, branch `macos-port`) and Beetle Adventure Racing
(OmskInfo/beetle-adventure-racing-recomp, branch `macos-port`). Beetle edited its vendored copies of
the libraries; here they are pinned submodules ([ADR 002](002-dependency-pins.md)).

## Options
1. Fork the submodules and pin the forks.
2. Patch the submodules in place before building.
3. Copy `lib/` aside, apply patch files there, and point CMake at the copy, as the Android build
   does ([ADR 007](007-android-test-build.md)).

## Decision
Option 3. `tools/macos/patches/<library>/*.patch` hold the libc++ and runtime changes;
`tools/build_macos.sh` copies `lib/` to `build-macos/lib`, applies them, and configures with
`-DROBOTRON_LIB_DIR`. The 23 plume fixes stay a configure-time text substitution
(`cmake/macos-rt64-patches.cmake`), unchanged in form from Beetle so the two files can be compared.
Beetle's patches 22-28 are dropped because this plume pin already has them. The ELF, symbols and
recompiled code come from Docker as on Windows ([ADR 003](003-decomp-build-in-docker.md)).

## Consequences
- Windows, Linux and Android builds are unaffected: `ROBOTRON_LIB_DIR` defaults to `lib/`, and every
  other change is behind `APPLE` or `__APPLE__`.
- A submodule update can make a patch stop applying; `build_macos.sh` then stops and names it.
- macOS and Android now share the FreeType FetchContent block.
