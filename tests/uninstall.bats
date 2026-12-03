setup() {
    load helper
    rz_load
    # A fake home: never the real rc file, link or data.
    H="${BATS_TEST_TMPDIR}/home"
    mkdir -p "${H}"
    export HOME="${H}" SHELL=/bin/bash
    export XDG_CONFIG_HOME="${H}/.config" XDG_DATA_HOME="${H}/.local/share"
    export RZ_BIN_DIR="${H}/bin" PATH="${H}/bin:${PATH}"
    unset ZDOTDIR
    rz_fake_runtime
    export RZ_BASE_IMAGE=localhost/redzone-base:dev
    printf 'alias ll="ls -l"\n' > "${H}/.bashrc"
    "${RZ_ROOT}/scripts/install.sh" 2>/dev/null
    mk_toolkit nuke
    NUKE="$(current_tag nuke)"
    printf 'localhost/redzone-base:dev sha256:base 1000\n%s n1 1500\n' "${NUKE}" > "${FAKE}/inspect"
    printf 'localhost/redzone-base:dev\n%s\ndocker.io/library/debian:trixie\n' "${NUKE}" > "${FAKE}/images"
    mkdir -p "${XDG_DATA_HOME}/redzone/nuke" "${XDG_DATA_HOME}/redzone/app/0.2.0"
    touch "${XDG_DATA_HOME}/redzone/nuke/loot"
}

removed() { grep -qxF -- "$1" "${FAKE}/rmi.log"; }

uninstall() { run "${RZ_ROOT}/redzone" uninstall "$@"; }

@test "the usage lists uninstall" {
    run "${RZ_ROOT}/redzone" help
    [[ "$output" == *"redzone uninstall"* ]]
}

@test "uninstall removes images, command, rc block, settings and releases, keeps data" {
    uninstall --yes
    [ "$status" -eq 0 ]
    removed "${NUKE}"
    [ "$(tail -1 "${FAKE}/rmi.log")" = localhost/redzone-base:dev ]
    not removed docker.io/library/debian:trixie
    [ ! -e "${H}/bin/redzone" ]
    not grep -q 'redzone' "${H}/.bashrc"
    grep -q '^alias ll="ls -l"$' "${H}/.bashrc"
    [ ! -e "${XDG_CONFIG_HOME}/redzone" ]
    [ ! -e "${XDG_DATA_HOME}/redzone/app" ]
    [ -f "${XDG_DATA_HOME}/redzone/nuke/loot" ]
    [[ "$output" == *"Kept"*"${XDG_DATA_HOME}/redzone"* ]]
}

@test "uninstall --purge also deletes the toolkit data" {
    uninstall --purge --yes
    [ "$status" -eq 0 ]
    [ ! -e "${XDG_DATA_HOME}/redzone" ]
    [ -d "${XDG_DATA_HOME}" ]
}

@test "without a terminal, uninstall needs --yes and changes nothing" {
    run "${RZ_ROOT}/redzone" uninstall < /dev/null
    [ "$status" -eq 1 ]
    [[ "$output" == *"--yes"* ]]
    [ ! -s "${FAKE}/rmi.log" ]
    [ -L "${H}/bin/redzone" ]
    [ -d "${XDG_CONFIG_HOME}/redzone" ]
}

@test "without a runtime, images stay and the rest goes" {
    RZ_RUNTIME=none uninstall --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"images"*"left"* ]]
    [ ! -e "${H}/bin/redzone" ]
    [ ! -e "${XDG_CONFIG_HOME}/redzone" ]
}

@test "an image in use is kept, reported, and the rest still goes" {
    echo "${NUKE}" > "${FAKE}/busy"
    uninstall --yes
    [ "$status" -eq 1 ]
    [[ "$output" == *"${NUKE}"*"in use"* ]]
    [ ! -e "${H}/bin/redzone" ]
    [ ! -e "${XDG_CONFIG_HOME}/redzone" ]
}

@test "uninstall refuses an unknown option" {
    uninstall --bogus
    [ "$status" -eq 1 ]
    [[ "$output" == *"fix:"* ]]
    [ -L "${H}/bin/redzone" ]
}
