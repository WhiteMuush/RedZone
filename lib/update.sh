#!/usr/bin/env bash
# lib/update.sh: `redzone update`, and the newer-release notice of `redzone version`. Source-only.
# Only these two commands reach GitHub: running a toolkit never does.

_rz_releases_url() {
    printf '%s\n' "${RZ_RELEASES_URL:-https://github.com/WhiteMuush/RedZone/releases}"
}

# _rz_latest_version <timeout_s>: the latest release, read from the redirect of
# releases/latest (no API call, so no rate limit). Status 1 offline.
_rz_latest_version() {
    local url v
    url="$(curl -fsS -o /dev/null -w '%{redirect_url}' --max-time "$1" "$(_rz_releases_url)/latest" 2>/dev/null)" || return 1
    v="${url##*/v}"
    [[ "${v}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
    printf '%s\n' "${v}"
}

# _rz_newer <a> <b>: status 0 when version a is newer than b.
_rz_newer() {
    local -a a b
    local i
    IFS=. read -r -a a <<< "$1"
    IFS=. read -r -a b <<< "$2"
    for i in 0 1 2; do
        (( 10#${a[i]} > 10#${b[i]} )) && return 0
        (( 10#${a[i]} < 10#${b[i]} )) && return 1
    done
    return 1
}

rz_cmd_version() {
    local latest
    printf 'redzone %s\n' "${RZ_VERSION}"
    [[ -z "${RZ_NO_UPDATE_CHECK:-}" ]] || return 0
    latest="$(_rz_latest_version 2)" || return 0
    if _rz_newer "${latest}" "${RZ_VERSION}"; then
        rz_info "RedZone ${latest} is available. Run: redzone update"
    fi
}

rz_cmd_update() {
    local app latest tmp rc=0
    if (( $# )); then
        rz_fail "update takes no argument: $1" "Usage: redzone update"
        return 1
    fi
    app="$(_rz_data_root)/app"
    # A clone is linked by scripts/install.sh: the release installer would refuse to replace it.
    if [[ "${RZ_ROOT}" != "${app}/"* ]]; then
        rz_fail "this redzone runs from a git clone (${RZ_ROOT})" "Update it with: git -C ${RZ_ROOT} pull"
        return 1
    fi
    if ! latest="$(_rz_latest_version 10)"; then
        rz_fail "could not reach GitHub to find the latest release" "Check your connection and try again."
        return 1
    fi
    if ! _rz_newer "${latest}" "${RZ_VERSION}"; then
        rz_ok "RedZone ${RZ_VERSION} is up to date"
        return 0
    fi
    rz_info "Updating RedZone ${RZ_VERSION} -> ${latest}"
    tmp="$(mktemp)"
    # The installer pins its archive by SHA-256, exactly like curl ... | bash.
    if curl -fsSL --max-time 60 -o "${tmp}" "$(_rz_releases_url)/download/v${latest}/install.sh"; then
        bash "${tmp}" || rc=1
    else
        rz_fail "could not download the ${latest} installer" "Check your connection and try again."
        rc=1
    fi
    rm -f -- "${tmp}"
    if (( rc )) || [[ ! -d "${app}/${latest}" ]]; then
        rz_fail "the update to ${latest} did not finish, ${RZ_VERSION} is still installed" "Run redzone update again; if it fails again, open an issue with the output above."
        return 1
    fi
    # Last: this script runs from that folder.
    rm -rf -- "${app:?}/${RZ_VERSION}"
    rz_ok "RedZone ${latest} installed. Old images can be removed with: redzone clean"
}
