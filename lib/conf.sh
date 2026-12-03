#!/usr/bin/env bash
# lib/conf.sh: parse and validate a toolkit box.conf. Source-only.
# The RZ_* globals set here are read by the other libraries.
# shellcheck disable=SC2034

# Capabilities a toolkit may request. Anything else is refused.
RZ_CAPS_ALLOWED=(NET_RAW NET_ADMIN NET_BIND_SERVICE)

# redzone commands: a call_name equal to one of them could never be reached.
RZ_RESERVED_NAMES=(run version help ps list df clean remove uninstall update base completion)

_rz_conf_reset() {
    RZ_NAME="" RZ_CALL_NAME="" RZ_ENTRY="" RZ_PACKAGES="" RZ_BINARIES="" RZ_PIPX="" RZ_CAPS=""
    RZ_NETWORK="private" RZ_MOUNTS="" RZ_HOST_MODULES=""
    RZ_MEMORY="2g" RZ_CPUS="2" RZ_PIDS="1024"
}

# _rz_conf_bad <line_no> <key> <expected>
_rz_conf_bad() {
    rz_fail "box.conf line $1: invalid value for '$2'" "Expected $3."
}

# Lists are split with read -a: an unquoted "for x in $1" would expand globs
# against the current directory and validate a value that is not the one stored.
_rz_conf_caps_ok() {
    local cap
    local -a list
    read -ra list <<< "$1"
    for cap in "${list[@]}"; do
        [[ " ${RZ_CAPS_ALLOWED[*]} " == *" ${cap} "* ]] || return 1
    done
}

_rz_conf_binaries_ok() {
    local b
    local -a list
    read -ra list <<< "$1"
    for b in "${list[@]}"; do
        rz_binary_known "${b}" || return 1
    done
}

# Pinned only: name==version from PyPI, or a git URL at a tag or commit.
# The charset also keeps the spec safe inside the generated RUN line.
_rz_conf_pipx_ok() {
    local s
    local -a list
    local pypi='^[A-Za-z0-9][A-Za-z0-9._-]*==[A-Za-z0-9][A-Za-z0-9.+-]*$'
    local git='^git\+https://[A-Za-z0-9.-]+(/[A-Za-z0-9_.-]+)+@[A-Za-z0-9][A-Za-z0-9._/-]*$'
    read -ra list <<< "$1"
    for s in "${list[@]}"; do
        [[ "${s}" != *..* ]] || return 1
        [[ "${s}" =~ ${pypi} || "${s}" =~ ${git} ]] || return 1
    done
}

