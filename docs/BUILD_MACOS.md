# Building on macOS (Intel, Big Sur 11.7)

> **Experimental, and not yet built on a Mac.** The `macos-port` branch carries over the fixes that
> made Tetrisphere (OmskInfo/Blocksphere) and Beetle Adventure Racing
> (OmskInfo/beetle-adventure-racing-recomp) run on an Intel Mac under Big Sur with Xcode 13.2.1.
> Expect build errors on the first attempt. Report the **first** error a step prints, not only the
> last lines.

The port is built from your own ROM: Robotron 64 (USA) rev 0, SHA-1
`44d158bc2aeefb111a620b61e043b2703e6c5808`. Everything derived from it (the ROM, the decomp's ELF,
`RecompiledFuncs/`, the built game) stays on your Mac. Never commit or share those files.

On macOS, RT64 renders with **Metal**. You do not need Vulkan or MoltenVK.

## How the build is split

| Step | Where | Why |
|---|---|---|
| Decomp ELF, symbols, `RecompiledFuncs/`, `rsp/aspMain.cpp`, `patches/patches.elf` | Docker (`tools/docker_run.sh`) | the decomp needs x86-64 Linux tools ([ADR 003](decisions/003-decomp-build-in-docker.md)), and Apple clang has no MIPS backend for `patches.elf` |
| `N64RecompCLI` on `patches.elf`, then the game itself | natively, `tools/build_macos.sh` | Xcode's clang, Metal shader compiler and frameworks |

`tools/build_macos.sh` configures CMake with `-DPATCHES_BUILD_ELF=OFF`, so CMake uses the
`patches/patches.elf` Docker built instead of compiling one.

## What is different on macOS

All of these apply only to macOS; Windows, Linux and Android builds are unchanged.

| Change | Where | Why | Turn it off |
|---|---|---|---|
| The submodules are built from a patched copy in `build-macos/lib` | `tools/build_macos.sh`, `tools/macos/patches/`, `ROBOTRON_LIB_DIR` in `CMakeLists.txt` | the fixes below touch submodule files; the checkouts stay clean, as with `tools/android/patches/` | — |
| Standard headers are pre-included in every C++ file | `include/macos/macos_libcxx_prelude.h`, `CMakeLists.txt` | Xcode 13's libc++ (the newest on Big Sur) does not include them indirectly, and the pinned libraries rely on that | — |
| `<cuchar>` only where it exists; the game-start wait uses a mutex and condition variable instead of `std::atomic::wait` | `tools/macos/patches/N64ModernRuntime/0001` (librecomp `recomp.cpp`) | Xcode 13's libc++ has no `<cuchar>` and marks `std::atomic::wait`/`notify_all` unavailable | — |
| Five `string_view` constructions and three `toml::parse_file` calls changed | `tools/macos/patches/N64Recomp/0001` | Xcode 13's libc++ lacks the iterator-pair `string_view` constructor and `char8_t` support | — |
| `get_default_game_input_descriptions` is not `constexpr` | `tools/macos/patches/RecompFrontend/0001` (recompinput) | Xcode 13's libc++ has no constexpr `std::string` | — |
| FreeType is built from source (2.13.3, pinned) | `CMakeLists.txt` | macOS has no system FreeType; RmlUi needs it. Same block Android uses | — |
| 23 fixes to plume's Metal backend, compiled from a build-tree copy | `cmake/macos-rt64-patches.cmake`, `include/macos/plume_depth_debug.h` | macOS 11 lacks APIs plume uses (argument buffers Tier 2, `NSData` access); state bugs lost depth testing; Intel drivers skip clear-only passes; descriptor updates went into the wrong set | `PLUME_NO_EMPTY_CLEAR_WORKAROUND=1` for the clear fix |
| 3D draws always blend through the shader's second output | same file (`rt64_raster_shader.cpp` copy) | Intel Mac drivers otherwise store no depth for RT64's 3D draws, so hidden surfaces show through | `RT64_NO_DUAL_SOURCE_WORKAROUND=1` |
| RT64 "idle work" is off | `tools/macos/patches/RecompFrontend/0002` | the Intel driver crashed in that background dispatch | `ROBOTRON_RT64_IDLE_WORK=1` |
| Fullscreen is switched through SDL on the main thread, not RT64's `setFullScreen` | same patch, `src/main/main.cpp` | RT64's macOS path only toggles and loses track of the window's state; later launches came up distorted | — |
| The full community controller database (SDL_GameControllerDB) is loaded before `recompcontrollerdb.txt` | `tools/macos/gamecontrollerdb/`, `src/main/main.cpp`, `CMakeLists.txt` | `recompcontrollerdb.txt` only lists N64 and GameCube adapters, so a generic USB pad had no button layout and was ignored. Measured on the Mac 2026-12-03: the game ran, the USB pad did nothing. Same fix as Beetle | delete `gamecontrollerdb.txt` beside the executable |
| SDL's HIDAPI controller drivers are off | `src/main/main.cpp` | with a generic USB pad, macOS wrote past an SDL buffer and crashed at random | `SDL_JOYSTICK_HIDAPI=1` |
| The process ends with `_Exit` after the runtime has shut down | `src/main/main.cpp` | a static destructor crashed inside `free()` at exit in Beetle; all threads, saving included, are already joined | — |
| A crash prints a backtrace | `src/main/main.cpp` | something to report without a debugger | — |
| The build makes a plain executable; `tools/macos/make_app.sh` wraps it into an `.app` | `CMakeLists.txt` (`ROBOTRON_MACOS_BUNDLE`, default `OFF`), `tools/macos/make_app.sh` | the template's CMake bundle step (`.github/macos/`, `fixup_bundle`) has not been tried on Big Sur; the plain executable ran on the Mac on 2026-12-03, and the script is the one the Beetle port uses | `-DROBOTRON_MACOS_BUNDLE=ON` for the template's bundle |

