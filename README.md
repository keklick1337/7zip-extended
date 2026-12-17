# 7zip-extended

**7zz 26.06** — the console version of [7-Zip](https://github.com/ip7z/7zip) with two additions: a password list (`-fp`) and tail masks (`$?`).

Based on 7-Zip 26.06. Original changes by YSergey (abc321), ported to 26.06 and completed by keklick1337.

## Downloads

Pre-built files are attached to the [releases](../../releases) (built by GitHub Actions for every tag):

| file | platforms |
|---|---|
| `7zz-<ver>-linux-x64.tar.gz`, `-arm64`, `-x86`, `-arm`, `-ppc64le`, `-s390x`, `-riscv64` | Linux, statically linked binary without runtime dependencies |
| `7zz_<ver>-1_amd64.deb`, `_arm64`, `_i386`, `_armhf`, `_ppc64el`, `_s390x`, `_riscv64` | Debian / Ubuntu and derivatives (any version, no dependencies) |
| `7zz-<ver>-1.x86_64.rpm`, `.aarch64`, `.i686`, `.armv7hl`, `.ppc64le`, `.s390x`, `.riscv64` | Fedora / RHEL / openSUSE (no dependencies) |
| `7zz-<ver>-macos-arm64.tar.gz`, `-macos-x64` | macOS 11+ (Apple Silicon) / macOS 10.15+ (Intel) |
| `7zz-<ver>-win-x64.zip`, `-win-x86`, `-win-arm64` | Windows (`7zz.exe`, standalone, MSVC build) |
| `SHA256SUMS` | checksums of all files |

The packages install `/usr/bin/7zz`, the man page `7zz(1)` and the licenses. They conflict with the `7zip` / `7zip-standalone` packages of the distributions (same file name), so the distribution package is replaced.

## Password list (new feature)

`-fp{File}` tries every password of a list file (one password per line, UTF-8; empty lines are skipped) to open an encrypted archive:

```bash
./7zz x encrypted.7z -fppasswords.txt
./7zz t '*.7z' -fppasswords.txt        # several archives: every archive is tried with the whole list
./7zz l encrypted.rar -fppasswords.txt  # listing an archive with encrypted file names
```

- A password given with `-p` is tried first, the list is tried after it.
- When a password works, `Password '<password>' is valid for archive` is printed once per archive.
- Supported: 7z (with and without encrypted file names), zip (ZipCrypto and AES), RAR 3.x and RAR 5 (encrypted data and encrypted file names); commands `x`, `e`, `t`, `l`.
- The data is checked before anything is written to disk: a wrong password never produces files or error messages. When no password of the list works, the usual `Wrong password` error is reported (exit code 2).

## Mask matched from the tail of the path (new feature)

The characters `$?` at the end of an inclusion mask mean that the mask is matched against the tail of the item path (files only), at any depth:

```bash
./7zz x test.7z -i'!*/*ense*.txt$?' -i'!*/*ip*.hhp$?' -i'!*.mak$?' -ssc-      # Linux: quote the mask
7zz.exe x test.7z -i!*/*ense*.txt$? -i!*/*ip*.hhp$? -i!*.mak$? -ssc-          # Windows
```

This extracts every `*.txt` file with "ense" in its name whatever its parent directory is, etc. Without `$?` the same masks only match at the top of the path (the stock way to get all depths is `-r`). The `$?` masks are applied by the commands that work on the items of an archive (`x`, `e`, `t`, `l`), not by `a`.

## Build instruction

### Linux (static binary)

```bash
apt update -y && apt install -y make gcc g++ git
git clone https://github.com/keklick1337/7zip-extended
cd 7zip-extended
scripts/build-linux.sh            # -> dist/linux/7zz (fully static: make ... LDFLAGS_STATIC_2=-static)
# or, as before:
cd CPP/7zip/Bundles/Alone2 && make -j -f makefile.gcc      # -> _o/7zz (dynamic)
```

Cross builds: `scripts/build-linux.sh dist/linux aarch64-linux-gnu` (needs `g++-aarch64-linux-gnu`; also works for `arm-linux-gnueabihf`, `i686-linux-gnu`, `powerpc64le-linux-gnu`, `s390x-linux-gnu`, `riscv64-linux-gnu`).

### macOS

```bash
cd CPP/7zip/Bundles/Alone2
make -j -f ../../cmpl_mac_arm64.mak     # -> b/m_arm64/7zz   (Intel: cmpl_mac_x64.mak -> b/m_x64/7zz)
```

The downloaded binary is not signed: `xattr -d com.apple.quarantine 7zz` before the first start.

### Windows (MSVC)

Open the "x64 Native Tools Command Prompt for VS" (or x86 / ARM64) and run:

```
cd CPP\7zip\Bundles\Alone2
nmake
```

`nmake PLATFORM=x64 O=out` (or `x86` / `arm64`) puts the standalone `7zz.exe` into `out\`. MinGW-w64 works too: `make -f makefile.gcc SystemDrive=C: CC=x86_64-w64-mingw32-gcc CXX=x86_64-w64-mingw32-g++ RC=x86_64-w64-mingw32-windres`.

## Tests

```bash
scripts/build-linux.sh dist/linux && tests/run_tests.sh dist/linux/7zz
```

`tests/run_tests.sh <7zz>` runs about 290 checks (archive formats, `-p`, the password list on 7z / zip / RAR / RAR5, long lists, several archives, Unicode passwords and file names, `$?` masks, update / delete / volumes, benchmark). `RUNNER=qemu-aarch64-static tests/run_tests.sh ./7zz` runs it for a foreign architecture, `RUNNER=wine ...` for the Windows binary. The encrypted RAR test archives come from the libarchive test suite (see `tests/fixtures/README.md`).

## Patch

`patches/7zip-extended-<ver>.patch` contains all changes of this repository against the official 7-Zip sources (`7z<ver>-src.tar.xz` from https://github.com/ip7z/7zip/releases, text files converted CRLF -> LF):

```bash
mkdir 7z2606-src && tar -xJf 7z2606-src.tar.xz -C 7z2606-src && chmod -R u+w 7z2606-src && cd 7z2606-src
find . -type f -exec sh -c 'grep -Iq . "$1" && sed -i "s/\r$//" "$1"' _ {} \;
patch -p1 < 7zip-extended-26.06.patch
```

`scripts/upstream-patch.sh make` regenerates the patch from the tree, `scripts/upstream-patch.sh check` verifies that upstream + patch is exactly the tree (CI runs it).

## CI and releases (`.github/workflows`)

- `build.yml` — builds 7zz and runs `tests/run_tests.sh` with every binary: Linux x64 / arm64 (native), x86 / arm / ppc64le / s390x / riscv64 (static cross builds, tested under qemu-user), macOS arm64 / x64, Windows x64 / x86 / arm64 (MSVC).
- `ci.yml` — every push to `main` and every pull request: `build.yml` and the patch check.
- `release.yml` — push a tag (for example `26.06`): build and test, packages (`.tar.gz`, `.deb`, `.rpm`, `.zip`, `SHA256SUMS`), installs the `.deb` / `.rpm` in clean Debian, Ubuntu (x64 and arm64), Fedora and Rocky Linux containers, and attaches everything to the GitHub release of the tag. Re-running it replaces the files.
- `scripts/package-linux.sh`, `scripts/package-macos.sh`, `scripts/package-windows.sh` can be used locally too.

## Limitations

- The changes are made for the console version (`7zz`) only. The GUI / FileManager / SFX projects of 7-Zip are not updated and do not compile with them.
- Creating `.tgz` / `.tar.gz` archives from several files or a directory fails with `E_INVALIDARG` in the stock 7-Zip 26.x too (upstream behaviour); create `.tar.gz` via `a archive.tar.gz archive.tar` or use `.tar.xz`.
- A RAR 3.x archive with encrypted data: the password can only be found again at the start of a solid group (the decompressor can't be reset in the middle of a solid group), so the password for a solid group has to be found with its first file.