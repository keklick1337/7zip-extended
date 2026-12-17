#!/bin/bash
# Packages a built Linux 7zz: .tar.gz, .deb and .rpm
#
# usage: scripts/package-linux.sh BIN ARCH OUT_DIR
#   BIN      path to the built 7zz
#   ARCH     one of: x64 arm64 x86 arm ppc64le s390x riscv64
#   OUT_DIR  directory for the packages
# env: VERSION (default: from C/7zVersion.h), RELEASE (default: 1)
#
# The binary is fully static, so the .deb and .rpm have no dependencies and
# work on every Debian/Ubuntu/Fedora/openSUSE version of that architecture.
set -euo pipefail

BIN="$1"; ARCH="$2"; OUT="$3"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-$(sed -n 's/^#define MY_VERSION_NUMBERS "\(.*\)"/\1/p' "$ROOT/C/7zVersion.h")}"
RELEASE="${RELEASE:-1}"
PACKAGE=7zz
MAINTAINER="keklick1337 <86933883+keklick1337@users.noreply.github.com>"
DESCRIPTION="7-Zip console version with a password list (-fp) and tail masks"
DESCRIPTION_LONG="7zz is the stand-alone console version of 7-Zip (7z, zip, gzip, bzip2, xz, tar, ...).
This build adds two features: -fp<file> tries every password of a list file to open
an encrypted archive, and a mask ending with \$? is matched against the tail of the
item path. The binary is statically linked and has no runtime dependencies."

case "$ARCH" in
  x64)    DEB_ARCH=amd64;  RPM_ARCH=x86_64 ;;
  arm64)  DEB_ARCH=arm64;  RPM_ARCH=aarch64 ;;
  x86)    DEB_ARCH=i386;   RPM_ARCH=i686 ;;
  arm)    DEB_ARCH=armhf;  RPM_ARCH=armv7hl ;;
  ppc64le) DEB_ARCH=ppc64el; RPM_ARCH=ppc64le ;;
  s390x)  DEB_ARCH=s390x;  RPM_ARCH=s390x ;;
  riscv64) DEB_ARCH=riscv64; RPM_ARCH=riscv64 ;;
  *) echo "unknown arch: $ARCH" >&2; exit 1 ;;
esac

[ -x "$BIN" ] || { echo "binary not found: $BIN" >&2; exit 1; }
mkdir -p "$OUT"
W="$(mktemp -d "${TMPDIR:-/tmp}/7zzpkg.XXXXXX")"
trap 'rm -rf "$W"' EXIT

# ---------- common files ----------
DOCS="$W/docs"; mkdir -p "$DOCS"
cp "$ROOT/DOC/License.txt" "$ROOT/DOC/copying.txt" "$ROOT/DOC/unRarLicense.txt" "$ROOT/DOC/readme.txt" "$DOCS/"
cp "$ROOT/DOC/src-history.txt" "$DOCS/History.txt"
cp "$ROOT/README.md" "$DOCS/README-7zip-extended.md"
cp "$ROOT/packaging/7zz.1" "$W/7zz.1"

