#!/bin/bash
# Functional tests for 7zz (7zip-extended: -fp password list, "$?" masks).
#
# usage: tests/run_tests.sh [path/to/7zz]        (default: CPP/7zip/Bundles/Alone2/_o/7zz)
# env:   RUNNER      prefix command used to start the binary, e.g. "qemu-aarch64-static" or "wine"
#        WORKDIR     directory for the test files (default: new directory in $TMPDIR, removed at exit)
#        KEEP=1      keep the work directory
#        SKIP_BENCH=1  don't run the benchmark (slow under an emulator)
# exit code: 0 = all tests passed, 1 = at least one test failed

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
Z="${1:-$HERE/../CPP/7zip/Bundles/Alone2/_o/7zz}"
Z="$(cd "$(dirname "$Z")" && pwd)/$(basename "$Z")"
RUNNER="${RUNNER:-}"
KEEP="${KEEP:-}"
WORKDIR="${WORKDIR:-}"
SKIP_BENCH="${SKIP_BENCH:-}"
FIXTURES="$HERE/fixtures/rar"

if [ -n "$KEEP" ]; then
  [ -n "$WORKDIR" ] || WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/7zztest.XXXXXX")"
  mkdir -p "$WORKDIR"
else
  WORKDIR="${WORKDIR:-$(mktemp -d "${TMPDIR:-/tmp}/7zztest.XXXXXX")}"
  trap 'rm -rf "$WORKDIR"' EXIT
fi
cd "$WORKDIR" || exit 1

pass=0; fail=0; xfail=0; xpass=0
xfail_mode=0
ok()  { if [ $xfail_mode = 1 ]; then echo "XPASS (unexpected): $1"; xpass=$((xpass+1)); else echo "PASS: $1"; pass=$((pass+1)); fi; }
bad() { if [ $xfail_mode = 1 ]; then echo "XFAIL (known limitation): $1"; xfail=$((xfail+1)); else echo "FAIL: $1"; fail=$((fail+1)); fi; }
# run <7zz args>: output goes to out.txt (CR removed, backslashes replaced by slashes for Windows), prints the exit code
run() { $RUNNER "$Z" "$@" > out.raw 2>&1 < /dev/null; rc=$?; tr -d '\r' < out.raw | sed 's#\\#/#g' > out.txt; echo $rc; }
expect_rc()    { if [ "$3" = "$2" ]; then ok "$1 (rc=$3)"; else bad "$1 (rc=$3, expected $2)"; fi; }
expect_rc_one() { for r in $2; do [ "$3" = "$r" ] && { ok "$1 (rc=$3)"; return; }; done; bad "$1 (rc=$3, expected one of $2)"; }
expect_grep()  { if grep -q -- "$2" "$3"; then ok "$1"; else bad "$1 (pattern '$2' not found in $3)"; fi; }
expect_ngrep() { if grep -q -- "$2" "$3"; then bad "$1 (pattern '$2' unexpectedly found in $3)"; else ok "$1"; fi; }
count_files()  { find "$1" -type f 2>/dev/null | wc -l | tr -d ' '; }
# same_tree <dir1> <dir2>: byte comparison of two trees
same_tree()    { diff -r "$1" "$2" > tree.diff 2>&1; }

echo "binary: $RUNNER $Z"
$RUNNER "$Z" > banner.raw 2>&1 < /dev/null
tr -d '\r' < banner.raw | sed -n '2p'

# ---------- fixture ----------
mkdir -p src/dir1/sub src/dir2 "src/uni dir" src/ense
head -c 300000 /dev/urandom > src/dir1/bin.dat
head -c 50000  /dev/urandom > src/dir1/sub/another.bin
seq 1 20000 > src/numbers.txt
echo "hello world" > src/dir1/hello.txt
echo "license text" > src/dir1/sub/LICENSE.txt
echo "hhp project" > src/dir2/7zip.hhp
echo "readme" > src/dir2/README.md
echo "cpp" > src/dir2/main.cpp
echo "makefile" > src/dir2/extra.mak
echo "unicode contents" > "src/uni dir/файл.txt"
printf 'line1\r\nline2\r\n' > src/crlf.txt
echo "ENSE" > src/ense/a.txt

printf 'wrong1\nwrong2\nSecret123\nwrong4\n' > list_hit3.txt
printf '\xef\xbb\xbfnope1\n\nnope2\r\nSecret123\r\n\r\n' > list_crlf_bom_blank.txt
printf 'nope1\nnope2\nnope3\n' > list_miss.txt
printf 'nope1\r\nnope2\r\n' > list_miss_crlf.txt
printf 'Secret123\nnope\n' > list_first.txt
printf 'w1\nw2\nSecret123\nw4\nOther999\nw6\nPass3word\n' > list_multi.txt
{ for i in $(seq 1 400); do echo "wrong$i"; done; echo "Secret123"; } > list_400.txt
: > list_empty.txt

