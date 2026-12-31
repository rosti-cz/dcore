#!/usr/bin/env bash
# Scan a disposable copy. The bootc image keeps its dpkg database under /usr.
set -euo pipefail
image=${1:?expected a local image}
out=${2:?expected a report directory}
work=$(mktemp -d "${RUNNER_TEMP:-/var/tmp}/dcore-scan.XXXXXXXX")
container=''
cleanup() {
    rm -rf -- "$work"
    if [[ -n $container ]]; then
        sudo podman rm "$container" >/dev/null
    fi
}
trap cleanup EXIT

version=0.75.0
sha256=c6e65abddb348e25f10549df887045629cf28cc72453cd1c63acb717316b3f3f
curl --fail --silent --show-error --location --retry 3 \
    "https://github.com/aquasecurity/trivy/releases/download/v$version/trivy_${version}_Linux-64bit.tar.gz" \
    -o "$work/trivy.tar.gz"
echo "$sha256  $work/trivy.tar.gz" | sha256sum --check
tar -xzf "$work/trivy.tar.gz" -C "$work" trivy

root="$work/root"
mkdir -p "$root" "$out"
container=$(sudo podman create --pull=never --network=none "$image")
sudo podman export "$container" | tar -xf - --no-same-owner --no-same-permissions -C "$root"
db="$root/var/lib/dpkg"
[[ $(readlink "$db") == /usr/lib/sysimage/dpkg ]]
unlink "$db"
mv "$root/usr/lib/sysimage/dpkg" "$db"
# Include ownership data so Trivy can attribute bundled libraries to Debian.
test -s "$db/info/dpkg.md5sums"

export TRIVY_CACHE_DIR="$work/cache" TMPDIR="$work"
"$work/trivy" rootfs --scanners vuln --list-all-pkgs --offline-scan \
    --skip-java-db-update --skip-version-check --disable-telemetry --no-progress \
    --timeout 15m --format json --output "$out/trivy.json" "$root"
cp "$TRIVY_CACHE_DIR/db/metadata.json" "$out/database.json"
python3 "$(dirname "$0")/summarize-scan.py" "$db/status" "$out/trivy.json" "$image" \
    | tee "$out/summary.md"
if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
    cat "$out/summary.md" >> "$GITHUB_STEP_SUMMARY"
fi
