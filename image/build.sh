#!/usr/bin/env bash
# image/build.sh: build the RedZone base image locally as localhost/redzone-base:dev.
set -euo pipefail

readonly IMAGE_TAG="localhost/redzone-base:dev"

container_runtime() {
    if [[ -n "${RZ_RUNTIME:-}" ]]; then
        printf '%s' "${RZ_RUNTIME}"
    elif command -v podman >/dev/null 2>&1; then
        printf podman
    else
        printf docker
    fi
}

main() {
    local here rt
    here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
    rt="$(container_runtime)"
    "${rt}" build -t "${IMAGE_TAG}" -f "${here}/Containerfile" "${here}"
}

main "$@"
