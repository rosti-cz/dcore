#!/usr/bin/env bash
set -euo pipefail

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
export GNUPGHOME="$work/gnupg"
mkdir -m 0700 "$GNUPGHOME"
download() {
    curl --proto '=https' --tlsv1.2 --retry 3 -fsSL "$1" -o "$2"
}

base=https://downloads.rclone.org
download "$base/version.txt" version.txt
release=$(cat version.txt)
[[ $release =~ ^rclone\ (v[0-9]+\.[0-9]+\.[0-9]+)$ ]] || {
    echo 'Invalid stable rclone release' >&2
    exit 1
}
version=${BASH_REMATCH[1]}
package="rclone-$version-linux-$(dpkg --print-architecture).deb"

# https://rclone.org/release_signing/ lists the active release signing key.
fingerprint=FBF737ECE9F8AB18604BD2AC93935E02FF3B54FA
download https://rclone.org/KEYS KEYS
gpg --batch --import KEYS
download "$base/$version/SHA256SUMS" SHA256SUMS
gpg --batch --status-fd 1 --output checksums --decrypt SHA256SUMS > signature
grep -qF "[GNUPG:] VALIDSIG $fingerprint " signature
download "$base/$version/$package" "$package"
awk -v file="$package" '$2 == file {print $1 "  " file}' checksums | sha256sum --check --strict
dpkg -i "$package"
