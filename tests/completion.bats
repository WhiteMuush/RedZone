setup() {
    load helper
    export XDG_CONFIG_HOME="${BATS_TEST_TMPDIR}/config"
}

rz() { run "${RZ_ROOT}/redzone" "$@"; }

@test "completion zsh prints a zsh completion bound to redzone" {
    rz completion zsh
    [ "$status" -eq 0 ]
    [[ "$output" == *"compdef _redzone redzone"* ]]
}

@test "completion bash prints a valid bash completion bound to redzone" {
    rz completion bash
    [ "$status" -eq 0 ]
    [[ "$output" == *"complete -F _redzone redzone"* ]]
    bash -n <<< "$output"
}

@test "completion with an unknown shell fails with a fix line" {
    rz completion fish
    [ "$status" -eq 1 ]
    [[ "$output" == *"fix:"* ]]
}

@test "_complete lists the commands and the registered toolkits" {
    mkdir -p "${XDG_CONFIG_HOME}/redzone"
    printf 'nuke=/opt/Nuke\nghostline=/opt/Ghostline\n' > "${XDG_CONFIG_HOME}/redzone/toolkits"
    rz _complete
    [ "$status" -eq 0 ]
    for w in run ps list df version help completion nuke ghostline; do has_arg "$w"; done
}

@test "_complete names lists only the toolkits" {
    mkdir -p "${XDG_CONFIG_HOME}/redzone"
    printf 'nuke=/opt/Nuke\n' > "${XDG_CONFIG_HOME}/redzone/toolkits"
    rz _complete names
    [ "$output" = nuke ]
}

@test "completion is a reserved call name" {
    load helper
    rz_load
    [[ " ${RZ_RESERVED_NAMES[*]} " == *" completion "* ]]
}
