#!/bin/bash
# Builds the console 7zz for Linux (fully static, no runtime dependencies).
#
# usage: scripts/build-linux.sh [OUTPUT_DIR] [CROSS_TRIPLET]
#   OUTPUT_DIR     where to put the binary (default: dist/linux)
#   CROSS_TRIPLET  GNU cross toolchain prefix, e.g. aarch64-linux-gnu (default: native build)
# env: JOBS, STATIC=1 (default), CFLAGS_WARN (extra warning flags, e.g. -Wno-error=...)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/dist/linux}"
TRIPLET="${2:-}"
JOBS="${JOBS:-$(nproc)}"
STATIC="${STATIC:-1}"
BUILD="$ROOT/CPP/7zip/Bundles/Alone2"

MAKE_ARGS=(-j"$JOBS" -f makefile.gcc)
if [ -n "$TRIPLET" ]; then
  MAKE_ARGS+=("CC=${TRIPLET}-gcc" "CXX=${TRIPLET}-g++")
fi
if [ "$STATIC" = 1 ]; then
  MAKE_ARGS+=("LDFLAGS_STATIC_2=-static")
fi
if [ -n "${CFLAGS_WARN:-}" ]; then
  MAKE_ARGS+=("CFLAGS_WARN=$CFLAGS_WARN")
fi

make -C "$BUILD" "${MAKE_ARGS[@]}"

mkdir -p "$OUT"
cp "$BUILD/_o/7zz" "$OUT/7zz"
echo "built: $OUT/7zz"
file "$OUT/7zz" || true
