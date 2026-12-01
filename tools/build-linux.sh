#!/usr/bin/env bash
# Title policy only; platform orchestration belongs to the pinned engine.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
NES_ENGINE="${NESRECOMP_ROOT:-$REPO/nesrecomp}"
APP_NAME="Metroid"
CMAKE_TARGET="MetroidNESRecomp"
ROM_EXTS="nes"                             # AppRun auto-finds *.nes next to the AppImage
EXTRA_ARGS=""
REGEN_CMD=""                               # code generation runs at CMake configure, into the build tree
PREBUILD_CMD=""
POSTBUILD_CMD=""
# prod/debug -> engine cmake flags (debug adds the window's developer surface).
PROD_CMAKE_FLAGS=()
DEBUG_CMAKE_FLAGS=( -DNESRECOMP_DEV_UI=ON )
source "$NES_ENGINE/tools/build_cycle_linux.sh" "$@"
