#!/usr/bin/env bash
# lib/log.sh: one-line messages on stderr, and the yes/no prompt. Source-only.

if [[ -t 2 && -z "${NO_COLOR:-}" ]]; then
    _RZ_RED=$'\033[31m' _RZ_YEL=$'\033[33m' _RZ_GRN=$'\033[32m'
    _RZ_DIM=$'\033[2m' _RZ_RST=$'\033[0m'
else
    _RZ_RED="" _RZ_YEL="" _RZ_GRN="" _RZ_DIM="" _RZ_RST=""
fi

rz_info() { printf '%sredzone:%s %s\n' "${_RZ_DIM}" "${_RZ_RST}" "$*" >&2; }
rz_ok()   { printf '%sredzone:%s %s\n' "${_RZ_GRN}" "${_RZ_RST}" "$*" >&2; }
rz_warn() { printf '%sredzone:%s %s\n' "${_RZ_YEL}" "${_RZ_RST}" "$*" >&2; }

# rz_fail <cause> <fix>: the error contract, one cause line and one fix line.
rz_fail() {
    printf '%sredzone: error:%s %s\n' "${_RZ_RED}" "${_RZ_RST}" "$1" >&2
    printf '%sredzone: fix:%s   %s\n' "${_RZ_RED}" "${_RZ_RST}" "$2" >&2
    return 1
}

# rz_confirm <question>: default No. Without a terminal the answer is No.
rz_confirm() {
    local reply
    [[ -t 0 ]] || return 1
    printf '%s [y/N] ' "$1" >&2
    read -r reply || return 1
    [[ "${reply}" =~ ^[YyOo]$ ]]
}
