#!/usr/bin/env bash
# lib/registry.sh: call_name -> toolkit folder, so `redzone <name>` works from anywhere. Source-only.
# One "name=/abs/folder" line per toolkit. A name never contains "=" (box.conf refuses it).

rz_registry_file() {
    printf '%s/redzone/toolkits\n' "${XDG_CONFIG_HOME:-${HOME}/.config}"
}

# rz_registry_get <call_name>: print the folder; status 1 when the name is unknown.
rz_registry_get() {
    local file line
    file="$(rz_registry_file)"
    [[ -r "${file}" ]] || return 1
    while IFS= read -r line; do
        if [[ "${line%%=*}" == "$1" ]]; then
            printf '%s\n' "${line#*=}"
            return 0
        fi
    done < "${file}"
    return 1
}

# rz_registry_set <call_name> <folder>: add or replace the entry.
# Written to a temp file then moved, so a crash never leaves half a registry.
rz_registry_set() {
    local file tmp line
    file="$(rz_registry_file)"
    mkdir -p -- "${file%/*}"
    tmp="$(mktemp "${file}.XXXXXX")"
    if [[ -r "${file}" ]]; then
        while IFS= read -r line; do
            if [[ "${line%%=*}" != "$1" ]]; then
                printf '%s\n' "${line}"
            fi
        done < "${file}" > "${tmp}"
    fi
    printf '%s=%s\n' "$1" "$2" >> "${tmp}"
    chmod 600 -- "${tmp}"
    mv -f -- "${tmp}" "${file}"
}

# rz_registry_del <call_name>: forget the entry; the others stay. Atomic like rz_registry_set.
rz_registry_del() {
    local file tmp line
    file="$(rz_registry_file)"
    [[ -r "${file}" ]] || return 0
    tmp="$(mktemp "${file}.XXXXXX")"
    while IFS= read -r line; do
        if [[ "${line%%=*}" != "$1" ]]; then
            printf '%s\n' "${line}"
        fi
    done < "${file}" > "${tmp}"
    chmod 600 -- "${tmp}"
    mv -f -- "${tmp}" "${file}"
}
