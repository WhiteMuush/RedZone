#!/usr/bin/env bash
# lib/runargs.sh: the hardened runtime arguments for one toolkit run. Source-only.
# Every rule here maps to spec section 7. Never add --privileged.

# rz_run_args <runtime> <rootless:0|1> <image> <toolkit_dir> <data_dir> <tty:0|1>
# Captured by the caller: prints one argument per line on stdout.
rz_run_args() {
    local rt="$1" rootless="$2" image="$3" tk="$4" data="$5" tty="$6" cap capset="-all" switch=0
    local -a cmd=(bash "/opt/toolkit/${RZ_ENTRY}")
    local -a a=(run --rm -i)
    if (( tty )); then
        a+=(-t)
    fi
    a+=(--name "redzone-${RZ_NAME}-$$"
        --cap-drop=ALL
        --security-opt=no-new-privileges
        --read-only
        --tmpfs "/tmp:rw,nosuid,nodev,size=512m"
        --memory "${RZ_MEMORY}" --cpus "${RZ_CPUS}" --pids-limit "${RZ_PIDS}"
        -e HOME=/tmp -e LANG=C.UTF-8 -e REDZONE=1 -e REDZONE_DATA=/data
        -v "${tk}:/opt/toolkit:ro,z"
        -v "${data}:/data:rw,z"
        -w /data)
    # Docker never puts --cap-add caps in the ambient set, so a non-root user
    # gets none: start as root and let setpriv switch user with ambient caps.
    [[ "${rt}" != podman && -n "${RZ_CAPS// /}" ]] && switch=1
    if [[ "${rt}" == podman && "${rootless}" == 1 ]]; then
        a+=("--userns=keep-id:uid=1000,gid=1000" --user 1000:1000)
    elif (( switch )); then
        a+=(--user 0:0 --cap-add SETUID --cap-add SETGID --cap-add SETPCAP)
    else
        a+=(--user "$(id -u):$(id -g)")
    fi
    for cap in ${RZ_CAPS}; do
        a+=(--cap-add "${cap}")
        capset+=",+${cap,,}"
    done
    if (( switch )); then
        cmd=(setpriv "--reuid=$(id -u)" "--regid=$(id -g)" --clear-groups
             "--inh-caps=${capset}" "--ambient-caps=${capset}" "--bounding-set=${capset}"
             -- "${cmd[@]}")
    fi
    if [[ "${RZ_NETWORK}" == host ]]; then
        a+=(--network host)
    else
        a+=(--hostname "redzone-${RZ_NAME}")
    fi
    if [[ " ${RZ_MOUNTS} " == *" kube "* ]]; then
        a+=(-v "${HOME}/.kube:/run/redzone/kube:ro,z" -e KUBECONFIG=/run/redzone/kube/config)
    fi
    a+=("${image}" "${cmd[@]}")
    printf '%s\n' "${a[@]}"
}
