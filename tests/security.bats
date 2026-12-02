setup() { load helper; }

@test "a RedZone box enforces every hardening rule" {
    rz_it
    run "${RZ_ROOT}/redzone" run "${RZ_ROOT}/tests/fixtures/sec-toolkit"
    echo "${output}"
    [ "$status" -eq 0 ]
    [[ "$output" != *FAIL* ]]
    [[ "$output" == *"PASS UTF-8 width"* ]]
}
