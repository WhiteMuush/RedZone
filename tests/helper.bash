# Shared bats helpers for RedZone.
RZ_ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"

# Source every library, the same way the entry script does.
rz_load() {
    local f
    for f in "${RZ_ROOT}"/lib/*.sh; do
        # shellcheck source=/dev/null
        source "${f}"
    done
}

# Integration tests need a real runtime and the base image.
rz_it() {
    [[ "${RZ_IT:-}" == 1 ]] || skip "integration test: set RZ_IT=1"
}

rz_rt() {
    if [[ -n "${RZ_RUNTIME:-}" ]]; then
        printf '%s' "${RZ_RUNTIME}"
    elif command -v podman >/dev/null 2>&1; then
        printf podman
    else
        printf docker
    fi
}

# True when one line of $lines equals $1.
has_arg() {
    local l
    for l in "${lines[@]}"; do
        [[ "${l}" == "$1" ]] && return 0
    done
    return 1
}

# not <cmd...>: fail when cmd succeeds. Use it instead of "! cmd": bats ignores
# a leading "!" on any line that is not the last one of a test.
not() {
    if "$@"; then return 1; fi
}

# True when $1 is immediately followed by $2 in $lines.
has_pair() {
    local i
    for (( i = 0; i + 1 < ${#lines[@]}; i++ )); do
        [[ "${lines[i]}" == "$1" && "${lines[i+1]}" == "$2" ]] && return 0
    done
    return 1
}

# The version the redzone script declares, so tests survive a release bump.
rz_version() {
    sed -n 's/^readonly RZ_VERSION="\(.*\)"$/\1/p' "${RZ_ROOT}/redzone"
}
