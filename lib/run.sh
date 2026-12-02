#!/usr/bin/env bash
# lib/run.sh: `redzone run`, the whole launch flow (spec section 5). Source-only.

# rz_cmd_run <toolkit_dir>
rz_cmd_run() {
    local tk rt rootless=0 arch base layer data tty=0
    local -a mods=() missing=() args=()

    [[ -n "${1:-}" ]] || { rz_fail "no toolkit folder given" "Usage: redzone run <toolkit_dir>"; return 1; }
    tk="$(cd -- "$1" 2>/dev/null && pwd -P)" \
        || { rz_fail "toolkit folder not found: $1" "Check the path and try again."; return 1; }
    rz_conf_load "${tk}/box.conf" || return 1
    [[ -f "${tk}/${RZ_ENTRY}" ]] \
        || { rz_fail "entry script not found: ${RZ_ENTRY}" "Fix 'entry' in ${tk}/box.conf."; return 1; }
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
