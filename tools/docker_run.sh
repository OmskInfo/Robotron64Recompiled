#!/usr/bin/env bash
# Runs a Linux-side build step in the Docker build image (ADR 003) from macOS or Linux. The shell
# counterpart of tools/build_elf.ps1. Builds the image from tools/docker/Dockerfile (cached after the
# first run), then runs the given command with the repository mounted at /work.
#
#   tools/docker_run.sh                            # decomp ELF + analysis -> build-elf/
#   tools/docker_run.sh sh tools/check_rom.sh      # check baserom.us.z64
#   tools/docker_run.sh python3 tools/gen_syms.py  # -> syms/robotron64.us.syms.toml
#   tools/docker_run.sh bash tools/recomp.sh       # -> RecompiledFuncs/, rsp/aspMain.cpp, patches/patches.elf
#
# Everything these write is derived from your ROM and is git-ignored.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
IMAGE=robotron64-recomp-build

if ! command -v docker >/dev/null 2>&1; then
    echo "error: docker not found. Install Docker Desktop, start it, and open a new Terminal window." >&2
    exit 1
fi
if ! docker info >/dev/null 2>&1; then
    echo "error: Docker is installed but not running. Start Docker Desktop and wait until it is ready." >&2
    exit 1
fi

docker build -q -t "$IMAGE" "$ROOT/tools/docker" >/dev/null

if [ $# -eq 0 ]; then
    set -- bash tools/build_elf.sh
fi
# --platform: the image holds x86-64 Linux tools (IDO recomp, n64sym), so it stays amd64 everywhere.
exec docker run --rm --platform linux/amd64 -v "$ROOT:/work" -w /work "$IMAGE" "$@"
