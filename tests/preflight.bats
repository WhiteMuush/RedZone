setup() {
    load helper
    rz_load
    SYS="${BATS_TEST_TMPDIR}/sys"
    mkdir -p "${SYS}/ip_tables" "${SYS}/xt_set"
}

@test "loaded modules are not reported" {
    run rz_preflight_missing_modules "${SYS}" ip_tables xt_set
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "missing modules are listed one per line" {
    run rz_preflight_missing_modules "${SYS}" ip_tables sch_netem ip_set
    [ "$status" -eq 1 ]
    [ "${lines[0]}" = sch_netem ]
    [ "${lines[1]}" = ip_set ]
}

@test "no modules requested means nothing missing" {
    run rz_preflight_missing_modules "${SYS}"
    [ "$status" -eq 0 ]
}

@test "the report gives the modprobe and the persistent command" {
    run rz_preflight_report nuke sch_netem ip_set
    [[ "$output" == *"sudo modprobe -a sch_netem ip_set"* ]]
    [[ "$output" == *"printf '%s\n' sch_netem ip_set | sudo tee /etc/modules-load.d/redzone-nuke.conf"* ]]
}
