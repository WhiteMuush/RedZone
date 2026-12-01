#!/usr/bin/env bash
# lib/runtime.sh: find the container runtime and describe it. Source-only.

# rz_runtime_detect: podman first, then docker. RZ_RUNTIME forces a choice.
rz_runtime_detect() {
    if [[ -n "${RZ_RUNTIME:-}" ]]; then
        printf '%s\n' "${RZ_RUNTIME}"
    elif command -v podman >/dev/null 2>&1; then
        echo podman
    elif command -v docker >/dev/null 2>&1; then
        echo docker
    else
        echo none
    fi
}

# rz_runtime_rootless <runtime>: 0 when containers do not run as host root.
rz_runtime_rootless() {
    case "$1" in
        podman) [[ "$(podman info --format '{{.Host.Security.Rootless}}' 2>/dev/null)" == true ]] ;;
        # No "| grep -q": under pipefail, grep exiting early makes docker die of SIGPIPE.
        docker) [[ "$(docker info --format '{{.SecurityOptions}}' 2>/dev/null)" == *rootless* ]] ;;
        *)      return 1 ;;
    esac
}

# rz_runtime_install_hint [os_release]: one command to install podman.
rz_runtime_install_hint() {
    local osr="${1:-/etc/os-release}" ids=""
    # shellcheck source=/dev/null
    [[ -r "${osr}" ]] && ids="$(. "${osr}" 2>/dev/null; printf '%s %s' "${ID:-}" "${ID_LIKE:-}")"
    case " ${ids} " in
        *" fedora "*|*" rhel "*|*" centos "*) echo "Install podman: sudo dnf install -y podman" ;;
        *" debian "*|*" ubuntu "*)            echo "Install podman: sudo apt install -y podman" ;;
        *" arch "*)                           echo "Install podman: sudo pacman -S podman" ;;
        *" opensuse"*|*" suse "*)             echo "Install podman: sudo zypper install podman" ;;
        *)                                    echo "Install podman: https://podman.io/docs/installation" ;;
    esac
}
