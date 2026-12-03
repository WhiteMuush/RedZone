setup() {
    load helper
    H="${BATS_TEST_TMPDIR}/home"
    export HOME="${H}" XDG_DATA_HOME="${H}/.local/share" XDG_CONFIG_HOME="${H}/.config"
    unset RZ_NO_UPDATE_CHECK
    V="$(rz_version)"
    APP="${XDG_DATA_HOME}/redzone/app"
    # An installed release: redzone runs from app/<version>, like after curl | bash.
    mkdir -p "${APP}/${V}"
    cp -r "${RZ_ROOT}/redzone" "${RZ_ROOT}/lib" "${RZ_ROOT}/scripts" "${APP}/${V}/"
    RZ="${APP}/${V}/redzone"
    fake_curl
}

# fake_curl: answers from $FAKE/latest (absent = offline), logs every call in $FAKE/curl.log.
# The installer it serves records its run and creates app/<latest>, or fails when $FAKE/broken exists.
fake_curl() {
    FAKE="${BATS_TEST_TMPDIR}/fake"
    mkdir -p "${FAKE}/bin"
    : > "${FAKE}/curl.log"
    cat > "${FAKE}/bin/curl" <<'SH'
#!/usr/bin/env bash
d="$(dirname "$0")/.."
printf '%s\n' "$*" >> "$d/curl.log"
[[ -f "$d/latest" ]] || exit 7
latest="$(cat "$d/latest")"
if [[ "$*" == *redirect_url* ]]; then
    printf 'https://github.com/WhiteMuush/RedZone/releases/tag/v%s' "${latest}"
    exit 0
fi
out=""
while (( $# )); do [[ "$1" == -o ]] && { out="$2"; shift; }; shift; done
cat > "${out}" <<INST
#!/usr/bin/env bash
echo ran >> "$d/installer.log"
[[ ! -e "$d/broken" ]] || exit 1
mkdir -p "\${XDG_DATA_HOME}/redzone/app/${latest}"
INST
SH
    chmod +x "${FAKE}/bin/curl"
    export PATH="${FAKE}/bin:${PATH}"
}

latest() { printf '%s\n' "$1" > "${FAKE}/latest"; }

@test "version says when a newer release exists" {
    latest 99.0.0
    run "${RZ}" version
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "redzone ${V}" ]
    [[ "$output" == *"99.0.0"*"redzone update"* ]]
}

@test "version prints only the version when it is the latest" {
    latest "${V}"
    run "${RZ}" version
    [ "$output" = "redzone ${V}" ]
}

@test "version is silent offline" {
    run "${RZ}" version
    [ "$status" -eq 0 ]
    [ "$output" = "redzone ${V}" ]
}

@test "the version check has a short timeout" {
    latest "${V}"
    run "${RZ}" version
    grep -q -- '--max-time' "${FAKE}/curl.log"
}

@test "RZ_NO_UPDATE_CHECK=1 skips the check" {
    latest 99.0.0
    RZ_NO_UPDATE_CHECK=1 run "${RZ}" version
    [ "$output" = "redzone ${V}" ]
    [ ! -s "${FAKE}/curl.log" ]
}

@test "update runs the newer release installer and drops the old release" {
    latest 99.0.0
    run "${RZ}" update
    [ "$status" -eq 0 ]
    [ -s "${FAKE}/installer.log" ]
    grep -q '/download/v99.0.0/install.sh' "${FAKE}/curl.log"
    [ -d "${APP}/99.0.0" ]
    [ ! -e "${APP}/${V}" ]
}

@test "update does nothing when already up to date" {
    latest "${V}"
    run "${RZ}" update
    [ "$status" -eq 0 ]
    [[ "$output" == *"up to date"* ]]
    [ ! -e "${FAKE}/installer.log" ]
}

@test "update fails with a fix line offline" {
    run "${RZ}" update
    [ "$status" -eq 1 ]
    [[ "$output" == *"fix:"* ]]
    [ -d "${APP}/${V}" ]
}

@test "a failed install keeps the current release" {
    latest 99.0.0
    touch "${FAKE}/broken"
    run "${RZ}" update
    [ "$status" -eq 1 ]
    [ -d "${APP}/${V}" ]
}

@test "update from a git clone points to git pull" {
    latest 99.0.0
    run "${RZ_ROOT}/redzone" update
    [ "$status" -eq 1 ]
    [[ "$output" == *"git"*"pull"* ]]
    [ ! -s "${FAKE}/curl.log" ]
}

@test "update refuses an argument" {
    run "${RZ}" update now
    [ "$status" -eq 1 ]
    [[ "$output" == *"Usage: redzone update"* ]]
}

@test "update is listed in the usage, the completion and the reserved names" {
    run "${RZ}" help
    [[ "$output" == *"redzone update"* ]]
    run "${RZ}" _complete
    has_arg update
    rz_load
    [[ " ${RZ_RESERVED_NAMES[*]} " == *" update "* ]]
}