# ---------- 1. plain 7z ----------
rc=$(run a -bso0 -bsp0 plain.7z src);               expect_rc "7z add plain" 0 "$rc"
rc=$(run t -bso0 plain.7z);                          expect_rc "7z test plain" 0 "$rc"
rc=$(run x -bso0 -bsp0 -y -oout_plain plain.7z);    expect_rc "7z extract plain" 0 "$rc"
same_tree src out_plain/src;                         expect_rc "7z plain content identical" 0 "$?"
rc=$(run l -slt plain.7z);                           expect_rc "7z list -slt" 0 "$rc"
cp out.txt list_plain.txt
expect_grep "7z list shows Path = src/dir1/sub/LICENSE.txt" "Path = src/dir1/sub/LICENSE.txt" list_plain.txt
$RUNNER "$Z" x -bso0 -y -so plain.7z src/dir1/hello.txt > so.txt 2> so_err.txt < /dev/null; rc=$?
expect_rc "7z extract to stdout rc" 0 "$rc"
[ "$(tr -d '\r' < so.txt)" = "hello world" ] && ok "7z -so content" || bad "7z -so content"

# ---------- 2. tar / xz / gz / zip (plain) ----------
rc=$(run a -bso0 -bsp0 all.tar src);          expect_rc "tar add" 0 "$rc"
rc=$(run a -bso0 -bsp0 all.tar.xz all.tar);   expect_rc "tar.xz add" 0 "$rc"
rc=$(run a -bso0 -bsp0 all.tar.gz all.tar);   expect_rc "tar.gz add" 0 "$rc"
rc=$(run a -bso0 -bsp0 one.tgz src/numbers.txt); expect_rc "tgz add (single file)" 0 "$rc"
# NOTE: creating .tgz/.tar.gz from several files or a directory fails with E_INVALIDARG
# also in the stock 7-Zip 26.03 binary (upstream behaviour, unrelated to this build).
rc=$(run a -bso0 -bsp0 plain.zip src);        expect_rc "zip add" 0 "$rc"
rc=$(run x -bso0 -bsp0 -y -oout_zip plain.zip); expect_rc "zip extract" 0 "$rc"
same_tree src out_zip/src;  expect_rc "zip content identical" 0 "$?"
rc=$(run x -bso0 -bsp0 -y -oout_tgz one.tgz);  expect_rc "tgz extract" 0 "$rc"
cmp -s src/numbers.txt out_tgz/numbers.txt;     expect_rc "tgz content identical" 0 "$?"
rc=$(run x -bso0 -bsp0 -y -oout_targz all.tar.gz); expect_rc "tar.gz extract (yields inner .tar)" 0 "$rc"
[ -f out_targz/all.tar ] && ok "tar.gz inner tar extracted" || bad "tar.gz inner tar extracted"
rc=$(run t -bso0 out_targz/all.tar);                    expect_rc "inner tar test" 0 "$rc"
rc=$(run x -bso0 -bsp0 -y -oout_txz all.tar.xz); expect_rc "tar.xz extract (yields inner .tar)" 0 "$rc"
rc=$(run x -bso0 -bsp0 -y -oout_txz_src out_txz/all.tar); expect_rc "inner tar (from xz) extract" 0 "$rc"
same_tree src out_txz_src/src;  expect_rc "tar.xz content identical" 0 "$?"

# ---------- 3. update / delete / multi-volume ----------
cp plain.7z upd.7z
echo "new file" > new.txt
rc=$(run u -bso0 -bsp0 upd.7z new.txt);        expect_rc "7z update" 0 "$rc"
rc=$(run d -bso0 upd.7z src/dir2/main.cpp);    expect_rc "7z delete" 0 "$rc"
rc=$(run t -bso0 upd.7z);                       expect_rc "7z test after update/delete" 0 "$rc"
rc=$(run l -bso0 upd.7z);                       expect_rc "7z list after update/delete" 0 "$rc"
expect_ngrep "deleted file is gone" "main.cpp" out.txt
rc=$(run a -bso0 -bsp0 -v100k -y vol.7z src);   expect_rc "7z multi-volume add" 0 "$rc"
[ -f vol.7z.001 ] && ok "volume .001 exists" || bad "volume .001 exists"
rc=$(run t -bso0 vol.7z.001);                   expect_rc "7z multi-volume test" 0 "$rc"
rc=$(run x -bso0 -bsp0 -y -oout_vol vol.7z.001); expect_rc "7z multi-volume extract" 0 "$rc"
same_tree src out_vol/src;   expect_rc "7z multi-volume content identical" 0 "$?"