# ---------- .tar.gz ----------
DIR="7zz-$VERSION-linux-$ARCH"
T="$W/$DIR"; mkdir -p "$T"
cp "$BIN" "$T/7zz"; chmod 755 "$T/7zz"
cp "$W/7zz.1" "$DOCS"/* "$T/"
tar -C "$W" -czf "$OUT/$DIR.tar.gz" "$DIR"

# ---------- .deb ----------
D="$W/deb"
mkdir -p "$D/usr/bin" "$D/usr/share/man/man1" "$D/usr/share/doc/$PACKAGE"
cp "$BIN" "$D/usr/bin/7zz"; chmod 755 "$D/usr/bin/7zz"
gzip -9 -n -c "$W/7zz.1" > "$D/usr/share/man/man1/7zz.1.gz"
cp "$DOCS"/* "$D/usr/share/doc/$PACKAGE/"
rm -f "$D/usr/share/doc/$PACKAGE/License.txt"
{
  echo "Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/"
  echo "Upstream-Name: 7-Zip"
  echo "Upstream-Contact: Igor Pavlov"
  echo "Source: https://github.com/ip7z/7zip (original 7-Zip sources)"
  echo " https://github.com/keklick1337/7zip-extended (this build: -fp password list and \$? masks)"
  echo
  echo "Files: *"
  echo "Copyright: 1999-2026 Igor Pavlov"
  echo " 1999-2026 Igor Pavlov : Public domain (most of the code)"
  echo " 2024 YSergey (abc321) : original changes of 7zip-extended"
  echo " 2025-2026 Vladislav Tislenko (keklick1337) : 7zip-extended changes"
  echo "License: LGPL-2.1-or-later or BSD-3-Clause or PD with unRAR-restriction"
  echo " The code of 7-Zip is distributed under one of these licenses:"
  echo " 1) the GNU LGPL 2.1 (see LGPL-2.1-or-later below) with the unRAR restriction;"
  echo " 2) the BSD 3-clause license (see BSD-3-Clause below);"
  echo " 3) the public domain (the code of Igor Pavlov, where stated)."
  echo " The licenses are reproduced from the files License.txt, copying.txt and"
  echo " unRarLicense.txt of the source distribution."
  echo
  echo "License: LGPL-2.1-or-later with unRAR-restriction"
  echo " [License.txt]"
  sed 's/^/ /' "$ROOT/DOC/License.txt"
  echo " [unRarLicense.txt]"
  sed 's/^/ /' "$ROOT/DOC/unRarLicense.txt"
  echo
  echo "License: BSD-3-Clause"
  echo " [copying.txt]"
  sed 's/^/ /' "$ROOT/DOC/copying.txt"
} > "$D/usr/share/doc/$PACKAGE/copyright"
SIZE_KIB="$(du -sk "$D/usr" | cut -f1)"
SIZE_KIB=$((SIZE_KIB + 1))
mkdir -p "$D/DEBIAN"
LONG_DESC_INDENTED="$(printf '%s\n' "$DESCRIPTION_LONG" | sed 's/^/ /')"
cat > "$D/DEBIAN/control" <<EOF
Package: $PACKAGE
Version: $VERSION-$RELEASE
Section: utils
Priority: optional
Architecture: $DEB_ARCH
Maintainer: $MAINTAINER
Installed-Size: $SIZE_KIB
Conflicts: 7zip, 7zip-standalone
Replaces: 7zip, 7zip-standalone
Homepage: https://github.com/keklick1337/7zip-extended
Description: $DESCRIPTION
$LONG_DESC_INDENTED
EOF
dpkg-deb --root-owner-group --build "$D" "$OUT/${PACKAGE}_${VERSION}-${RELEASE}_${DEB_ARCH}.deb" > /dev/null

# ---------- .rpm ----------
R="$W/rpm"; mkdir -p "$R/SOURCES" "$R/SPECS" "$R/BUILD" "$R/RPMS" "$R/SRPMS" "$R/BUILDROOT"
cp "$BIN" "$R/SOURCES/7zz"; chmod 755 "$R/SOURCES/7zz"
cp "$W/7zz.1" "$DOCS"/* "$R/SOURCES/"
cat > "$R/SPECS/$PACKAGE.spec" <<EOF
Name: $PACKAGE
Version: $VERSION
Release: $RELEASE%{?dist}
Summary: $DESCRIPTION
License: LGPL-2.1-or-later AND BSD-3-Clause AND unRAR
URL: https://github.com/keklick1337/7zip-extended
Source0: 7zz
Source1: 7zz.1
Source2: License.txt
Source3: copying.txt
Source4: unRarLicense.txt
Source5: readme.txt
Source6: History.txt
Source7: README-7zip-extended.md
BuildRoot: %{_tmppath}/%{name}-%{version}-buildroot
AutoReqProv: No
# the binary is already stripped and may be built for another architecture
%global debug_package %{nil}
%global __os_install_post %{nil}

%description
$DESCRIPTION_LONG

%prep

%build

%install
mkdir -p %{buildroot}%{_bindir} %{buildroot}%{_mandir}/man1 %{buildroot}%{_defaultlicensedir}/%{name}
install -m 755 %{SOURCE0} %{buildroot}%{_bindir}/7zz
install -m 644 %{SOURCE1} %{buildroot}%{_mandir}/man1/7zz.1
install -m 644 %{SOURCE2} %{buildroot}%{_defaultlicensedir}/%{name}/License.txt
install -m 644 %{SOURCE3} %{buildroot}%{_defaultlicensedir}/%{name}/copying.txt
install -m 644 %{SOURCE4} %{buildroot}%{_defaultlicensedir}/%{name}/unRarLicense.txt
install -m 644 %{SOURCE5} %{buildroot}%{_defaultlicensedir}/%{name}/readme.txt
install -m 644 %{SOURCE6} %{buildroot}%{_defaultlicensedir}/%{name}/History.txt
install -m 644 %{SOURCE7} %{buildroot}%{_defaultlicensedir}/%{name}/README-7zip-extended.md

%files
%{_bindir}/7zz
%{_mandir}/man1/7zz.1*
%dir %{_defaultlicensedir}/%{name}
%{_defaultlicensedir}/%{name}/*
EOF
rpmbuild --target "$RPM_ARCH" --define "_topdir $R" --define "dist %{nil}" -bb "$R/SPECS/$PACKAGE.spec" > "$W/rpmbuild.log" 2>&1 || { tail -30 "$W/rpmbuild.log"; exit 1; }
cp "$R/RPMS/$RPM_ARCH/${PACKAGE}-${VERSION}-${RELEASE}.${RPM_ARCH}.rpm" "$OUT/"

ls -la "$OUT"
