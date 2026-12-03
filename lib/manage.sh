#!/usr/bin/env bash
# lib/manage.sh: ps, list and df, so the user sees what RedZone runs and stores. Source-only.
# The tables are data: stdout. Errors go through rz_fail: stderr.

# rz_human <bytes>: a readable size, like "1.5 GB".
rz_human() {
    awk -v b="$1" 'BEGIN {
        split("B KB MB GB TB", u, " "); i = 1
        while (b >= 1024 && i < 5) { b /= 1024; i++ }
        if (i == 1) printf "%d B\n", b; else printf "%.1f %s\n", b, u[i]
    }'
}

# _rz_manage_runtime: print the runtime, or fail when there is none.
_rz_manage_runtime() {
    local rt
    rt="$(rz_runtime_detect)"
    [[ "${rt}" != none ]] || { rz_fail "no container runtime found" "$(rz_runtime_install_hint)"; return 1; }
    printf '%s\n' "${rt}"
}

_rz_data_root() {
    printf '%s/redzone\n' "${XDG_DATA_HOME:-${HOME}/.local/share}"
}

_rz_base_ref() {
    printf '%s\n' "${RZ_BASE_IMAGE:-localhost/redzone-base:dev}"
}

# _rz_du_bytes <path>: disk use in bytes, 0 when the path does not exist.
_rz_du_bytes() {
    local k
    if [[ ! -e "$1" ]]; then
        echo 0
        return 0
    fi
    k="$(du -sk -- "$1" 2>/dev/null | cut -f1)"
    echo $(( ${k:-0} * 1024 ))
}

# _rz_image_size <rt> <ref>: size in bytes, 0 when unknown.
_rz_image_size() {
    local s
    s="$("$1" image inspect --format '{{.Size}}' "$2" 2>/dev/null)" || s=0
    [[ "${s}" =~ ^[0-9]+$ ]] || s=0
    echo "${s}"
}

_rz_base_id() {
    "$1" image inspect --format '{{.Id}}' "$(_rz_base_ref)" 2>/dev/null || true
}

# _rz_redzone_images <rt>: every tagged localhost/redzone-* image, one per line.
_rz_redzone_images() {
    local ref
    while IFS= read -r ref; do
        if [[ "${ref}" == localhost/redzone-* && "${ref}" != *"<none>"* ]]; then
            printf '%s\n' "${ref}"
        fi
    done < <("$1" images --format '{{.Repository}}:{{.Tag}}' 2>/dev/null || true)
}

# _rz_tk_info <dir> <base_id>: "name<TAB>current_tag", the tag `redzone run` would build.
# A subshell, so one toolkit's settings never leak into the next. Status 1 on a bad box.conf.
_rz_tk_info() {
    (
        rz_conf_load "$1/box.conf" 2>/dev/null || exit 1
        tag=""
        if [[ -n "$2" ]]; then
            recipe="$(rz_layer_containerfile "$(_rz_base_ref)" "$(rz_host_arch)" 2>/dev/null)" || exit 1
            tag="$(rz_layer_tag "$2" "${recipe}")"
        fi
        printf '%s\t%s\n' "${RZ_NAME}" "${tag}"
    )
}

# _rz_image_state <rt> <base_id> <name> <tag> <images>: built, outdated, absent or no base.
_rz_image_state() {
    if [[ -z "$2" ]]; then
        echo "no base"
    elif "$1" image inspect "$4" >/dev/null 2>&1; then
        echo built
    elif grep -q "^localhost/redzone-$3:" <<< "$5"; then
        echo outdated
    else
        echo absent
    fi
}

# rz_cmd_ps: running boxes.
rz_cmd_ps() {
    local rt out name image status
    rt="$(_rz_manage_runtime)" || return 1
    out="$("${rt}" ps --filter 'name=^redzone-' --format '{{.Names}}|{{.Image}}|{{.Status}}')" \
        || { rz_fail "${rt} ps failed" "Check that ${rt} works: ${rt} ps"; return 1; }
    if [[ -z "${out}" ]]; then
        echo "No box running."
        return 0
    fi
    printf '%-32s %-44s %s\n' NAME IMAGE STATUS
    while IFS='|' read -r name image status; do
        if [[ "${name}" == redzone-* ]]; then
            printf '%-32s %-44s %s\n' "${name}" "${image}" "${status}"
        fi
    done <<< "${out}"
}

