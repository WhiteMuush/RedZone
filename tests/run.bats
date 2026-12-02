setup() {
    load helper
    STUB="${BATS_TEST_TMPDIR}/bin"
    LOG="${BATS_TEST_TMPDIR}/podman.log"
    TK="${BATS_TEST_TMPDIR}/toolkit"
    mkdir -p "${STUB}" "${TK}" "${BATS_TEST_TMPDIR}/sys/ip_tables" "${BATS_TEST_TMPDIR}/home/.kube"
    cat > "${STUB}/podman" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${STUB_LOG}"
case "$1" in
    info)  echo true ;;
    image) if [[ "$*" == *localhost/redzone-demo* && -n "${STUB_NO_LAYER:-}" ]]; then exit 1; fi
           echo sha256:stub ;;
esac
exit 0
EOF
    chmod +x "${STUB}/podman"
    printf 'name=demo\nentry=run.sh\ncaps=NET_RAW\nhost_modules=ip_tables\n' > "${TK}/box.conf"
    printf '#!/usr/bin/env bash\necho hi\n' > "${TK}/run.sh"
}

# rz <args...>: the redzone CLI with stubbed runtime and private folders.
rz() {
    run env PATH="${STUB}:/usr/bin:/bin" RZ_RUNTIME=podman STUB_LOG="${LOG}" \
        HOME="${BATS_TEST_TMPDIR}/home" XDG_DATA_HOME="${BATS_TEST_TMPDIR}/data" \
        XDG_CONFIG_HOME="${BATS_TEST_TMPDIR}/config" \
        RZ_SYS_MODULE_DIR="${BATS_TEST_TMPDIR}/sys" STUB_NO_LAYER="${STUB_NO_LAYER:-}" \
        "${RZ_ROOT}/redzone" "$@"
}

redzone() { rz run "$@"; }

@test "run starts a hardened box for the toolkit" {
    redzone "${TK}"
    [ "$status" -eq 0 ]
    grep -q -- '^run --rm -i ' "${LOG}"
    grep -q -- '--cap-drop=ALL' "${LOG}"
    grep -q -- '--cap-add NET_RAW' "${LOG}"
    grep -q -- 'localhost/redzone-demo:[0-9a-f]\{12\} bash /opt/toolkit/run.sh$' "${LOG}"
    [ -d "${BATS_TEST_TMPDIR}/data/redzone/demo" ]
}

@test "the layer is built only when it is missing" {
    redzone "${TK}"
    not grep -q '^build ' "${LOG}"
    STUB_NO_LAYER=1 redzone "${TK}"
    grep -q '^build -q -t localhost/redzone-demo:' "${LOG}"
}

@test "a missing toolkit folder fails with a fix" {
    redzone "${BATS_TEST_TMPDIR}/nope"
    [ "$status" -eq 1 ]
    [[ "$output" == *"toolkit folder not found"* ]]
}

@test "a missing entry script fails with a fix" {
    rm "${TK}/run.sh"
    redzone "${TK}"
    [ "$status" -eq 1 ]
    [[ "$output" == *"entry script not found: run.sh"* ]]
}

@test "missing kernel modules stop a non-interactive run" {
    printf 'host_modules=ip_tables sch_netem\n' >> "${TK}/box.conf"
    sed -i '/^host_modules=ip_tables$/d' "${TK}/box.conf"
    redzone "${TK}"
    [ "$status" -eq 1 ]
    [[ "$output" == *"sudo modprobe -a sch_netem"* ]]
    not grep -q '^run ' "${LOG}"
}

@test "the kube mount needs ~/.kube on the host" {
    printf 'mounts=kube\n' >> "${TK}/box.conf"
    rm -rf "${BATS_TEST_TMPDIR}/home/.kube"
    redzone "${TK}"
    [ "$status" -eq 1 ]
    [[ "$output" == *".kube not found"* ]]
}

@test "a run by path registers the call name" {
    printf 'call_name=dm\n' >> "${TK}/box.conf"
    redzone "${TK}"
    [ "$status" -eq 0 ]
    grep -qx "dm=${TK}" "${BATS_TEST_TMPDIR}/config/redzone/toolkits"
}

@test "a registered toolkit runs by name from any folder" {
    redzone "${TK}"
    : > "${LOG}"
    cd "${BATS_TEST_TMPDIR}/home"
    rz demo
    [ "$status" -eq 0 ]
    grep -q 'bash /opt/toolkit/run.sh$' "${LOG}"
    : > "${LOG}"
    redzone demo
    [ "$status" -eq 0 ]
    grep -q 'bash /opt/toolkit/run.sh$' "${LOG}"
}

@test "an unknown name explains how to register it" {
    cd "${BATS_TEST_TMPDIR}/home"
    rz nuke
    [ "$status" -eq 1 ]
    [[ "$output" == *"unknown command or toolkit: nuke"* ]]
    [[ "$output" == *"redzone run ."* ]]
}

@test "a registered folder that moved explains how to fix it" {
    redzone "${TK}"
    mv "${TK}" "${TK}-moved"
    rz demo
    [ "$status" -eq 1 ]
    [[ "$output" == *"toolkit folder not found"* ]]
    [[ "$output" == *"redzone run ."* ]]
}
