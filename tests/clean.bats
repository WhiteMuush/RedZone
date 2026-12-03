setup() {
    load helper
    rz_load
    export XDG_CONFIG_HOME="${BATS_TEST_TMPDIR}/config"
    export XDG_DATA_HOME="${BATS_TEST_TMPDIR}/data"
    rz_fake_runtime
    export RZ_BASE_IMAGE=localhost/redzone-base:dev
    mk_toolkit nuke
    mk_toolkit kraken
    NUKE="$(current_tag nuke)"
    KRAKEN="$(current_tag kraken)"
    printf 'localhost/redzone-base:dev sha256:base 1000\n%s n1 1500\n%s k1 1100\nlocalhost/redzone-nuke:old n0 1400\nsha256:dang dang 900\n' \
        "${NUKE}" "${KRAKEN}" > "${FAKE}/inspect"
    printf 'localhost/redzone-base:dev\n%s\n%s\nlocalhost/redzone-nuke:old\ndocker.io/library/debian:trixie\n' \
        "${NUKE}" "${KRAKEN}" > "${FAKE}/images"
}

removed() { grep -qxF -- "$1" "${FAKE}/rmi.log"; }

@test "the base image carries the RedZone label" {
    grep -qx 'LABEL org.whitemuush.redzone=1' "${RZ_ROOT}/image/Containerfile"
}

@test "the usage lists clean and remove" {
    run "${RZ_ROOT}/redzone" help
    [[ "$output" == *"redzone clean"* ]]
    [[ "$output" == *"redzone remove"* ]]
}

@test "clean removes old images and labelled leftovers, keeps base and current" {
    echo sha256:dang > "${FAKE}/dangling"
    run rz_cmd_clean --yes
    [ "$status" -eq 0 ]
    removed localhost/redzone-nuke:old
    removed sha256:dang
    not removed "${NUKE}"
    not removed "${KRAKEN}"
    not removed localhost/redzone-base:dev
    not removed docker.io/library/debian:trixie
}

@test "clean lists what goes and its total size first" {
    run rz_cmd_clean --yes
    [[ "$output" == *"localhost/redzone-nuke:old"* ]]
    [[ "$output" == *"1.4 KB"* ]]
}

@test "clean says so when there is nothing to clean" {
    printf 'localhost/redzone-base:dev\n%s\n%s\n' "${NUKE}" "${KRAKEN}" > "${FAKE}/images"
    run rz_cmd_clean --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"Nothing to clean"* ]]
    [ ! -s "${FAKE}/rmi.log" ]
}

@test "clean --all removes every RedZone image, the base last" {
    run rz_cmd_clean --all --yes
    [ "$status" -eq 0 ]
    removed "${NUKE}"
    removed "${KRAKEN}"
    [ "$(tail -1 "${FAKE}/rmi.log")" = localhost/redzone-base:dev ]
    not removed docker.io/library/debian:trixie
}

@test "without a terminal, clean needs --yes and removes nothing" {
    run rz_cmd_clean < /dev/null
    [ "$status" -eq 1 ]
    [[ "$output" == *"--yes"* ]]
    [ ! -s "${FAKE}/rmi.log" ]
}

@test "an image still in use is reported and the others still go" {
    printf 'localhost/redzone-nuke:old\n' > "${FAKE}/busy"
    echo sha256:dang > "${FAKE}/dangling"
    run rz_cmd_clean --yes
    [ "$status" -eq 1 ]
    [[ "$output" == *"localhost/redzone-nuke:old"*"in use"* ]]
    removed sha256:dang
}

@test "clean refuses an unknown option" {
    run rz_cmd_clean --bogus
    [ "$status" -eq 1 ]
    [[ "$output" == *"fix:"* ]]
}

@test "remove forgets the toolkit and removes its images only, data kept" {
    mkdir -p "${XDG_DATA_HOME}/redzone/nuke"
    run rz_cmd_remove nuke --yes
    [ "$status" -eq 0 ]
    removed "${NUKE}"
    removed localhost/redzone-nuke:old
    not removed "${KRAKEN}"
    not rz_registry_get nuke
    rz_registry_get kraken
    [ -d "${XDG_DATA_HOME}/redzone/nuke" ]
}

@test "remove --data also deletes the data folder" {
    mkdir -p "${XDG_DATA_HOME}/redzone/nuke"
    touch "${XDG_DATA_HOME}/redzone/nuke/loot"
    run rz_cmd_remove nuke --data --yes
    [ "$status" -eq 0 ]
    [ ! -e "${XDG_DATA_HOME}/redzone/nuke" ]
    [ -d "${XDG_DATA_HOME}/redzone" ]
}

@test "remove of an unknown toolkit fails with a fix line" {
    run rz_cmd_remove ghost --yes
    [ "$status" -eq 1 ]
    [[ "$output" == *"fix:"* ]]
}

@test "without a terminal, remove needs --yes and changes nothing" {
    run rz_cmd_remove nuke < /dev/null
    [ "$status" -eq 1 ]
    [[ "$output" == *"--yes"* ]]
    rz_registry_get nuke
    [ ! -s "${FAKE}/rmi.log" ]
}

@test "remove of a moved toolkit uses its call name" {
    rm -rf "${BATS_TEST_TMPDIR}/tk-nuke"
    run rz_cmd_remove nuke --yes
    [ "$status" -eq 0 ]
    removed "${NUKE}"
    not rz_registry_get nuke
}