# ---------- 4. encrypted archives with -p ----------
rc=$(run a -bso0 -bsp0 -pSecret123 -mhe=on enc_he.7z src);      expect_rc "7z add -mhe=on" 0 "$rc"
rc=$(run a -bso0 -bsp0 -pSecret123 enc_nohe.7z src);            expect_rc "7z add encrypted headers=no" 0 "$rc"
rc=$(run a -bso0 -bsp0 -pSecret123 -ms=off -mhe=on enc_he_ns.7z src); expect_rc "7z add -mhe=on non-solid" 0 "$rc"
rc=$(run t -bso0 -pSecret123 enc_he.7z);                         expect_rc "7z test -p correct (mhe)" 0 "$rc"
cp out.txt t_pcorrect.txt
expect_ngrep "7z -p correct does not print 'Password is valid'" "is valid for archive" t_pcorrect.txt
rc=$(run t -bso0 -pBadPass enc_he.7z);                           expect_rc "7z test -p wrong (mhe) -> rc 2" 2 "$rc"
expect_grep "7z -p wrong reports wrong password" "Wrong password" out.txt
rc=$(run x -bso0 -bsp0 -y -pSecret123 -oout_he enc_he.7z);      expect_rc "7z extract -p correct (mhe)" 0 "$rc"
same_tree src out_he/src;  expect_rc "7z mhe content identical" 0 "$?"
rc=$(run t -bso0 -pBadPass enc_nohe.7z);                         expect_rc "7z test -p wrong (no mhe) -> rc 2" 2 "$rc"
expect_grep "7z -p wrong (no mhe) reports wrong password" "Wrong password" out.txt
rc=$(run a -bso0 -bsp0 -pSecret123 -tzip zipcrypto.zip src);     expect_rc "zip add ZipCrypto" 0 "$rc"
rc=$(run a -bso0 -bsp0 -pSecret123 -tzip -mem=AES256 zipaes.zip src); expect_rc "zip add AES256" 0 "$rc"
rc=$(run t -bso0 -pSecret123 zipcrypto.zip);                     expect_rc "zip ZipCrypto test -p correct" 0 "$rc"
rc=$(run t -bso0 -pBadPass zipcrypto.zip);                       expect_rc "zip ZipCrypto test -p wrong -> rc 2" 2 "$rc"
expect_grep "zip ZipCrypto -p wrong reports wrong password" "Wrong password" out.txt
rc=$(run t -bso0 -pBadPass zipaes.zip);                          expect_rc "zip AES256 -p wrong -> rc 2" 2 "$rc"
expect_grep "zip AES256 -p wrong reports wrong password" "Wrong password" out.txt