_rz_list_row() {
    printf '%-16s %-15s %-10s %s\n' "$@"
}

# rz_cmd_list: every registered toolkit, its image state and its data size.
rz_cmd_list() {
    local rt file line call dir info name tag base_id images size
    file="$(rz_registry_file)"
    if [[ ! -s "${file}" ]]; then
        echo "No toolkit registered. Run one once: cd <toolkit_dir> && redzone run ."
        return 0
    fi
    rt="$(_rz_manage_runtime)" || return 1
    base_id="$(_rz_base_id "${rt}")"
    images="$(_rz_redzone_images "${rt}")"
    _rz_list_row TOOLKIT IMAGE DATA FOLDER
    while IFS= read -r line; do
        call="${line%%=*}" dir="${line#*=}"
        if [[ ! -f "${dir}/box.conf" ]]; then
            _rz_list_row "${call}" "folder missing" - "${dir}"
        elif ! info="$(_rz_tk_info "${dir}" "${base_id}")"; then
            _rz_list_row "${call}" "bad box.conf" - "${dir}"
        else
            IFS=$'\t' read -r name tag <<< "${info}"
            size="$(rz_human "$(_rz_du_bytes "$(_rz_data_root)/${name}")")"
            _rz_list_row "${call}" "$(_rz_image_state "${rt}" "${base_id}" "${name}" "${tag}" "${images}")" "${size}" "${dir}"
        fi
    done < "${file}"
}

# _rz_current_tags <base_id>: the tag each registered toolkit runs today, one per line.
_rz_current_tags() {
    local file line info name tag
    file="$(rz_registry_file)"
    [[ -r "${file}" && -n "$1" ]] || return 0
    while IFS= read -r line; do
        info="$(_rz_tk_info "${line#*=}" "$1")" || continue
        IFS=$'\t' read -r name tag <<< "${info}"
        printf '%s\n' "${tag}"
    done < "${file}"
}

_rz_df_row() {
    printf '%-8s %-56s %s\n' "$@"
}

# rz_cmd_df: images and data RedZone keeps on disk, with an estimated total.
rz_cmd_df() {
    local rt base_id base_size=0 current ref size kind total=0 d bytes
    rt="$(_rz_manage_runtime)" || return 1
    base_id="$(_rz_base_id "${rt}")"
    current="$(_rz_current_tags "${base_id}")"
    [[ -z "${base_id}" ]] || base_size="$(_rz_image_size "${rt}" "$(_rz_base_ref)")"
    _rz_df_row KIND WHAT SIZE
    while IFS= read -r ref; do
        [[ -n "${ref}" ]] || continue
        size="$(_rz_image_size "${rt}" "${ref}")"
        if [[ "${ref}" == localhost/redzone-base:* ]]; then
            kind=base
            total=$(( total + size ))
        else
            kind=old
            if grep -qxF -- "${ref}" <<< "${current}"; then
                kind=current
            fi
            # Toolkit images are built on the base: count only what they add.
            if (( size > base_size )); then
                total=$(( total + size - base_size ))
            fi
        fi
        _rz_df_row "${kind}" "${ref}" "$(rz_human "${size}")"
    done <<< "$(_rz_redzone_images "${rt}")"
    for d in "$(_rz_data_root)"/*/; do
        [[ -d "${d}" ]] || continue
        bytes="$(_rz_du_bytes "${d}")"
        total=$(( total + bytes ))
        _rz_df_row data "$(basename -- "${d}") (${d%/})" "$(rz_human "${bytes}")"
    done
    _rz_df_row Total "(the shared base is counted once)" "~$(rz_human "${total}")"
}
