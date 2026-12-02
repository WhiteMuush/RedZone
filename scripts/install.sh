#!/usr/bin/env bash
# scripts/install.sh: put `redzone` on the PATH by linking it to this clone.
# A link, not a copy: `git pull` updates the installed command.
set -euo pipefail

RZ_ROOT="$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.." && pwd)"
readonly RZ_ROOT
# shellcheck source=lib/log.sh
source "${RZ_ROOT}/lib/log.sh"

readonly BIN_DIR="${RZ_BIN_DIR:-${HOME}/.local/bin}"
readonly LINK="${BIN_DIR}/redzone"
readonly TARGET="${RZ_ROOT}/redzone"
# Same folder as APP_ROOT in bootstrap/redzone-bootstrap.sh: releases live there.
readonly APP_ROOT="${XDG_DATA_HOME:-${HOME}/.local/share}/redzone/app"

usage() {
    printf 'Usage: scripts/install.sh [--uninstall]\n' >&2
}

is_our_link() {
    [[ -L "${LINK}" && "$(readlink -f -- "${LINK}")" == "$(readlink -f -- "${TARGET}")" ]]
}

# A link into APP_ROOT comes from an installed release: updating may replace it.
is_release_link() {
    [[ -L "${LINK}" && "$(readlink -- "${LINK}")" == "${APP_ROOT}/"* ]]
}

ensure_link() {
    if is_our_link; then
        rz_ok "redzone already installed: ${LINK}"
        return 0
    fi
    if is_release_link; then
        ln -sfn -- "${TARGET}" "${LINK}"
        rz_ok "redzone updated: ${LINK} -> ${TARGET}"
        return 0
    fi
    if [[ -e "${LINK}" || -L "${LINK}" ]]; then
        rz_fail "${LINK} exists and is not this clone's redzone" "Remove or rename it, then run this script again."
        return 1
    fi
    mkdir -p -- "${BIN_DIR}"
    ln -s -- "${TARGET}" "${LINK}"
    rz_ok "redzone installed: ${LINK} -> ${TARGET}"
}

check_path() {
    if [[ ":${PATH}:" != *":${BIN_DIR}:"* ]]; then
        rz_warn "${BIN_DIR} is not on your PATH. Add this line to your shell rc file:"
        # shellcheck disable=SC2016  # $PATH is printed literally, for the rc file
        printf '    export PATH="%s:$PATH"\n' "${BIN_DIR}" >&2
    fi
}

remove_link() {
    if is_our_link; then
        rm -f -- "${LINK}"
        rz_ok "redzone uninstalled: ${LINK} removed"
    elif [[ -e "${LINK}" || -L "${LINK}" ]]; then
        rz_fail "${LINK} is not this clone's redzone, left untouched" "Remove it by hand if you no longer need it."
        return 1
    else
        rz_ok "redzone is not installed in ${BIN_DIR}, nothing to do"
    fi
}

main() {
    case "${1:-}" in
        "")          ensure_link && check_path ;;
        --uninstall) remove_link ;;
        *)           usage; return 2 ;;
    esac
}

main "$@"
