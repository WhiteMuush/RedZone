#!/usr/bin/env bash
# scripts/test.sh: shellcheck + unit tests. Uses containers for missing tools.
set -euo pipefail

readonly SHELLCHECK_IMAGE="docker.io/koalaman/shellcheck:v0.11.0"
readonly BATS_IMAGE="docker.io/bats/bats:1.14.0"

container_runtime() {
    if command -v podman >/dev/null 2>&1; then
        printf podman
    else
        printf docker
    fi
}

lint() {
    local rt files
    rt="$(container_runtime)"
    mapfile -t files < <(git ls-files '*.sh')
    files+=(redzone)
    if command -v shellcheck >/dev/null 2>&1; then
        shellcheck "${files[@]}"
    else
        "${rt}" run --rm -v "${PWD}:/mnt:ro,z" -w /mnt "${SHELLCHECK_IMAGE}" "${files[@]}"
    fi
    echo "shellcheck OK"
}

unit_tests() {
    local rt
    rt="$(container_runtime)"
    if command -v bats >/dev/null 2>&1; then
        bats tests/
    else
        "${rt}" run --rm -v "${PWD}:/code:ro,z" -w /code "${BATS_IMAGE}" tests/
    fi
}

main() {
    cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
    lint
    unit_tests
}

main "$@"