Already true before this port, and kept: the window is not high-DPI (RT64 builds plume with
`PLUME_APPLE_RETINA_ENABLED OFF`), and the controller database (`recompcontrollerdb.txt`) is loaded
from the executable's folder.

Every one of these was **found on Tetrisphere or Beetle Adventure Racing**, which use the same RT64
renderer and runtime. None has yet been measured on Robotron 64.

### The plume patches against this RT64 pin

Beetle's `cmake/macos-rt64-patches.cmake` has 30 patches. Checked against this repository's pin
(rt64 `d9817c68`, plume `d890ac89`) on 2026-12-03 by searching for each patch's anchor text:

* 1-21 match unchanged and are kept.
* 22-28 are **dropped**. They added a `retain` to seven Metal objects (`functionName`, `debugName`,
  the command list's command buffer, the blit and texture-resolve encoders, the preferred device) and
  removed one `release` (the texture-buffer descriptor). This plume already has every one of those
  changes, so applying them would retain twice. The numbers stay unused so the file lines up with
  Beetle's.
* 29-30 (point the shared argument encoder at the right descriptor set) are kept and **re-anchored**:
  plume now decides between encoder writes and direct writes with
  `!useArgumentBuffersTier2 || !useDirectBufferAddresses`, so both patches use that condition. On
  macOS 11 patch 1 keeps Tier 2 off, so the two forms behave the same there. Beetle recorded that
  29-30 did not cure its resize corruption; they stay because the encoder really was pointed at the
  wrong set.
* The raster-shader patch matches unchanged.

To re-check after an RT64 update, run the build: CMake stops with
`plume_metal.cpp no longer matches macOS compatibility patch N` if an anchor moved.

## 1. Install the tools (one time)

If you built Beetle Adventure Racing on this Mac, you already have all of these except `macholib`.

1. **Xcode 13.2.1** (the newest that runs on Big Sur). Install the full Xcode, not only the Command
   Line Tools, open it once to accept the licence, then select it:

   ```bash
   sudo xcode-select -s /Applications/Xcode.app
   ```

   This must print a version, not an error:

   ```bash
   xcrun -sdk macosx metal --version
   ```

2. **CMake 3.20 or newer** (the macOS `.dmg` from cmake.org), with its tools on your PATH:

   ```bash
   echo 'export PATH="/Applications/CMake.app/Contents/bin:$PATH"' >> ~/.zshrc
   ```

3. **Ninja** (`ninja-mac.zip` from the Ninja releases page on GitHub), moved into a folder on your
   PATH:

   ```bash
   mkdir -p ~/bin && mv ~/Downloads/ninja ~/bin/ && chmod +x ~/bin/ninja
   echo 'export PATH="$HOME/bin:$PATH"' >> ~/.zshrc
   ```

   If macOS blocks it as from an "unidentified developer": `xattr -d com.apple.quarantine ~/bin/ninja`

4. **macholib** for Xcode's Python. The game links through `.github/macos/ld64` (put first in clang's search path as `ld` with `-B`, because Xcode 13's clang rejects a path in `-fuse-ld`), a Python wrapper
   around Apple's linker that keeps the code segment writable, which mods that patch functions need:

   ```bash
   /usr/bin/python3 -m pip install --user macholib
   ```

   (To link without the wrapper instead, losing those mods, configure with
   `-DROBOTRON_MACOS_LD64_WRAPPER=OFF`.)

5. **Docker Desktop** for Intel Macs. Current releases need a newer macOS, so on Big Sur you need an
   older release from Docker's release notes; pick the newest one that lists macOS 11. Start it and
   wait until it says it is running.

Open a new Terminal window and check: `cmake --version; ninja --version; docker info | head -3`

## 2. Get the source and SDL2

```bash
git clone --recurse-submodules -b macos-port https://github.com/OmskInfo/Robotron64Recompiled.git
cd Robotron64Recompiled
```

Download `SDL2-2.30.11.dmg` from the SDL releases page on GitHub
(github.com/libsdl-org/SDL/releases/tag/release-2.30.11), open it, and copy `SDL2.framework` into the
project:

```bash
mkdir -p .local/macos && cp -R /Volumes/SDL2/SDL2.framework .local/macos/
```

`.local/` is git-ignored.

## 3. Add your ROM

```bash
cp /path/to/your/robotron64.z64 baserom.us.z64
tools/docker_run.sh sh tools/check_rom.sh
```

It must end with `OK: Robotron 64 (USA) rev 0`. A byte-swapped `.v64` or `.n64` dump is converted:
`tools/docker_run.sh sh tools/check_rom.sh yourrom.v64 baserom.us.z64`.

## 4. Recompile (in Docker)

```bash
tools/docker_run.sh
tools/docker_run.sh python3 tools/gen_syms.py
tools/docker_run.sh bash tools/recomp.sh
```

The first builds the decomp's ELF and its analysis into `build-elf/` (several minutes the first
time). The second writes `syms/robotron64.us.syms.toml`. The third builds `patches/patches.elf`,
`rsp/aspMain.cpp` and `RecompiledFuncs/`. They run in Docker even where they could run on the Mac,
because Big Sur's `python3`, `sha1sum` and `realpath` are too old or missing.

