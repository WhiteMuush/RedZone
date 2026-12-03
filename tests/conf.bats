setup() {
    load helper
    rz_load
    CONF="${BATS_TEST_TMPDIR}/box.conf"
}

conf() { printf '%s\n' "$@" > "${CONF}"; }

@test "a full box.conf is loaded" {
    conf "# Nuke" "name=nuke" "entry=nuke.sh" "packages=iproute2 stress-ng" \
         "binaries=kubectl helm" "caps=NET_RAW NET_ADMIN" "network=host" "mounts=kube" \
         "host_modules=ip_tables sch_netem" "memory=4g" "cpus=1.5" "pids=2048" ""
    rz_conf_load "${CONF}"
    [ "${RZ_NAME}" = nuke ]
    [ "${RZ_ENTRY}" = nuke.sh ]
    [ "${RZ_PACKAGES}" = "iproute2 stress-ng" ]
    [ "${RZ_BINARIES}" = "kubectl helm" ]
    [ "${RZ_CAPS}" = "NET_RAW NET_ADMIN" ]
    [ "${RZ_NETWORK}" = host ]
    [ "${RZ_MOUNTS}" = kube ]
    [ "${RZ_HOST_MODULES}" = "ip_tables sch_netem" ]
    [ "${RZ_MEMORY}" = 4g ]
    [ "${RZ_CPUS}" = 1.5 ]
    [ "${RZ_PIDS}" = 2048 ]
}

@test "defaults apply when only name and entry are given" {
    conf "name=demo" "entry=run.sh"
    rz_conf_load "${CONF}"
    [ "${RZ_NETWORK}" = private ]
    [ "${RZ_CAPS}" = "" ]
    [ "${RZ_MEMORY}" = 2g ]
    [ "${RZ_CPUS}" = 2 ]
    [ "${RZ_PIDS}" = 1024 ]
}

@test "a missing file fails with a fix line" {
    run rz_conf_load "${BATS_TEST_TMPDIR}/nope.conf"
    [ "$status" -eq 1 ]
    [[ "$output" == *"fix:"* ]]
}

@test "name and entry are required" {
    conf "entry=run.sh"
    run rz_conf_load "${CONF}"
    [ "$status" -eq 1 ]
    [[ "$output" == *"'name' is missing"* ]]
}

@test "dangerous or unknown values are refused" {
    local bad
    for bad in "caps=SYS_ADMIN" "network=bridge" "mounts=home" "entry=../escape.sh" \
               "entry=/abs.sh" "name=Bad_Name" "binaries=netcat" "memory=lots" \
               "packages=nmap;rm" "colour=red" "just text" "cpus=0.0" "cpus=0"; do
        conf "name=demo" "entry=run.sh" "${bad}"
        run rz_conf_load "${CONF}"
        [ "$status" -eq 1 ] || { echo "accepted: ${bad}"; return 1; }
    done
}

@test "glob patterns in caps and binaries are not expanded" {
    local bad
    cd "${BATS_TEST_TMPDIR}"
    touch NET_RAW kubectl
    for bad in "caps=NET_RA?" "caps=*" "binaries=kubect?" "binaries=*"; do
        conf "name=demo" "entry=run.sh" "${bad}"
        run rz_conf_load "${CONF}"
        [ "$status" -eq 1 ] || { echo "accepted: ${bad}"; return 1; }
    done
}

@test "call_name defaults to name" {
    conf "name=nuke" "entry=nuke.sh"
    rz_conf_load "${CONF}"
    [ "${RZ_CALL_NAME}" = nuke ]
}

@test "call_name can differ from name" {
    conf "name=nuke" "entry=nuke.sh" "call_name=nk"
    rz_conf_load "${CONF}"
    [ "${RZ_CALL_NAME}" = nk ]
}

@test "call_name follows the name rules" {
    conf "name=nuke" "entry=nuke.sh" "call_name=Nuke Box"
    run rz_conf_load "${CONF}"
    [ "$status" -eq 1 ]
    [[ "$output" == *"invalid value for 'call_name'"* ]]
}

@test "call_name cannot shadow a redzone command" {
    local c
    for c in run version help; do
        conf "name=nuke" "entry=nuke.sh" "call_name=${c}"
        run rz_conf_load "${CONF}"
        [ "$status" -eq 1 ]
        [[ "$output" == *"reserved"* ]]
    done
}

@test "pipx accepts pinned versions and git refs" {
    conf "name=demo" "entry=run.sh" \
         "pipx=netexec==1.4.0 bloodhound==1.8.0 git+https://github.com/cddmp/enum4linux-ng@v1.3.4"
    rz_conf_load "${CONF}"
    [ "${RZ_PIPX}" = "netexec==1.4.0 bloodhound==1.8.0 git+https://github.com/cddmp/enum4linux-ng@v1.3.4" ]
}

@test "pipx refuses unpinned or unsafe specs" {
    local bad
    cd "${BATS_TEST_TMPDIR}"
    touch netexec==1.0
    for bad in "pipx=netexec" "pipx=netexec>=1.0" "pipx=netexec==" "pipx=git+https://github.com/a/b" \
               "pipx=git+http://github.com/a/b@v1" "pipx=netexec==1.0;id" "pipx=netexec==1.0\$(id)" \
               "pipx=netexec==1.0'" "pipx=netexec==?.0" "pipx=*" "pipx=git+https://x/a/../b@v1"; do
        conf "name=demo" "entry=run.sh" "${bad}"
        run rz_conf_load "${CONF}"
        [ "$status" -eq 1 ] || { echo "accepted: ${bad}"; return 1; }
    done
}
