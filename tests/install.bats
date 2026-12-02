setup() {
    load helper
    BIN="${BATS_TEST_TMPDIR}/bin"
}

install() { run env RZ_BIN_DIR="${BIN}" PATH="${BIN}:/usr/bin:/bin" "${RZ_ROOT}/scripts/install.sh" "$@"; }

@test "install links redzone into the bin folder" {
    install
    [ "$status" -eq 0 ]
    [ -L "${BIN}/redzone" ]
    [ "$(readlink -f "${BIN}/redzone")" = "$(readlink -f "${RZ_ROOT}/redzone")" ]
}

@test "the linked command finds its libraries from any folder" {
    install
    cd "${BATS_TEST_TMPDIR}"
    run "${BIN}/redzone" version
    [ "$status" -eq 0 ]
    [ "$output" = "redzone 0.1.0" ]
}

@test "installing twice changes nothing and succeeds" {
    install
    install
    [ "$status" -eq 0 ]
    [[ "$output" == *"already installed"* ]]
}

@test "a foreign redzone file is never overwritten" {
    mkdir -p "${BIN}"
    echo other > "${BIN}/redzone"
    install
    [ "$status" -eq 1 ]
    [[ "$output" == *"fix:"* ]]
    [ "$(cat "${BIN}/redzone")" = other ]
}

@test "a bin folder off the PATH gets a warning" {
    run env RZ_BIN_DIR="${BIN}" PATH=/usr/bin:/bin "${RZ_ROOT}/scripts/install.sh"
    [ "$status" -eq 0 ]
    [[ "$output" == *"not on your PATH"* ]]
}

@test "uninstall removes our link only" {
    install
    install --uninstall
    [ "$status" -eq 0 ]
    [ ! -e "${BIN}/redzone" ]
    echo other > "${BIN}/redzone"
    install --uninstall
    [ "$status" -eq 1 ]
    [ "$(cat "${BIN}/redzone")" = other ]
}

@test "an unknown option fails with the usage" {
    install --bogus
    [ "$status" -eq 2 ]
    [[ "$output" == *"Usage:"* ]]
}
