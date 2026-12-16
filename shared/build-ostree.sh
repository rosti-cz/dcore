#!/usr/bin/env bash
# bootc links against libostree >= 2025.3 even with native composefs.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
ostree_version=2026.7
curl --proto '=https' --tlsv1.2 --retry 3 -fsSL \
    "https://github.com/ostreedev/ostree/releases/download/v${ostree_version}/libostree-${ostree_version}.tar.xz" -o ostree.tar.xz
printf '%s  ostree.tar.xz\n' 43e0295e869927edfd41e7cb9cdf5ca8f8515a6f1460af4b381f1f701168494c | sha256sum --check --strict
tar -xf ostree.tar.xz
libdir="/usr/lib/$(dpkg-architecture -qDEB_HOST_MULTIARCH)"
cd "libostree-${ostree_version}"
./configure --prefix=/usr --sysconfdir=/etc --libdir="$libdir" --libexecdir=/usr/libexec \
    --disable-gtk-doc --disable-introspection --disable-man \
    --with-curl --without-soup --without-soup3 --without-avahi \
    --with-crypto=openssl --without-composefs --without-dracut
make -j 2
make install
ldconfig
# Ship only the shared library and its SONAME link. bootc handles root setup.
install -d "/output$libdir" /output/usr/share/dcore /output/usr/share/licenses/ostree
cp -a "$libdir/libostree-1.so.1" "$(readlink -f "$libdir/libostree-1.so.1")" "/output$libdir/"
cp COPYING /output/usr/share/licenses/ostree/
printf 'ostree=%s\n' "$ostree_version" > /output/usr/share/dcore/boot-stack-versions