# ---------- 5. 7z + password list (-fp) ----------
rc=$(run x -bsp0 -y -fp./list_hit3.txt -oout_fp_he enc_he.7z); expect_rc "7z -fp list (hit on line 3, mhe) extract" 0 "$rc"
cp out.txt fp_he.txt
expect_grep "7z -fp prints 'Password ... is valid'" "Password 'Secret123' is valid for archive" fp_he.txt
n=$(grep -c "is valid for archive" fp_he.txt); [ "$n" = 1 ] && ok "7z -fp prints the password once" || bad "7z -fp prints the password once ($n times)"
same_tree src out_fp_he/src;  expect_rc "7z -fp content identical" 0 "$?"
rc=$(run t -bsp0 -fp./list_hit3.txt enc_he.7z);               expect_rc "7z -fp test (mhe)" 0 "$rc"
rc=$(run x -bsp0 -y -fp./list_crlf_bom_blank.txt -oout_fp_he2 enc_he.7z); expect_rc "7z -fp list with BOM, CRLF and blank lines" 0 "$rc"
same_tree src out_fp_he2/src;  expect_rc "7z -fp (BOM/CRLF list) content identical" 0 "$?"
rc=$(run t -bsp0 -fp./list_hit3.txt enc_nohe.7z);             expect_rc "7z -fp test (hit on line 3, no mhe)" 0 "$rc"
rc=$(run x -bsp0 -y -fp./list_hit3.txt -oout_fp_nohe enc_nohe.7z); expect_rc "7z -fp list (hit on line 3, no mhe) extract" 0 "$rc"
same_tree src out_fp_nohe/src;  expect_rc "7z -fp (no mhe) content identical" 0 "$?"
expect_grep "7z -fp (no mhe) prints 'Password ... is valid'" "Password 'Secret123' is valid for archive" out.txt
rc=$(run t -bsp0 -fp./list_hit3.txt enc_he_ns.7z);            expect_rc "7z -fp test (mhe, non-solid, several folders)" 0 "$rc"
rc=$(run x -bsp0 -y -fp./list_hit3.txt -oout_fp_ns enc_he_ns.7z); expect_rc "7z -fp extract (mhe, non-solid)" 0 "$rc"
same_tree src out_fp_ns/src;  expect_rc "7z -fp (non-solid) content identical" 0 "$?"
rc=$(run t -bsp0 -fp./list_400.txt enc_nohe.7z);              expect_rc "7z -fp 400 wrong passwords before the right one (no mhe)" 0 "$rc"
rc=$(run t -bsp0 -fp./list_400.txt enc_he_ns.7z);             expect_rc "7z -fp 400 wrong passwords before the right one (mhe, non-solid)" 0 "$rc"
rc=$(run t -bsp0 -fp./list_miss.txt enc_he.7z);               expect_rc "7z -fp list all wrong (mhe) -> rc 2" 2 "$rc"
expect_grep "7z -fp all wrong reports wrong password" "Wrong password" out.txt
rc=$(run t -bsp0 -fp./list_miss_crlf.txt enc_nohe.7z);        expect_rc "7z -fp list all wrong (no mhe) -> rc 2" 2 "$rc"
expect_grep "7z -fp all wrong (no mhe) reports wrong password" "Wrong password" out.txt
rc=$(run t -bsp0 -fp./list_first.txt enc_he.7z);              expect_rc "7z -fp list (hit on line 1, mhe)" 0 "$rc"
rc=$(run t -bsp0 -fp./list_first.txt enc_nohe.7z);            expect_rc "7z -fp list (hit on line 1, no mhe)" 0 "$rc"
rc=$(run t -bsp0 -pBadPass -fp./list_hit3.txt enc_he.7z);     expect_rc "7z -p wrong + -fp with correct password (mhe)" 0 "$rc"
rc=$(run t -bsp0 -pBadPass -fp./list_hit3.txt enc_nohe.7z);   expect_rc "7z -p wrong + -fp with correct password (no mhe)" 0 "$rc"
rc=$(run t -bsp0 -pSecret123 -fp./list_miss.txt enc_he.7z);   expect_rc "7z -p correct + -fp all wrong (mhe)" 0 "$rc"
rc=$(run t -bsp0 -pSecret123 -fp./list_miss.txt enc_nohe.7z); expect_rc "7z -p correct + -fp all wrong (no mhe)" 0 "$rc"
rc=$(run t -bsp0 -pBadPass -fp./list_miss.txt enc_he.7z);     expect_rc "7z -p wrong + -fp all wrong -> rc 2" 2 "$rc"
# partial extraction of a solid archive with the password list
rc=$(run x -bsp0 -y -fp./list_hit3.txt -oout_fp_part enc_nohe.7z src/dir1/hello.txt); expect_rc "7z -fp extract a single file of a solid archive" 0 "$rc"
cmp -s src/dir1/hello.txt out_fp_part/src/dir1/hello.txt;     expect_rc "7z -fp single file content identical" 0 "$?"
[ "$(count_files out_fp_part)" = 1 ] && ok "7z -fp single file: exactly 1 file" || bad "7z -fp single file: exactly 1 file"
rc=$(run e -bsp0 -y -fp./list_hit3.txt -oout_fp_e enc_nohe.7z); expect_rc "7z e (flatten paths) with -fp" 0 "$rc"
[ -f out_fp_e/hello.txt ] && ok "7z e -fp: flattened file exists" || bad "7z e -fp: flattened file exists"
$RUNNER "$Z" x -bsp0 -y -so -fp./list_hit3.txt enc_nohe.7z src/dir1/hello.txt > so2.txt 2> /dev/null < /dev/null; rc=$?
expect_rc "7z -so with -fp rc" 0 "$rc"
[ "$(tr -d '\r' < so2.txt)" = "hello world" ] && ok "7z -so with -fp content" || bad "7z -so with -fp content"
# no password found in the file / the file does not exist / it is a directory / it is empty:
# 7zz falls back to asking for a password (stdin is /dev/null here), it must not crash
rc=$(run t -bsp0 -fp./does_not_exist.txt enc_he.7z);   expect_rc_one "7z -fp nonexistent list -> no crash" "0 2 255" "$rc"
mkdir -p empty_dir
rc=$(run t -bsp0 -fp./empty_dir enc_he.7z);             expect_rc_one "7z -fp directory -> no crash" "0 2 255" "$rc"
rc=$(run t -bsp0 -fp./list_empty.txt enc_he.7z);        expect_rc_one "7z -fp empty list -> no crash" "0 2 255" "$rc"
rc=$(run t -bsp0 -pSecret123 -fp./does_not_exist.txt enc_he.7z); expect_rc "7z -p correct + -fp nonexistent list" 0 "$rc"
# the list command uses the password list too
rc=$(run l -bsp0 -fp./list_hit3.txt enc_he.7z);          expect_rc "7z list -fp (mhe)" 0 "$rc"
expect_grep "7z list -fp shows the files" "LICENSE.txt" out.txt
expect_grep "7z list -fp prints 'Password ... is valid'" "Password 'Secret123' is valid for archive" out.txt
rc=$(run l -bsp0 -fp./list_hit3.txt enc_nohe.7z);        expect_rc "7z list -fp (no mhe)" 0 "$rc"
expect_grep "7z list -fp (no mhe) shows the files" "LICENSE.txt" out.txt
rc=$(run l -bsp0 -fp./list_miss.txt enc_he.7z);          expect_rc "7z list -fp all wrong (mhe) -> rc 2" 2 "$rc"

