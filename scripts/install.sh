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
readonly RC_BEGIN="# >>> redzone >>>"
readonly RC_END="# <<< redzone <<<"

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

on_path() {
    [[ ":${PATH}:" == *":${BIN_DIR}:"* ]]
}

check_path() {
    if ! on_path; then
        rz_warn "${BIN_DIR} is not on your PATH. Add this line to your shell rc file:"
        # shellcheck disable=SC2016  # $PATH is printed literally, for the rc file
        printf '    export PATH="%s:$PATH"\n' "${BIN_DIR}" >&2
    fi
}

# user_shell: zsh, bash, or the name of another shell, from $SHELL.
user_shell() {
    printf '%s\n' "${SHELL##*/}"
}

# rc_file <shell>: the rc file we manage for that shell; status 1 for other shells.
rc_file() {
    case "$1" in
        zsh)  printf '%s/.zshrc\n' "${ZDOTDIR:-${HOME}}" ;;
        bash) printf '%s/.bashrc\n' "${HOME}" ;;
        *)    return 1 ;;
    esac
}

# rc_block <shell>: the lines between the markers.
rc_block() {
    printf '%s\n' "${RC_BEGIN}"
    if ! on_path; then
        # shellcheck disable=SC2016  # $PATH is written literally, for the rc file
        printf 'export PATH="%s:$PATH"\n' "${BIN_DIR}"
    fi
    # shellcheck disable=SC2016  # evaluated by the shell at startup, not now
    printf 'command -v redzone >/dev/null 2>&1 && eval "$(redzone completion %s)"\n' "$1"
    printf '%s\n' "${RC_END}"
}

# rc_without_block <rc>: the file content minus our block.
# Pure bash: the release installer runs with a minimal PATH.
rc_without_block() {
    local line skip=0
    [[ -e "$1" ]] || return 0
    while IFS= read -r line || [[ -n "${line}" ]]; do
        if [[ "${line}" == "${RC_BEGIN}" ]]; then
            skip=1
        elif [[ "${line}" == "${RC_END}" ]]; then
            skip=0
        elif (( ! skip )); then
            printf '%s\n' "${line}"
        fi
    done < "$1"
}

# rc_write <rc> <content>: write through the path, so a symlinked rc (dotfiles) stays a symlink.
rc_write() {
    local tmp
    tmp="$(mktemp)"
    printf '%s' "$2" > "${tmp}"
    mkdir -p -- "$(dirname -- "$1")"
    cat -- "${tmp}" > "$1"
    rm -f -- "${tmp}"
}

ensure_rc_block() {
    local sh rc content
    sh="$(user_shell)"
    if [[ -n "${RZ_NO_RC:-}" ]] || ! rc="$(rc_file "${sh}")"; then
        check_path
        return 0
    fi
    content="$(rc_without_block "${rc}")"
    [[ -z "${content}" ]] || content+=$'\n'
    content+="$(rc_block "${sh}")"$'\n'
    rc_write "${rc}" "${content}"
    rz_ok "${rc}: PATH and Tab completion set. Open a new terminal, or run: source ${rc}"
}

remove_rc_block() {
    local rc content
    rc="$(rc_file "$(user_shell)")" || return 0
    [[ -e "${rc}" ]] && grep -qxF -- "${RC_BEGIN}" "${rc}" || return 0
    content="$(rc_without_block "${rc}")"
    [[ -z "${content}" ]] || content+=$'\n'
    rc_write "${rc}" "${content}"
    rz_ok "${rc}: redzone block removed"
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
        "")          ensure_link && ensure_rc_block ;;
        --uninstall) remove_link && remove_rc_block ;;
        *)           usage; return 2 ;;
    esac
}

main "$@"
