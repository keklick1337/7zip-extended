#!/bin/bash
# Quick check that a 7zz binary starts and can create / test / extract an archive.
#
# usage: scripts/smoke-test.sh [RUNNER] <path/to/7zz>
#   RUNNER   optional prefix command (qemu-<arch>, wine, ...) or "-"
set -u
if [ $# -ge 2 ]; then RUNNER="$1"; shift; else RUNNER="-"; fi
Z="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
[ "$RUNNER" = "-" ] && RUNNER=""
run() { $RUNNER "$Z" "$@" > /dev/null 2>&1 < /dev/null; }

W="$(mktemp -d "${TMPDIR:-/tmp}/7zzsmoke.XXXXXX")"
trap 'rm -rf "$W"' EXIT
cd "$W" || exit 1
mkdir -p src/sub
head -c 200000 /dev/urandom > src/data.bin
seq 1 5000 > src/sub/nums.txt
echo "smoke" > src/a.txt

run i                                || { echo "SMOKE FAIL: 7zz i"; exit 1; }
run a -bso0 -bsp0 t.7z src           || { echo "SMOKE FAIL: a"; exit 1; }
run a -bso0 -bsp0 -pSm0ke -mhe=on e.7z src || { echo "SMOKE FAIL: a (encrypted)"; exit 1; }
run a -bso0 -bsp0 -tzip t.zip src    || { echo "SMOKE FAIL: a zip"; exit 1; }
run t -bso0 t.7z                     || { echo "SMOKE FAIL: t"; exit 1; }
run x -bso0 -bsp0 -y -oout t.7z      || { echo "SMOKE FAIL: x"; exit 1; }
cmp -s src/data.bin out/src/data.bin || { echo "SMOKE FAIL: extracted data differs"; exit 1; }
cmp -s src/sub/nums.txt out/src/sub/nums.txt || { echo "SMOKE FAIL: extracted data differs"; exit 1; }
printf 'nope\nSm0ke\n' > list.txt
run t -bsp0 -fp./list.txt e.7z       || { echo "SMOKE FAIL: -fp"; exit 1; }
echo "SMOKE OK"
