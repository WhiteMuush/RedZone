#!/usr/bin/env bash
# lib/preflight.sh: host checks a box cannot fix by itself. Source-only.
# A box shares the host kernel, so it can neither load nor ship kernel modules.

# rz_preflight_missing_modules <sys_module_dir> [module...]
rz_preflight_missing_modules() {
    local dir="$1" m rc=0
    shift
    for m in "$@"; do
        [[ -d "${dir}/${m}" ]] || { printf '%s\n' "${m}"; rc=1; }
    done
    return "${rc}"
}

# rz_preflight_report <toolkit_name> <module...>
rz_preflight_report() {
    local name="$1"
    shift
    rz_warn "${name} needs kernel modules that are not loaded on this machine: $*"
    rz_warn "A box cannot load them, it shares the host kernel. Load them now with:"
    printf '    sudo modprobe -a %s\n' "$*" >&2
    rz_warn "And to load them at every boot:"
    printf '    %s %s | sudo tee /etc/modules-load.d/redzone-%s.conf\n' "printf '%s\\n'" "$*" "${name}" >&2
}
