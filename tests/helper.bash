# Shared bats helpers for RedZone.
RZ_ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
# Offline by default: only tests/update.bats lets `redzone version` look for a release.
export RZ_NO_UPDATE_CHECK=1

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

# rz_fake_runtime: a fake podman in $FAKE, answering from files, used through RZ_RUNTIME.
#   ps, images: printed as is. dangling: printed for "images" filtered on dangling AND the label.
#   inspect: "ref id size" lines. busy: refs that rmi refuses. rmi.log: every ref rmi removed.
rz_fake_runtime() {
    FAKE="${BATS_TEST_TMPDIR}/fake"
    mkdir -p "${FAKE}"
    : > "${FAKE}/ps"; : > "${FAKE}/images"; : > "${FAKE}/inspect"
    : > "${FAKE}/dangling"; : > "${FAKE}/busy"; : > "${FAKE}/rmi.log"
    cat > "${FAKE}/rt" <<'EOF'
#!/usr/bin/env bash
d="$(dirname "$0")"
case "$1" in
    ps) cat "$d/ps" ;;
    images)
        if [[ "$*" == *dangling=true* ]]; then
            [[ "$*" == *label=org.whitemuush.redzone=1* ]] && cat "$d/dangling"
        else
            cat "$d/images"
        fi ;;
    image)
        ref="${@: -1}"
        while read -r r id size; do
            if [[ "$r" == "$ref" || "$id" == "$ref" ]]; then
                if [[ "$*" == *".Id"* ]]; then echo "$id"; else echo "$size"; fi
                exit 0
            fi
        done < "$d/inspect"
        exit 1 ;;
    rmi)
        shift
        for r in "$@"; do
            if grep -qxF -- "$r" "$d/busy"; then echo "image is in use by a container" >&2; exit 2; fi
            echo "$r" >> "$d/rmi.log"
        done ;;
esac
EOF
    chmod +x "${FAKE}/rt"
    export RZ_RUNTIME="${FAKE}/rt"
}

# mk_toolkit <name>: a toolkit folder with a minimal box.conf, registered.
mk_toolkit() {
    local d="${BATS_TEST_TMPDIR}/tk-$1"
    mkdir -p "${d}"
    printf 'name=%s\nentry=run.sh\n' "$1" > "${d}/box.conf"
    : > "${d}/run.sh"
    rz_registry_set "$1" "${d}"
}

# current_tag <name>: the tag `redzone run` would build for that toolkit.
current_tag() {
    (
        rz_conf_load "${BATS_TEST_TMPDIR}/tk-$1/box.conf"
        rz_layer_tag sha256:base "$(rz_layer_containerfile "${RZ_BASE_IMAGE}" "$(rz_host_arch)")"
    )
}
