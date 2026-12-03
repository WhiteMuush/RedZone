setup() {
    load helper
    BIN="${BATS_TEST_TMPDIR}/bin"
    # Never touch the real rc files: a fake home, bash by default.
    H="${BATS_TEST_TMPDIR}/home"
    mkdir -p "${H}"
    SH=/bin/bash
    TPATH="${BIN}:/usr/local/bin:/usr/bin:/bin"
}

install() { run env -u ZDOTDIR HOME="${H}" SHELL="${SH}" RZ_BIN_DIR="${BIN}" XDG_DATA_HOME="${BATS_TEST_TMPDIR}/data" PATH="${TPATH}" "${RZ_ROOT}/scripts/install.sh" "$@"; }

# block_count <rc>: how many redzone blocks the file holds.
block_count() { grep -c '^# >>> redzone >>>$' "$1" || true; }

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
    [ "$output" = "redzone $(rz_version)" ]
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
    SH=/usr/bin/fish TPATH=/usr/bin:/bin install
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

@test "the link of an older release is replaced" {
    mkdir -p "${BIN}" "${BATS_TEST_TMPDIR}/data/redzone/app/0.0.1"
    ln -s "${BATS_TEST_TMPDIR}/data/redzone/app/0.0.1/redzone" "${BIN}/redzone"
    install
    [ "$status" -eq 0 ]
    [ "$(readlink -f "${BIN}/redzone")" = "$(readlink -f "${RZ_ROOT}/redzone")" ]
}

@test "a link to another clone is not a release and is kept" {
    mkdir -p "${BIN}"
    ln -s /somewhere/else/redzone "${BIN}/redzone"
    install
    [ "$status" -eq 1 ]
    [ "$(readlink "${BIN}/redzone")" = /somewhere/else/redzone ]
}

@test "zsh: the rc block adds the completion, and the PATH only when missing" {
    SH=/usr/bin/zsh install
    [ "$status" -eq 0 ]
    [ "$(block_count "${H}/.zshrc")" -eq 1 ]
    grep -q 'eval "$(redzone completion zsh)"' "${H}/.zshrc"
    not grep -q 'export PATH' "${H}/.zshrc"
    rm -f "${H}/.zshrc" "${BIN}/redzone"
    SH=/usr/bin/zsh TPATH=/usr/bin:/bin install
    grep -q "export PATH=\"${BIN}:\$PATH\"" "${H}/.zshrc"
}

@test "zsh: ZDOTDIR is honored" {
    run env ZDOTDIR="${H}/zdot" HOME="${H}" SHELL=/bin/zsh RZ_BIN_DIR="${BIN}" XDG_DATA_HOME="${BATS_TEST_TMPDIR}/data" PATH="${TPATH}" "${RZ_ROOT}/scripts/install.sh"
    [ "$status" -eq 0 ]
    [ "$(block_count "${H}/zdot/.zshrc")" -eq 1 ]
    [ ! -e "${H}/.zshrc" ]
}

@test "bash: the block goes to .bashrc with the bash completion" {
    install
    grep -q 'eval "$(redzone completion bash)"' "${H}/.bashrc"
}

@test "installing again keeps one block and the user's own lines" {
    printf 'alias ll="ls -l"\n' > "${H}/.bashrc"
    install
    install
    [ "$(block_count "${H}/.bashrc")" -eq 1 ]
    grep -q '^alias ll="ls -l"$' "${H}/.bashrc"
}

@test "RZ_NO_RC=1 leaves the rc file alone" {
    RZ_NO_RC=1 install
    [ "$status" -eq 0 ]
    [ ! -e "${H}/.bashrc" ]
}

@test "another shell keeps the warning and no rc file is written" {
    SH=/usr/bin/fish TPATH=/usr/bin:/bin install
    [[ "$output" == *"not on your PATH"* ]]
    [ -z "$(ls -A "${H}")" ]
}

@test "uninstall removes the block and keeps the rest" {
    printf 'alias ll="ls -l"\n' > "${H}/.bashrc"
    install
    install --uninstall
    [ "$status" -eq 0 ]
    [ "$(block_count "${H}/.bashrc")" -eq 0 ]
    grep -q '^alias ll="ls -l"$' "${H}/.bashrc"
}

@test "a symlinked rc file stays a symlink" {
    printf '# dotfiles\n' > "${H}/real-bashrc"
    ln -s "${H}/real-bashrc" "${H}/.bashrc"
    install
    [ -L "${H}/.bashrc" ]
    [ "$(block_count "${H}/real-bashrc")" -eq 1 ]
}
