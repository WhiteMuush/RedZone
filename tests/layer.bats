setup() {
    load helper
    rz_load
    RZ_NAME=nuke RZ_PACKAGES="iproute2 stress-ng" RZ_BINARIES="kubectl helm"
}

@test "the recipe starts from the base and ends as the redzone user" {
    run rz_layer_containerfile localhost/redzone-base:dev amd64
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "FROM localhost/redzone-base:dev" ]
    [ "${lines[1]}" = "USER root" ]
    [ "${lines[-1]}" = "USER redzone" ]
}

@test "packages are installed with apt, without recommends" {
    run rz_layer_containerfile base amd64
    [[ "$output" == *"apt-get install -y --no-install-recommends iproute2 stress-ng"* ]]
}

@test "binaries are downloaded and checked against their pinned sha256" {
    run rz_layer_containerfile base amd64
    [[ "$output" == *"c04487523e7aa7d1493f7808174c899db93d7a9cf57531420cd76b9bd415f8f4  /tmp/kubectl\" | sha256sum -c -"* ]]
    [[ "$output" == *"tar -xzf /tmp/helm.tgz -C /tmp linux-amd64/helm"* ]]
}

@test "no apt step when there are no packages" {
    RZ_PACKAGES=""
    run rz_layer_containerfile base amd64
    [[ "$output" != *apt-get* ]]
}

@test "an arch without a pinned build is refused" {
    run rz_layer_containerfile base riscv64
    [ "$status" -eq 1 ]
}

@test "the tag is stable and changes with the recipe or the base" {
    a="$(rz_layer_tag sha256:base1 "recipe-a")"
    [[ "${a}" =~ ^localhost/redzone-nuke:[0-9a-f]{12}$ ]]
    [ "$(rz_layer_tag sha256:base1 "recipe-a")" = "${a}" ]
    [ "$(rz_layer_tag sha256:base1 "recipe-b")" != "${a}" ]
    [ "$(rz_layer_tag sha256:base2 "recipe-a")" != "${a}" ]
}

@test "pipx tools go to /opt/pipx with their commands in /usr/local/bin" {
    RZ_PIPX="netexec==1.4.0 git+https://github.com/cddmp/enum4linux-ng@v1.3.4"
    run rz_layer_containerfile base amd64
    [ "$status" -eq 0 ]
    [[ "$output" == *"PIPX_HOME=/opt/pipx PIPX_BIN_DIR=/usr/local/bin"*"pipx install 'netexec==1.4.0'"* ]]
    [[ "$output" == *"pipx install 'git+https://github.com/cddmp/enum4linux-ng@v1.3.4'"* ]]
    [ "${lines[-1]}" = "USER redzone" ]
}

@test "no pipx step when there are no pipx tools" {
    RZ_PIPX=""
    run rz_layer_containerfile base amd64
    [[ "$output" != *pipx* ]]
}

@test "a tree is checked, unpacked under /opt and linked into the PATH" {
    RZ_BINARIES="nikto"
    run rz_layer_containerfile base amd64
    [ "$status" -eq 0 ]
    [[ "$output" == *"fb0dc4b2bc92cb31f8069f64ea4d47295bcd11067a7184da955743de7d97709d  /tmp/nikto.tgz\" | sha256sum -c -"* ]]
    [[ "$output" == *"mkdir -p /opt/nikto && tar -xzf /tmp/nikto.tgz -C /opt/nikto --strip-components=1"* ]]
    [[ "$output" == *"ln -sf /opt/nikto/program/nikto.pl /usr/local/bin/nikto"* ]]
}

@test "a zip is checked, extracted with python3 and installed" {
    RZ_BINARIES="subfinder"
    run rz_layer_containerfile base amd64
    [ "$status" -eq 0 ]
    [[ "$output" == *"a39c3e5c7a26ef3c430915c4d6cbf7716a00f26769a75e9405aba796142eba37  /tmp/subfinder.zip\" | sha256sum -c -"* ]]
    [[ "$output" == *"python3 -m zipfile -e /tmp/subfinder.zip /tmp/subfinder.d"* ]]
    [[ "$output" == *"install -m 0755 /tmp/subfinder.d/subfinder /usr/local/bin/subfinder"* ]]
    [[ "$output" == *"rm -rf /tmp/subfinder.zip /tmp/subfinder.d"* ]]
}
