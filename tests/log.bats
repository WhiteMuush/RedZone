setup() { load helper; rz_load; }

@test "rz_fail prints a cause line and a fix line, then returns 1" {
    run rz_fail "box.conf not found" "Add one."
    [ "$status" -eq 1 ]
    [ "${#lines[@]}" -eq 2 ]
    [[ "${lines[0]}" == *"error:"*"box.conf not found" ]]
    [[ "${lines[1]}" == *"fix:"*"Add one." ]]
}

@test "rz_confirm says no when there is no terminal" {
    run rz_confirm "Continue?" < /dev/null
    [ "$status" -eq 1 ]
}
