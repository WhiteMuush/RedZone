setup() { load helper; }

@test "base image: UTF-8 width, non-root redzone user, toolchains present" {
    rz_it
    run "$(rz_rt)" run --rm localhost/redzone-base:dev bash -c '
        s="─"; echo "width=${#s}"
        id -un; id -u
        python3 --version; gcc --version | head -1; go version; git --version; pipx --version'
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "width=1" ]
    [ "${lines[1]}" = "redzone" ]
    [ "${lines[2]}" = "1000" ]
    [[ "$output" == *"Python 3."* ]]
    [[ "$output" == *"go version go1."* ]]
    [[ "$output" == *"git version"* ]]
}

@test "pipx tools run for the redzone user, outside the system Python" {
    rz_it
    rz_load
    RZ_NAME=pipxit RZ_PACKAGES="" RZ_BINARIES="" RZ_PIPX="cowsay==6.1"
    tag="$(rz_layer_ensure "$(rz_rt)" localhost/redzone-base:dev amd64)"
    run "$(rz_rt)" run --rm "${tag}" bash -c 'cowsay -t hi; python3 -c "import cowsay" 2>/dev/null && echo leaked || echo isolated'
    [ "$status" -eq 0 ]
    [[ "$output" == *"hi"* ]]
    [ "${lines[-1]}" = "isolated" ]
}
