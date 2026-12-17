#!/bin/bash
# Packages the Windows build into a zip file: 7zz.exe, 7zz.dll, documentation.
#
# usage: scripts/package-windows.sh BIN_DIR ARCH OUT_DIR
#   BIN_DIR  directory with the built 7zz.exe (and 7zz.dll, if the build created it)
#   ARCH     x64 | x86 | arm64
#   OUT_DIR  directory for the zip file
# env: VERSION (default: from C/7zVersion.h)
set -euo pipefail

BIN_DIR="$1"; ARCH="$2"; OUT="$3"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-$(sed -n 's/^#define MY_VERSION_NUMBERS "\(.*\)"/\1/p' "$ROOT/C/7zVersion.h")}"

[ -f "$BIN_DIR/7zz.exe" ] || { echo "7zz.exe not found in $BIN_DIR" >&2; exit 1; }
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
W="$(mktemp -d "${TMPDIR:-/tmp}/7zzpkg.XXXXXX")"
trap 'rm -rf "$W"' EXIT
DIR="7zz-$VERSION-win-$ARCH"
T="$W/$DIR"; mkdir -p "$T"
cp "$BIN_DIR/7zz.exe" "$T/"
[ -f "$BIN_DIR/7zz.dll" ] && cp "$BIN_DIR/7zz.dll" "$T/"
cp "$ROOT/DOC/License.txt" "$ROOT/DOC/copying.txt" "$ROOT/DOC/unRarLicense.txt" "$ROOT/DOC/readme.txt" "$T/"
cp "$ROOT/DOC/src-history.txt" "$T/History.txt"
cp "$ROOT/README.md" "$T/README-7zip-extended.md"
cp "$ROOT/packaging/7zz.1" "$T/7zz.man"

# zip: prefer 7z (installed on GitHub runners), fall back to zip / PowerShell
if command -v 7z > /dev/null 2>&1; then
  (cd "$W" && 7z a -bso0 -bsp0 -tzip "$OUT/$DIR.zip" "$DIR" > /dev/null)
elif command -v zip > /dev/null 2>&1; then
  (cd "$W" && zip -qr "$OUT/$DIR.zip" "$DIR")
else
  powershell -NoProfile -Command "Compress-Archive -Path '$T' -DestinationPath '$OUT/$DIR.zip'"
fi
ls -la "$OUT"
