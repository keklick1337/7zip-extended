#!/bin/bash
# Packages a macOS 7zz into a .tar.gz: 7zz, man page, documentation.
#
# usage: scripts/package-macos.sh BIN ARCH OUT_DIR
#   BIN      path to the built 7zz
#   ARCH     arm64 | x64
#   OUT_DIR  directory for the archive
# env: VERSION (default: from C/7zVersion.h)
set -euo pipefail

BIN="$1"; ARCH="$2"; OUT="$3"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-$(sed -n 's/^#define MY_VERSION_NUMBERS "\(.*\)"/\1/p' "$ROOT/C/7zVersion.h")}"

[ -f "$BIN" ] || { echo "binary not found: $BIN" >&2; exit 1; }
mkdir -p "$OUT"
W="$(mktemp -d "${TMPDIR:-/tmp}/7zzpkg.XXXXXX")"
trap 'rm -rf "$W"' EXIT
DIR="7zz-$VERSION-macos-$ARCH"
T="$W/$DIR"; mkdir -p "$T"
cp "$BIN" "$T/7zz"; chmod 755 "$T/7zz"
cp "$ROOT/packaging/7zz.1" "$T/"
cp "$ROOT/DOC/License.txt" "$ROOT/DOC/copying.txt" "$ROOT/DOC/unRarLicense.txt" "$ROOT/DOC/readme.txt" "$T/"
cp "$ROOT/DOC/src-history.txt" "$T/History.txt"
cp "$ROOT/README.md" "$T/README-7zip-extended.md"
tar -C "$W" -czf "$OUT/$DIR.tar.gz" "$DIR"
ls -la "$OUT/$DIR.tar.gz"
