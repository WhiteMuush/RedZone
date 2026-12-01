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
