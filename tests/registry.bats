setup() {
    load helper
    rz_load
    export XDG_CONFIG_HOME="${BATS_TEST_TMPDIR}/config"
    REG="${XDG_CONFIG_HOME}/redzone/toolkits"
}

@test "an unknown name is not found" {
    run rz_registry_get nuke
    [ "$status" -eq 1 ]
    [ -z "$output" ]
}

@test "a registered name gives its folder back" {
    rz_registry_set nuke /opt/Nuke
    run rz_registry_get nuke
    [ "$status" -eq 0 ]
    [ "$output" = /opt/Nuke ]
}

@test "registering again replaces the folder and keeps the others" {
    rz_registry_set nuke /old/Nuke
    rz_registry_set kraken /opt/Kraken
    rz_registry_set nuke /new/Nuke
    [ "$(rz_registry_get nuke)" = /new/Nuke ]
    [ "$(rz_registry_get kraken)" = /opt/Kraken ]
    [ "$(grep -c '^nuke=' "${REG}")" -eq 1 ]
}

@test "a name is matched whole, never as a prefix" {
    rz_registry_set nuke-lab /opt/Lab
    run rz_registry_get nuke
    [ "$status" -eq 1 ]
}

@test "the registry is private to the user" {
    rz_registry_set nuke /opt/Nuke
    [ "$(stat -c %a "${REG}")" = 600 ]
}

@test "deleting a name keeps the others" {
    rz_registry_set nuke /opt/Nuke
    rz_registry_set kraken /opt/Kraken
    rz_registry_del nuke
    not rz_registry_get nuke
    [ "$(rz_registry_get kraken)" = /opt/Kraken ]
}