## 5. Build

```bash
tools/build_macos.sh
```

The first build fetches FreeType, compiles RT64 and its Metal shaders, and takes a while.
`tools/build_macos.sh --reconfigure` runs CMake's configure step again; `--clean` starts over.
`BUILD_TYPE=Release tools/build_macos.sh` changes the build type (default `RelWithDebInfo`, which keeps
symbols for backtraces).

What it runs, if you want to do it by hand (after it has made `build-macos/lib`):

```bash
cmake -S . -B build-macos/build -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ -DCMAKE_OSX_ARCHITECTURES=x86_64 -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0 -DROBOTRON_LIB_DIR="$PWD/build-macos/lib" -DPATCHES_BUILD_ELF=OFF -DSDL2_DIR="$PWD/.local/macos/SDL2.framework/Resources/CMake"
cmake --build build-macos/build --target Robotron64Recompiled
```

Compiler errors in submodule files point into `build-macos/lib/...`, the patched copy. That copy is
rebuilt from `lib/` whenever a patch or a submodule pin changes, so edit `lib/` or the patches, never
the copy.

## 6. Run

```bash
build-macos/build/Robotron64Recompiled
```

The launcher asks for your ROM the first time. Settings and saves go to
`~/Library/Application Support/Robotron64Recompiled` (the folder RecompFrontend picks on macOS).
`assets/`, `recompcontrollerdb.txt` and `lib/SDL2.framework` are copied next to the executable, so
the build folder runs on its own.

**Controllers.** At startup the log lists every pad SDL sees, for example
`#0 "Generic USB Joystick" game_controller=1 guid=...`. `game_controller=0` means SDL has no button
layout for that pad, and the game ignores it; report the GUID, which is what a layout is matched on.

**Expected from Beetle, not yet seen here:** with MS Anti-Aliasing at 2x or 4x, changing the window
size during a session (Window Mode, dragging the corner, the green fullscreen button) filled
Beetle's picture with garbage until a restart. MSAA None resized cleanly. If Robotron shows the same,
it is that issue.

## 7. Make an app (optional)

To start the game from Launchpad, the Dock or the Applications folder instead of Terminal:

```bash
tools/macos/make_app.sh --install
```

This creates `.local/Robotron 64 Recompiled.app` from `build-macos/build` and copies it to
`/Applications`. Run it again after each rebuild. Without `--install` it only creates the app in
`.local`. `--build DIR` and `--output DIR` choose other folders.

* Settings and saves stay in `~/Library/Application Support/Robotron64Recompiled`, the same folder
  the Terminal build uses, so replacing the app keeps them.
* The game's output goes to `~/Library/Logs/Robotron64Recompiled/game.log` instead of a Terminal
  window. That file is what to report if the app misbehaves.
* Inside the app, `assets/` and both controller databases are in `Contents/Resources`, because
  recompui and `main.cpp` look for them in the bundle's Resources folder when running from an app.
* The app is signed ad hoc for this Mac only. The first time, macOS may refuse to open it; then
  Control-click it in Applications, choose **Open**, and confirm.

The app contains game code recompiled from your ROM. Keep it for yourself; do not share or publish
it. `.gitignore` excludes `.local/`, where it is created.

## Reporting problems

A crash prints `*** Robotron64Recompiled crashed: signal ...` and a backtrace. For more detail, run it
in the debugger:

```bash
lldb -o run -- build-macos/build/Robotron64Recompiled
```

When it stops, type `bt`, press Return, and report the output. Type `quit` to exit.

Remove your user name and private paths from anything you share, and never attach the ROM, the ELF,
generated code or saves.
