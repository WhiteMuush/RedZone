#!/usr/bin/env bash
# lib/uninstall.sh: `redzone uninstall`, remove RedZone from this machine. Source-only.

# rz_cmd_uninstall [--purge] [--yes]: images, command, rc block, settings, releases; data only with --purge.
rz_cmd_uninstall() {
    local purge=0 yes=0 rt cfg data_root rc=0
    local -a targets=()
    while (( $# )); do
        case "$1" in
            --purge) purge=1 ;;
            --yes)   yes=1 ;;
            *) rz_fail "unknown option for uninstall: $1" "Usage: redzone uninstall [--purge] [--yes]"; return 1 ;;
        esac
        shift
    done
    # Both paths feed rm -rf: refuse to guess them without a home.
    [[ -n "${HOME:-}" ]] || { rz_fail "HOME is not set" "Run it from your own session."; return 1; }
    cfg="${XDG_CONFIG_HOME:-${HOME}/.config}/redzone"
    data_root="$(_rz_data_root)"
    rt="$(rz_runtime_detect)"
    [[ "${rt}" == none ]] || mapfile -t targets < <(_rz_clean_targets "${rt}" 1 | grep .)

    echo "This removes RedZone from this machine:"
    if [[ "${rt}" == none ]]; then
        echo "  images: no container runtime found, RedZone images are left as they are"
    elif (( ${#targets[@]} )); then
        _rz_show_targets "${rt}" "${targets[@]}"
    fi
    echo "  the redzone command in ${RZ_BIN_DIR:-${HOME}/.local/bin}, and its block in your shell rc file"
    echo "  settings and registered toolkits: ${cfg}"
    echo "  downloaded releases: ${data_root}/app"
    if (( purge )); then
        echo "  YOUR TOOLKIT DATA: ${data_root} ($(rz_human "$(_rz_du_bytes "${data_root}")"))"
    else
        echo "Kept: your toolkit data in ${data_root} (add --purge to delete it)."
    fi
    _rz_approve "${yes}" "Uninstall RedZone?" || return 1

    if (( ${#targets[@]} )); then
        _rz_rmi_all "${rt}" "${targets[@]}" || rc=1
    fi
    "${RZ_ROOT}/scripts/install.sh" --uninstall || rc=1
    rm -rf -- "${cfg}"
    # Last: this script may itself run from a release folder under app/.
    if (( purge )); then
        rm -rf -- "${data_root}"
    else
        rm -rf -- "${data_root}/app"
    fi
    if (( rc )); then
        rz_warn "RedZone is uninstalled, except what is reported above."
    else
        rz_ok "RedZone is uninstalled. Open a new terminal to drop the completion."
    fi
    return "${rc}"
}
