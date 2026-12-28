#!/usr/bin/env bash
set -euo pipefail

source_image=${1:?expected a tagged local image}
registry=harbor.rosti.cz
destination=$registry/rosti-public/dcore
tags=("${source_image##*:}")
if [[ ${FLOATING_TAGS:-false} == true ]]; then
    tags+=("stable${2:-}" "latest${2:-}")
fi

# Keep credentials private to this step on the persistent runner.
auth_dir=$(mktemp -d "$RUNNER_TEMP/harbor.XXXXXXXX")
trap 'rm -f "$auth_dir/auth.json"; rmdir "$auth_dir"' EXIT
printf '%s' "$HARBOR_PASSWORD" | sudo podman login --authfile "$auth_dir/auth.json" \
    --username "$HARBOR_USERNAME" --password-stdin "$registry"
for tag in "${tags[@]}"; do
    sudo podman push --authfile "$auth_dir/auth.json" "$source_image" "docker://$destination:$tag"
done