# ---------- 6. several archives in one run with one list ----------
rc=$(run a -bso0 -bsp0 -pSecret123 -mhe=on multi1.7z src/dir1/hello.txt);    expect_rc "multi: add 7z (mhe)" 0 "$rc"
rc=$(run a -bso0 -bsp0 -pOther999 multi2.7z src/dir2/README.md);            expect_rc "multi: add 7z (no mhe)" 0 "$rc"
rc=$(run a -bso0 -bsp0 -pPass3word -tzip multi3.zip src/crlf.txt);          expect_rc "multi: add zip" 0 "$rc"
rc=$(run t -bsp0 -fp./list_multi.txt 'multi*');                          expect_rc "multi: test 3 archives with one list" 0 "$rc"
n=$(grep -c "is valid for archive" out.txt); [ "$n" = 3 ] && ok "multi: 3 passwords found (list restarts for every archive)" || bad "multi: 3 passwords found (got $n)"
grep -q "Password 'Secret123' is valid" out.txt && grep -q "Password 'Other999' is valid" out.txt && grep -q "Password 'Pass3word' is valid" out.txt && ok "multi: the right password is reported for every archive" || bad "multi: the right password is reported for every archive"
expect_grep "multi: all archives OK" "OK archives: 3" out.txt
rc=$(run x -bsp0 -y -fp./list_multi.txt -oout_multi_wild 'multi*');          expect_rc "multi: extract with wildcards" 0 "$rc"
cmp -s src/dir1/hello.txt out_multi_wild/src/dir1/hello.txt && cmp -s src/dir2/README.md out_multi_wild/src/dir2/README.md && cmp -s src/crlf.txt out_multi_wild/src/crlf.txt && ok "multi: extracted files identical" || bad "multi: extracted files identical"
rc=$(run l -bsp0 -fp./list_multi.txt 'multi*');                              expect_rc "multi: list with wildcards" 0 "$rc"

