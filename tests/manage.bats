setup() {
    load helper
    rz_load
    export XDG_CONFIG_HOME="${BATS_TEST_TMPDIR}/config"
    export XDG_DATA_HOME="${BATS_TEST_TMPDIR}/data"
    FAKE="${BATS_TEST_TMPDIR}/fake"
    mkdir -p "${FAKE}"
    : > "${FAKE}/ps"
    : > "${FAKE}/images"
    : > "${FAKE}/inspect"
    # The fake runtime answers from files: ps, images, and "ref id size" lines for inspect.
    cat > "${FAKE}/rt" <<'EOF'
#!/usr/bin/env bash
d="$(dirname "$0")"
case "$1" in
    ps)     cat "$d/ps" ;;
    images) cat "$d/images" ;;
    image)
        ref="${@: -1}"
        while read -r r id size; do
            if [[ "$r" == "$ref" ]]; then
                if [[ "$*" == *".Id"* ]]; then echo "$id"; else echo "$size"; fi
                exit 0
            fi
        done < "$d/inspect"
        exit 1 ;;
esac
EOF
    chmod +x "${FAKE}/rt"
    export RZ_RUNTIME="${FAKE}/rt"
    export RZ_BASE_IMAGE=localhost/redzone-base:dev
}

# mk_toolkit <name>: a toolkit folder with a minimal box.conf, registered.
mk_toolkit() {
    local d="${BATS_TEST_TMPDIR}/tk-$1"
    mkdir -p "${d}"
    printf 'name=%s\nentry=run.sh\n' "$1" > "${d}/box.conf"
    : > "${d}/run.sh"
    rz_registry_set "$1" "${d}"
}

# current_tag <name>: the tag `redzone run` would build for that toolkit.
current_tag() {
    (
        rz_conf_load "${BATS_TEST_TMPDIR}/tk-$1/box.conf"
        rz_layer_tag sha256:base "$(rz_layer_containerfile "${RZ_BASE_IMAGE}" "$(rz_host_arch)")"
    )
}

@test "management commands are reserved call names" {
    for n in ps list df clean remove uninstall base; do
        [[ " ${RZ_RESERVED_NAMES[*]} " == *" ${n} "* ]]
    done
}

@test "the usage lists ps, list and df" {
    run "${RZ_ROOT}/redzone" help
    [[ "$output" == *"redzone ps"* ]]
    [[ "$output" == *"redzone list"* ]]
    [[ "$output" == *"redzone df"* ]]
}

@test "ps says so when no box runs" {
    run rz_cmd_ps
    [ "$status" -eq 0 ]
    [ "$output" = "No box running." ]
}

@test "ps shows each running box with its image and status" {
    printf 'redzone-nuke-42|localhost/redzone-nuke:abc|Up 3 minutes\n' > "${FAKE}/ps"
    run rz_cmd_ps
    [ "$status" -eq 0 ]
    [[ "${lines[0]}" == NAME* ]]
    [[ "${lines[1]}" == *redzone-nuke-42*localhost/redzone-nuke:abc*"Up 3 minutes"* ]]
}

@test "ps fails with a fix line when no runtime exists" {
    RZ_RUNTIME=none run rz_cmd_ps
    [ "$status" -eq 1 ]
    [[ "$output" == *"fix:"* ]]
}

@test "list says so when no toolkit is registered" {
    run rz_cmd_list
    [ "$status" -eq 0 ]
    [[ "$output" == *"No toolkit registered"* ]]
}

@test "list shows built, outdated and absent images" {
    mk_toolkit nuke
    mk_toolkit kraken
    mk_toolkit ghost
    printf 'localhost/redzone-base:dev sha256:base 100\n%s id1 300\n' "$(current_tag nuke)" > "${FAKE}/inspect"
    printf '%s\nlocalhost/redzone-kraken:old\n' "$(current_tag nuke)" > "${FAKE}/images"
    run rz_cmd_list
    [ "$status" -eq 0 ]
    [[ "$output" == *nuke*built* ]]
    [[ "$output" == *kraken*outdated* ]]
    [[ "$output" == *ghost*absent* ]]
}

@test "list flags a moved folder and a missing base" {
    mk_toolkit nuke
    rz_registry_set gone /nowhere/Gone
    run rz_cmd_list
    [[ "$output" == *gone*"folder missing"* ]]
    [[ "$output" == *nuke*"no base"* ]]
}

@test "list shows the data size of a toolkit" {
    mk_toolkit nuke
    mkdir -p "${XDG_DATA_HOME}/redzone/nuke"
    head -c 4096 /dev/zero > "${XDG_DATA_HOME}/redzone/nuke/f"
    run rz_cmd_list
    [[ "$output" == *nuke*K* ]]
}

@test "the human size helper picks a readable unit" {
    [ "$(rz_human 512)" = "512 B" ]
    [ "$(rz_human 2048)" = "2.0 KB" ]
    [ "$(rz_human 1610612736)" = "1.5 GB" ]
}

@test "df shows base, current and old images, data, and a total" {
    mk_toolkit nuke
    local tag
    tag="$(current_tag nuke)"
    printf 'localhost/redzone-base:dev sha256:base 1000\n%s id1 1500\nlocalhost/redzone-nuke:old id2 1200\n' "${tag}" > "${FAKE}/inspect"
    printf 'localhost/redzone-base:dev\n%s\nlocalhost/redzone-nuke:old\ndocker.io/library/debian:trixie\n' "${tag}" > "${FAKE}/images"
    run rz_cmd_df
    [ "$status" -eq 0 ]
    [[ "$output" == *base*localhost/redzone-base:dev*"1000 B"* ]]
    [[ "$output" == *current*"${tag}"* ]]
    [[ "$output" == *old*localhost/redzone-nuke:old* ]]
    [[ "$output" != *debian* ]]
    # base once, plus each toolkit image minus the base: 1000 + 500 + 200.
    [[ "$output" == *"Total"*"~1.7 KB"* ]]
}

@test "df counts the data folders" {
    mkdir -p "${XDG_DATA_HOME}/redzone/nuke"
    head -c 8192 /dev/zero > "${XDG_DATA_HOME}/redzone/nuke/f"
    run rz_cmd_df
    [ "$status" -eq 0 ]
    [[ "$output" == *data*nuke* ]]
}
