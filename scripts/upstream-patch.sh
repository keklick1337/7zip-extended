#!/bin/bash
# Keeps patches/7zip-extended-<version>.patch in sync with the source tree.
#
# usage: scripts/upstream-patch.sh make    # (re)create the patch: clean upstream sources -> this tree
#        scripts/upstream-patch.sh check   # apply the patch to clean upstream sources and
#                                          # check that the result is exactly this tree
#
# The upstream sources are the official tarball of the version in C/7zVersion.h
# (https://github.com/ip7z/7zip/releases). Upstream uses CRLF, this repository LF:
# the text files of the tarball are converted to LF first.
# env: UPSTREAM_TARBALL  use a local 7zXXXX-src.tar.xz instead of downloading it
set -euo pipefail

MODE="${1:-check}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(sed -n 's/^#define MY_VERSION_NUMBERS "\(.*\)"/\1/p' "$ROOT/C/7zVersion.h")"
PATCH="$ROOT/patches/7zip-extended-$VERSION.patch"
TARBALL_NAME="7z${VERSION//./}-src.tar.xz"
URL="https://github.com/ip7z/7zip/releases/download/$VERSION/$TARBALL_NAME"
# directories of this repository that are not part of the upstream sources
EXCLUDES=(-x _original -x _updated_after_upgrade_see_asm_files -x _o -x b -x o)

W="$(mktemp -d "${TMPDIR:-/tmp}/7zzpatch.XXXXXX")"
trap 'rm -rf "$W"' EXIT

TARBALL="${UPSTREAM_TARBALL:-}"
if [ -z "$TARBALL" ]; then
  TARBALL="$W/$TARBALL_NAME"
  echo "downloading $URL"
  curl -fsSL --retry 3 -o "$TARBALL" "$URL"
fi
mkdir -p "$W/a" "$W/b"
tar -xJf "$TARBALL" -C "$W/a"
chmod -R u+w "$W/a"
# CRLF -> LF in the text files only
find "$W/a" -type f -print0 | while IFS= read -r -d '' f; do
  if grep -Iq . "$f"; then sed -i.crlf 's/\r$//' "$f" && rm -f "$f.crlf"; fi
done

for d in Asm C CPP DOC; do cp -R "$ROOT/$d" "$W/b/$d"; done

case "$MODE" in
  make)
    mkdir -p "$ROOT/patches"
    (cd "$W" && diff -ruN "${EXCLUDES[@]}" a b) > "$PATCH.tmp" || [ $? = 1 ]
    {
      echo "7zip-extended $VERSION: -fp password list and \$? tail masks for the console 7zz."
      echo "Original changes by YSergey (abc321), ported to $VERSION and extended by keklick1337."
      echo
      echo "Base: $URL (text files converted CRLF -> LF)"
      echo "Apply: cd 7z${VERSION//./}-src && patch -p1 < 7zip-extended-$VERSION.patch"
      echo
      # no timestamps / exclude options in the headers: the patch depends only on the sources
      sed -E -e 's/^(---|\+\+\+) ([^	]+)	.*/\1 \2/' -e 's/^diff -ruN .* (a\/[^ ]+ b\/[^ ]+)$/diff -ruN \1/' "$PATCH.tmp"
    } > "$PATCH"
    rm -f "$PATCH.tmp"
    echo "written: $PATCH ($(grep -c '^+++ ' "$PATCH") files)"
    ;;
  check)
    [ -f "$PATCH" ] || { echo "ERROR: $PATCH not found (run: $0 make)" >&2; exit 1; }
    (cd "$W/a" && patch -p1 -s --no-backup-if-mismatch < "$PATCH")
    if diff -r "${EXCLUDES[@]}" "$W/a" "$W/b" > "$W/diff.txt"; then
      echo "OK: upstream $VERSION + $(basename "$PATCH") == this tree"
    else
      echo "ERROR: the tree differs from upstream $VERSION + $(basename "$PATCH"):" >&2
      head -50 "$W/diff.txt" >&2
      echo "run '$0 make' and commit the patch" >&2
      exit 1
    fi
    ;;
  *) echo "usage: $0 make|check" >&2; exit 2 ;;
esac