# ---------- 7. zip + password list ----------
rc=$(run x -bsp0 -y -fp./list_hit3.txt -oout_zipcrypto zipcrypto.zip);  expect_rc "zip ZipCrypto -fp list extract" 0 "$rc"
same_tree src out_zipcrypto/src;  expect_rc "zip ZipCrypto -fp content identical" 0 "$?"
rc=$(run x -bsp0 -y -fp./list_hit3.txt -oout_zipaes zipaes.zip);        expect_rc "zip AES256 -fp list extract" 0 "$rc"
same_tree src out_zipaes/src;     expect_rc "zip AES256 -fp content identical" 0 "$?"
rc=$(run t -bsp0 -fp./list_hit3.txt zipaes.zip);                         expect_rc "zip AES256 -fp list test" 0 "$rc"
rc=$(run t -bsp0 -fp./list_400.txt zipcrypto.zip);                       expect_rc "zip ZipCrypto -fp 400 wrong passwords (1-byte check must not get stuck)" 0 "$rc"
rc=$(run t -bsp0 -fp./list_400.txt zipaes.zip);                          expect_rc "zip AES256 -fp 400 wrong passwords" 0 "$rc"
rc=$(run t -bsp0 -fp./list_miss.txt zipcrypto.zip);                      expect_rc "zip ZipCrypto -fp all wrong -> rc 2" 2 "$rc"
expect_grep "zip ZipCrypto -fp all wrong reports wrong password" "Wrong password" out.txt
rc=$(run t -bsp0 -fp./list_miss.txt zipaes.zip);                         expect_rc "zip AES256 -fp all wrong -> rc 2" 2 "$rc"
expect_grep "zip AES256 -fp all wrong reports wrong password" "Wrong password" out.txt
rc=$(run t -bsp0 -pBadPass -fp./list_hit3.txt zipcrypto.zip);            expect_rc "zip ZipCrypto -p wrong + -fp correct" 0 "$rc"
rc=$(run t -bsp0 -pSecret123 -fp./list_miss.txt zipcrypto.zip);          expect_rc "zip ZipCrypto -p correct + -fp all wrong" 0 "$rc"
rc=$(run t -bsp0 -pBadPass -fp./list_miss.txt zipcrypto.zip);            expect_rc "zip ZipCrypto -p wrong + -fp all wrong -> rc 2" 2 "$rc"
rc=$(run x -bsp0 -y -fp./list_hit3.txt -oout_zip_part zipcrypto.zip src/dir1/hello.txt); expect_rc "zip ZipCrypto -fp single file" 0 "$rc"
cmp -s src/dir1/hello.txt out_zip_part/src/dir1/hello.txt;               expect_rc "zip ZipCrypto -fp single file content" 0 "$?"
rc=$(run l -bsp0 -fp./list_hit3.txt zipaes.zip);                         expect_rc "zip list -fp (no encrypted names: works)" 0 "$rc"

# ---------- 8. password list: encoding and file name ----------
printf 'w1\nw2\nпароль123\nw4\n' > "список паролей.txt"
rc=$(run a -bso0 -bsp0 -pпароль123 -mhe=on uni_he.7z src/dir1/hello.txt);      expect_rc "7z add with a non-ASCII password" 0 "$rc"
rc=$(run t -bsp0 '-fpсписок паролей.txt' uni_he.7z);                             expect_rc "7z -fp: non-ASCII password on line 3, list file with a non-ASCII name" 0 "$rc"
# the console encoding of a non-ASCII password differs between systems: check the line, not the exact bytes
if grep -q "Password '.*' is valid for archive" out.txt; then ok "7z -fp prints the non-ASCII password"; else bad "7z -fp prints the non-ASCII password"; fi
rc=$(run x -bsp0 -y -oout_uni -pпароль123 uni_he.7z);                           expect_rc "7z -p non-ASCII extract" 0 "$rc"
cmp -s src/dir1/hello.txt out_uni/src/dir1/hello.txt;                           expect_rc "7z -p non-ASCII content identical" 0 "$?"
printf '\xef\xbb\xbf' > list_bom_only.txt
rc=$(run t -bsp0 -fp./list_bom_only.txt -pпароль123 uni_he.7z);                 expect_rc "7z -fp file with only a BOM + -p correct" 0 "$rc"

