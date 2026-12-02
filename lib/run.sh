#!/usr/bin/env bash
# lib/run.sh: `redzone run`, the whole launch flow (spec section 5). Source-only.

# rz_cmd_run <toolkit_dir|call_name>
rz_cmd_run() {
    local arg="${1:-}" dir tk rt rootless=0 arch base layer data tty=0 by_name=0
    local -a mods=() missing=() args=()
    local register_hint="Run the toolkit once from its folder: cd <toolkit_dir> && redzone run ."

    [[ -n "${arg}" ]] || { rz_fail "no toolkit folder given" "Usage: redzone run <toolkit_dir|call_name>"; return 1; }
    # A bare word is a call name first, so `redzone run nuke` never depends on the current folder.
    if [[ "${arg}" != */* && "${arg}" != . && "${arg}" != .. ]] && dir="$(rz_registry_get "${arg}")"; then
        by_name=1
    else
        dir="${arg}"
    fi
    if ! tk="$(cd -- "${dir}" 2>/dev/null && pwd -P)"; then
        if (( by_name )); then
            rz_fail "toolkit folder not found: ${dir} (registered for ${arg})" "The folder moved? ${register_hint}"
        else
            rz_fail "toolkit folder not found: ${dir}" "Check the path. ${register_hint}"
        fi
        return 1
    fi
    rz_conf_load "${tk}/box.conf" || return 1
    [[ -f "${tk}/${RZ_ENTRY}" ]] \
        || { rz_fail "entry script not found: ${RZ_ENTRY}" "Fix 'entry' in ${tk}/box.conf."; return 1; }
    (( by_name )) || _rz_run_register "${tk}"
    if [[ " ${RZ_MOUNTS} " == *" kube "* && ! -d "${HOME}/.kube" ]]; then
        rz_fail "${HOME}/.kube not found, ${RZ_NAME} needs cluster access" "Create a cluster or copy a kubeconfig to ~/.kube/config."
        return 1
    fi

    rt="$(rz_runtime_detect)"
    [[ "${rt}" != none ]] || { rz_fail "no container runtime found" "$(rz_runtime_install_hint)"; return 1; }
    if rz_runtime_rootless "${rt}"; then
        rootless=1
    else
        rz_warn "${rt} runs as root: controlling a box is close to being root on this machine. Prefer rootless podman."
    fi

    read -ra mods <<< "${RZ_HOST_MODULES}"
    mapfile -t missing < <(rz_preflight_missing_modules "${RZ_SYS_MODULE_DIR:-/sys/module}" "${mods[@]}" || true)
    if (( ${#missing[@]} )); then
        rz_preflight_report "${RZ_NAME}" "${missing[@]}"
        rz_confirm "Continue without them?" || return 1
    fi

    arch="$(rz_host_arch)" || { rz_fail "unsupported CPU: $(uname -m)" "RedZone supports x86_64 and aarch64."; return 1; }
    base="${RZ_BASE_IMAGE:-localhost/redzone-base:dev}"
    layer="$(rz_layer_ensure "${rt}" "${base}" "${arch}")" || return 1

    data="${XDG_DATA_HOME:-${HOME}/.local/share}/redzone/${RZ_NAME}"
    mkdir -p "${data}"
    [[ -t 0 && -t 1 ]] && tty=1
    mapfile -t args < <(rz_run_args "${rt}" "${rootless}" "${layer}" "${tk}" "${data}" "${tty}")
    rz_ok "Entering the ${RZ_NAME} box (${rt}). Data: ${data}"
    exec "${rt}" "${args[@]}"
}

# _rz_run_register <toolkit_dir>: remember call_name -> folder; never blocks a run.
_rz_run_register() {
    local tk="$1" known=""
    [[ "${tk}" != *$'\n'* ]] || return 0
    known="$(rz_registry_get "${RZ_CALL_NAME}" || true)"
    [[ "${known}" != "${tk}" ]] || return 0
    if rz_registry_set "${RZ_CALL_NAME}" "${tk}"; then
        rz_info "Registered: 'redzone ${RZ_CALL_NAME}' now runs ${tk} from any folder."
    else
        rz_warn "could not save the call name ${RZ_CALL_NAME}, use the folder path to run it."
    fi
}
