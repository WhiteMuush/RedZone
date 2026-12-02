setup() { load helper; }

@test "redzone version prints the version" {
    run "${RZ_ROOT}/redzone" version
    [ "$status" -eq 0 ]
    [ "$output" = "redzone $(rz_version)" ]
}

@test "redzone help prints the usage" {
    run "${RZ_ROOT}/redzone" help
    [ "$status" -eq 0 ]
    [[ "$output" == *"redzone run <toolkit_dir>"* ]]
}

@test "an unknown command fails with a fix line" {
    run "${RZ_ROOT}/redzone" bogus
    [ "$status" -eq 1 ]
    [[ "$output" == *"fix:"* ]]
}