# ---------- 9. RAR archives (test files from the libarchive test suite) ----------
if [ -d "$FIXTURES" ]; then
  printf 'w1\nw2\npassword\nw4\npassword2\n' > list_rar.txt
  printf 'x1\nx2\n12345678\nx4\n' > list_rar2.txt
  rar_check() { # rar_check <archive> <list file> <password> <check file contents: 1|0> <rc of extraction with -p: 0|2>
    arch="$FIXTURES/$1"
    rm -rf out_rar; mkdir out_rar
    rc=$(run x -bsp0 -y -oout_rar -fp./$2 "$arch");  expect_rc "rar x -fp: $1" 0 "$rc"
    expect_grep "rar x -fp: $1 password found" "Password '$3' is valid for archive" out.txt
    expect_grep "rar x -fp: $1 everything ok" "Everything is Ok" out.txt
    if [ "$4" = 1 ]; then
      for f in a b c d; do
        [ "$(tr -d '\r\n' < out_rar/$f.txt)" = "This is from $f.txt" ] && ok "rar x -fp: $1 $f.txt content" || bad "rar x -fp: $1 $f.txt content"
      done
    fi
    rm -rf out_rar; mkdir out_rar
    rc=$(run x -bsp0 -y -oout_rar -p$3 "$arch");  expect_rc "rar x -p: $1" "$5" "$rc"
    if [ "$4" = 1 ]; then
      for f in a b c; do
        [ "$(tr -d '\r\n' < out_rar/$f.txt)" = "This is from $f.txt" ] && ok "rar x -p: $1 $f.txt content" || bad "rar x -p: $1 $f.txt content"
      done
    fi
    rc=$(run t -bsp0 -fp./$2 "$arch");  expect_rc "rar t -fp: $1" 0 "$rc"
    rc=$(run t -bso0 -bsp0 -pWrongPass "$arch"); expect_rc "rar t -p wrong: $1 -> rc 2" 2 "$rc"
  }
  rar_check test_read_format_rar4_encrypted.rar                   list_rar.txt  password  1 2
  rar_check test_read_format_rar4_solid_encrypted.rar             list_rar.txt  password  1 0
  rar_check test_read_format_rar4_encrypted_filenames.rar         list_rar.txt  password  1 0
  rar_check test_read_format_rar4_solid_encrypted_filenames.rar   list_rar.txt  password  1 0
  rar_check test_read_format_rar5_encrypted.rar                   list_rar.txt  password  1 2
  rar_check test_read_format_rar5_solid_encrypted.rar             list_rar.txt  password  1 0
  rar_check test_read_format_rar5_encrypted_filenames.rar         list_rar.txt  password  1 0
  rar_check test_read_format_rar5_solid_encrypted_filenames.rar   list_rar.txt  password  1 0
  rar_check test_read_format_rar_encryption_data.rar              list_rar2.txt 12345678 0 0
  rar_check test_read_format_rar_encryption_partially.rar         list_rar2.txt 12345678 0 0
  rar_check test_read_format_rar_encryption_header.rar            list_rar2.txt 12345678 0 0
  # listing archives with encrypted file names needs the password too
  for a in test_read_format_rar4_encrypted_filenames.rar test_read_format_rar5_encrypted_filenames.rar; do
    rc=$(run l -bsp0 -fp./list_rar.txt "$FIXTURES/$a");  expect_rc "rar l -fp (encrypted file names): $a" 0 "$rc"
    expect_grep "rar l -fp shows the files: $a" "d.txt" out.txt
    expect_ngrep "rar l -fp does not ask for a password: $a" "Enter password" out.txt
  done
  rc=$(run l -bsp0 -fp./list_rar2.txt "$FIXTURES/test_read_format_rar_encryption_header.rar"); expect_rc "rar l -fp (encrypted headers)" 0 "$rc"
  expect_grep "rar l -fp shows the files (encrypted headers)" "bar.txt" out.txt
  # d.txt of the non-solid archives without name encryption uses a second password
  rm -rf out_rar; mkdir out_rar
  rc=$(run x -bsp0 -y -oout_rar -fp./list_rar.txt "$FIXTURES/test_read_format_rar4_encrypted.rar")
  [ "$(tr -d '\r\n' < out_rar/d.txt)" = "This is from d.txt" ] && ok "rar: two different passwords in one archive (b.txt, d.txt)" || bad "rar: two different passwords in one archive (b.txt, d.txt)"
  rc=$(run t -bsp0 -fp./list_miss.txt "$FIXTURES/test_read_format_rar4_encrypted.rar"); expect_rc "rar t -fp all wrong -> rc 2" 2 "$rc"
else
  echo "SKIP: RAR fixtures not found in $FIXTURES"
fi

