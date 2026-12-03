#!/usr/bin/env bash
# lib/clean.sh: clean and remove, the commands that delete. Source-only.
# Every deletion shows what goes, then asks; without a terminal it needs --yes.

readonly RZ_LABEL="org.whitemuush.redzone=1"

# _rz_approve <yes:0|1> <question>: 0 when the user agreed or passed --yes.
_rz_approve() {
    (( $1 )) && return 0
    if [[ ! -t 0 ]]; then
        rz_fail "no terminal to confirm the deletion" "Run it again with --yes."
        return 1
    fi
    rz_confirm "$2"
}

# _rz_show_targets <rt> <ref...>: one line per image with its size, then the total.
_rz_show_targets() {
    local rt="$1" ref size total=0
    shift
    for ref in "$@"; do
        size="$(_rz_image_size "${rt}" "${ref}")"
        total=$(( total + size ))
        printf '  %-60s %s\n' "${ref}" "$(rz_human "${size}")"
    done
    printf '  %-60s %s\n' "Total (shared layers may free less)" "$(rz_human "${total}")"
}

# _rz_rmi_all <rt> <ref...>: remove each image; one in use is reported and kept. Status 1 if any stayed.
_rz_rmi_all() {
    local rt="$1" ref rc=0
    shift
    for ref in "$@"; do
        if "${rt}" rmi "${ref}" >/dev/null 2>&1; then
            rz_ok "removed ${ref}"
        else
            rz_warn "${ref}: in use by a box or by another image, kept. Stop the box (redzone ps), then try again."
            rc=1
        fi
    done
    return "${rc}"
}

# _rz_dangling <rt>: untagged leftovers of RedZone builds, found by their label.
_rz_dangling() {
    "$1" images --filter dangling=true --filter "label=${RZ_LABEL}" --format '{{.ID}}' 2>/dev/null || true
}

# _rz_clean_targets <rt> <all:0|1>: images to remove, one per line, children first and the base last.
# Without all: old toolkit images and labelled leftovers. With all: every RedZone image.
_rz_clean_targets() {
    local rt="$1" all="$2" current ref
    local -a bases=()
    current="$(_rz_current_tags "$(_rz_base_id "${rt}")")"
    while IFS= read -r ref; do
        [[ -n "${ref}" ]] || continue
        if [[ "${ref}" == localhost/redzone-base:* ]]; then
            if (( all )); then bases+=("${ref}"); fi
        elif (( all )) || ! grep -qxF -- "${ref}" <<< "${current}"; then
            printf '%s\n' "${ref}"
        fi
    done <<< "$(_rz_redzone_images "${rt}")"
    _rz_dangling "${rt}"
    if (( ${#bases[@]} )); then printf '%s\n' "${bases[@]}"; fi
}

# rz_cmd_clean [--all] [--yes]: remove old images; --all removes every RedZone image.
rz_cmd_clean() {
    local all=0 yes=0 rt
    local -a targets=()
    while (( $# )); do
        case "$1" in
            --all) all=1 ;;
            --yes) yes=1 ;;
            *) rz_fail "unknown option for clean: $1" "Usage: redzone clean [--all] [--yes]"; return 1 ;;
        esac
        shift
    done
    rt="$(_rz_manage_runtime)" || return 1
    mapfile -t targets < <(_rz_clean_targets "${rt}" "${all}" | grep .)
    if (( ${#targets[@]} == 0 )); then
        echo "Nothing to clean."
        return 0
    fi
    echo "Images to remove (your toolkit data is kept):"
    _rz_show_targets "${rt}" "${targets[@]}"
    _rz_approve "${yes}" "Remove these ${#targets[@]} images?" || return 1
    _rz_rmi_all "${rt}" "${targets[@]}"
}

# rz_cmd_remove <call_name> [--data] [--yes]: forget a toolkit and remove its images.
rz_cmd_remove() {
    local call="" data=0 yes=0 dir name rt info ref data_dir=""
    local -a targets=()
    while (( $# )); do
        case "$1" in
            --data) data=1 ;;
            --yes)  yes=1 ;;
            -*) rz_fail "unknown option for remove: $1" "Usage: redzone remove <call_name> [--data] [--yes]"; return 1 ;;
            *)  call="$1" ;;
        esac
        shift
    done
    [[ -n "${call}" ]] || { rz_fail "no toolkit given" "Usage: redzone remove <call_name> [--data] [--yes]  (see: redzone list)"; return 1; }
    dir="$(rz_registry_get "${call}")" || { rz_fail "unknown toolkit: ${call}" "See the known ones with: redzone list"; return 1; }
    rt="$(_rz_manage_runtime)" || return 1
    if info="$(_rz_tk_info "${dir}" "")"; then
        IFS=$'\t' read -r name _ <<< "${info}"
    else
        name="${call}"
        rz_warn "${dir}/box.conf unreadable: using the call name '${call}' for its images and data."
    fi
    # The name feeds rm -rf below: only the box.conf name format is accepted.
    [[ "${name}" =~ ^[a-z0-9][a-z0-9-]{0,31}$ ]] || { rz_fail "invalid toolkit name: ${name}" "Fix 'name' in ${dir}/box.conf."; return 1; }
    while IFS= read -r ref; do
        [[ "${ref}" == "localhost/redzone-${name}:"* ]] && targets+=("${ref}")
    done <<< "$(_rz_redzone_images "${rt}")"
    (( data )) && [[ -d "$(_rz_data_root)/${name}" ]] && data_dir="$(_rz_data_root)/${name}"
    echo "Remove toolkit '${call}' (${dir}):"
    (( ${#targets[@]} == 0 )) || _rz_show_targets "${rt}" "${targets[@]}"
    if [[ -n "${data_dir}" ]]; then
        printf '  %-60s %s\n' "DATA ${data_dir}" "$(rz_human "$(_rz_du_bytes "${data_dir}")")"
    else
        echo "  Data kept: $(_rz_data_root)/${name}"
    fi
    _rz_approve "${yes}" "Go ahead?" || return 1
    if (( ${#targets[@]} )); then
        _rz_rmi_all "${rt}" "${targets[@]}" || return 1
    fi
    if [[ -n "${data_dir}" ]]; then
        rm -rf -- "${data_dir}"
        rz_ok "deleted ${data_dir}"
    fi
    rz_registry_del "${call}"
    rz_ok "forgot ${call}: the toolkit folder ${dir} is untouched"
}