# rz_conf_load <file>: fill the RZ_* globals from a box.conf.
rz_conf_load() {
    local file="$1" line key val n=0
    local words='^[a-z0-9][a-z0-9+.-]*( +[a-z0-9][a-z0-9+.-]*)*$'
    [[ -r "${file}" ]] || { rz_fail "box.conf not found: ${file}" "Add a box.conf at the toolkit root."; return 1; }
    _rz_conf_reset
    while IFS= read -r line || [[ -n "${line}" ]]; do
        n=$(( n + 1 ))
        line="${line%%#*}"
        line="${line%"${line##*[![:space:]]}"}"
        [[ -z "${line}" ]] && continue
        if [[ ! "${line}" =~ ^([a-z_]+)=(.*)$ ]]; then
            rz_fail "box.conf line ${n}: expected key=value" "Write one setting per line, for example: name=nuke"
            return 1
        fi
        key="${BASH_REMATCH[1]}"
        val="${BASH_REMATCH[2]}"
        case "${key}" in
            name)
                [[ "${val}" =~ ^[a-z0-9][a-z0-9-]{0,31}$ ]] || { _rz_conf_bad "${n}" name "lowercase letters, digits and dashes"; return 1; }
                RZ_NAME="${val}" ;;
            call_name)
                [[ "${val}" =~ ^[a-z0-9][a-z0-9-]{0,31}$ ]] || { _rz_conf_bad "${n}" call_name "lowercase letters, digits and dashes"; return 1; }
                RZ_CALL_NAME="${val}" ;;
            entry)
                [[ "${val}" =~ ^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$ && "${val}" != *..* ]] || { _rz_conf_bad "${n}" entry "a relative path inside the toolkit, like nuke.sh"; return 1; }
                RZ_ENTRY="${val}" ;;
            packages)
                [[ -z "${val}" || "${val}" =~ ${words} ]] || { _rz_conf_bad "${n}" packages "Debian package names separated by spaces"; return 1; }
                RZ_PACKAGES="${val}" ;;
            binaries)
                [[ -z "${val}" ]] || _rz_conf_binaries_ok "${val}" || { _rz_conf_bad "${n}" binaries "tools listed in lib/binaries.sh"; return 1; }
                RZ_BINARIES="${val}" ;;
            pipx)
                [[ -z "${val}" ]] || _rz_conf_pipx_ok "${val}" || { _rz_conf_bad "${n}" pipx "pinned Python tools, like netexec==1.4.0 or git+https://host/repo@tag"; return 1; }
                RZ_PIPX="${val}" ;;
            caps)
                _rz_conf_caps_ok "${val}" || { _rz_conf_bad "${n}" caps "only ${RZ_CAPS_ALLOWED[*]}"; return 1; }
                RZ_CAPS="${val}" ;;
            network)
                [[ "${val}" == private || "${val}" == host ]] || { _rz_conf_bad "${n}" network "private or host"; return 1; }
                RZ_NETWORK="${val}" ;;
            mounts)
                [[ -z "${val}" || "${val}" == kube ]] || { _rz_conf_bad "${n}" mounts "empty or kube"; return 1; }
                RZ_MOUNTS="${val}" ;;
            host_modules)
                [[ -z "${val}" || "${val}" =~ ^[a-z0-9_]+( +[a-z0-9_]+)*$ ]] || { _rz_conf_bad "${n}" host_modules "kernel module names separated by spaces"; return 1; }
                RZ_HOST_MODULES="${val}" ;;
            memory)
                [[ "${val}" =~ ^[1-9][0-9]*[mg]$ ]] || { _rz_conf_bad "${n}" memory "a size like 512m or 2g"; return 1; }
                RZ_MEMORY="${val}" ;;
            cpus)
                # Zero means "no limit" for docker, so every all-zero value is refused.
                [[ "${val}" =~ ^([1-9][0-9]*|0)(\.[0-9]+)?$ && ! "${val}" =~ ^0(\.0+)?$ ]] || { _rz_conf_bad "${n}" cpus "a number like 1 or 1.5"; return 1; }
                RZ_CPUS="${val}" ;;
            pids)
                [[ "${val}" =~ ^[1-9][0-9]*$ ]] || { _rz_conf_bad "${n}" pids "a whole number like 1024"; return 1; }
                RZ_PIDS="${val}" ;;
            *)
                rz_fail "box.conf line ${n}: unknown key '${key}'" "Allowed keys: name call_name entry packages binaries pipx caps network mounts host_modules memory cpus pids"
                return 1 ;;
        esac
    done < "${file}"
    [[ -n "${RZ_NAME}" ]]  || { rz_fail "box.conf: 'name' is missing" "Add a line like: name=nuke"; return 1; }
    [[ -n "${RZ_ENTRY}" ]] || { rz_fail "box.conf: 'entry' is missing" "Add a line like: entry=nuke.sh"; return 1; }
    RZ_CALL_NAME="${RZ_CALL_NAME:-${RZ_NAME}}"
    if [[ " ${RZ_RESERVED_NAMES[*]} " == *" ${RZ_CALL_NAME} "* ]]; then
        rz_fail "box.conf: '${RZ_CALL_NAME}' is reserved by redzone" "Set another call_name, for example: call_name=${RZ_NAME}-tk"
        return 1
    fi
}