# ---------- 10. "$?" reverse wildcard ----------
rc=$(run x -bsp0 -y -oout_rev -i'!*/*ense*.txt$?' -i'!*/*ip*.hhp$?' -i'!*.mak$?' -ssc- plain.7z); expect_rc "reverse-mask extract rc" 0 "$rc"
(cd out_rev && find . -type f | sort) > rev_manifest.txt
printf './src/dir1/sub/LICENSE.txt\n./src/dir2/7zip.hhp\n./src/dir2/extra.mak\n' > rev_expected.txt
diff rev_expected.txt rev_manifest.txt > rev.diff 2>&1; expect_rc "reverse-mask extracted exactly the expected files" 0 "$?"
cat rev.diff
rc=$(run x -bso0 -bsp0 -y -oout_fwd -i'!*/*ense*.txt' -i'!*/*ip*.hhp' -i'!*.mak' -ssc- plain.7z); expect_rc "forward-mask extract rc" 0 "$rc"
n=$(count_files out_fwd); [ "$n" = 0 ] && ok "forward-mask (no anchor, no -r) extracts 0 files" || bad "forward-mask (no anchor, no -r) extracts $n files (expected 0)"
rc=$(run x -bso0 -bsp0 -y -oout_fwd2 -r -i'!*/*ense*.txt' -i'!*/*ip*.hhp' -i'!*.mak' -ssc- plain.7z); expect_rc "forward-mask -r extract rc" 0 "$rc"
n=$(count_files out_fwd2); [ "$n" = 3 ] && ok "forward-mask with -r extracts 3 files" || bad "forward-mask with -r extracts $n files (expected 3)"
rc=$(run x -bso0 -bsp0 -y -oout_rev2 -i'!*/*ense$?' plain.7z); expect_rc "reverse-mask dir-only name rc" 0 "$rc"
n=$(count_files out_rev2); [ "$n" = 0 ] && ok "reverse-mask dir-only name extracts nothing" || bad "reverse-mask dir-only name extracts $n files"
rc=$(run x -bso0 -bsp0 -y -oout_rev3 -i'!*/*/sub/LICENSE.txt$?' plain.7z); expect_rc "reverse-mask explicit tail path rc" 0 "$rc"
n=$(count_files out_rev3); [ "$n" = 1 ] && ok "reverse-mask explicit tail path extracts 1 file" || bad "reverse-mask explicit tail path extracts $n files"
rc=$(run x -bso0 -bsp0 -y -oout_inc -i'!*.txt' plain.7z); expect_rc "-i!*.txt rc" 0 "$rc"
n=$(count_files out_inc); [ "$n" = 0 ] && ok "-i!*.txt (no -r) extracts 0 files (all files are below src/)" || bad "-i!*.txt (no -r) extracts $n files (expected 0)"
rc=$(run x -bso0 -bsp0 -y -oout_inc2 -r -i'!*.txt' plain.7z); expect_rc "-r -i!*.txt rc" 0 "$rc"
n=$(count_files out_inc2); [ "$n" = 6 ] && ok "-r -i!*.txt extracts 6 files" || bad "-r -i!*.txt extracts $n files (expected 6)"
rc=$(run x -bso0 -bsp0 -y -oout_exc -r -x'!*.dat' plain.7z); expect_rc "-r -x!*.dat rc" 0 "$rc"
n=$(find out_exc -type f -name '*.dat' | wc -l | tr -d ' '); [ "$n" = 0 ] && ok "-r -x!*.dat excludes .dat" || bad "-r -x!*.dat left $n .dat files"
# "$?" masks select items that are inside an archive (listing / extraction), they are not a source for the add command
rc=$(run l -bso0 -slt -ssc- -i'!*/*ense*.txt$?' plain.7z); expect_rc "reverse-mask on list rc" 0 "$rc"
expect_grep "reverse-mask list included LICENSE.txt" "Path = src/dir1/sub/LICENSE.txt" out.txt
expect_ngrep "reverse-mask list excluded numbers.txt" "numbers.txt" out.txt
n=$(grep -c '^Path = src/' out.txt); [ "$n" = 1 ] && ok "reverse-mask list: exactly 1 item" || bad "reverse-mask list: $n items (expected 1)"

# ---------- 11. misc ----------
rc=$(run h -bso0 -scrcSHA256 src/dir1/hello.txt); expect_rc "hash command" 0 "$rc"
if [ -z "${SKIP_BENCH:-}" ]; then
  $RUNNER "$Z" b 1 -mmt=2 -md=18 > bench.txt 2>&1 < /dev/null; rc=$?
  expect_rc "benchmark 1 iteration" 0 "$rc"
  expect_grep "benchmark prints result" "Tot:" bench.txt
fi
cp plain.7z rn.7z
rc=$(run rn -bso0 rn.7z src/dir1/hello.txt src/dir1/renamed.txt); expect_rc "rn command (rename inside archive)" 0 "$rc"
rc=$(run t -bso0 rn.7z);                       expect_rc "renamed archive test" 0 "$rc"
rc=$(run l -bso0 -slt rn.7z);                  expect_rc "renamed archive list" 0 "$rc"
expect_grep "rename is visible" "Path = src/dir1/renamed.txt" out.txt
rc=$(run x -bsp0 -y -fp./list_hit3.txt -oout_fp_rar_rn -i'!*/*.txt$?' enc_nohe.7z); expect_rc "-fp together with a \$? mask" 0 "$rc"
[ "$(count_files out_fp_rar_rn)" = 6 ] && ok "-fp + \$? mask: 6 .txt files" || bad "-fp + \$? mask: $(count_files out_fp_rar_rn) files (expected 6)"

echo "=== SUMMARY: pass=$pass fail=$fail xfail=$xfail xpass=$xpass ==="
[ "$fail" -eq 0 ] && [ "$xpass" -eq 0 ]
