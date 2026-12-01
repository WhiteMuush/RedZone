setup() {
    load helper
    STUB="${BATS_TEST_TMPDIR}/bin"
    mkdir -p "${STUB}"
}

# fake <name> <stdout>: an executable that prints <stdout>.
fake() {
    printf '#!/bin/sh\necho "%s"\n' "${2:-}" > "${STUB}/$1"
    chmod +x "${STUB}/$1"
}

# in_stub <code>: run <code> with only the stub dir on PATH.
in_stub() {
    run env -i PATH="${STUB}" RZ_RUNTIME="${RZ_RUNTIME_OVERRIDE:-}" "${BASH}" -c \
        "source '${RZ_ROOT}/lib/runtime.sh'; $1"
}

@test "podman is preferred over docker" {
    fake podman; fake docker
    in_stub rz_runtime_detect
    [ "$output" = podman ]
}

@test "docker is used when podman is missing" {
    fake docker
    in_stub rz_runtime_detect
    [ "$output" = docker ]
}

@test "none is reported when no runtime exists" {
    in_stub rz_runtime_detect
    [ "$output" = none ]
}

@test "RZ_RUNTIME overrides detection" {
    fake podman; fake docker
    RZ_RUNTIME_OVERRIDE=docker in_stub rz_runtime_detect
    [ "$output" = docker ]
}

@test "rootless podman is recognized" {
    fake podman true
    in_stub "rz_runtime_rootless podman"
    [ "$status" -eq 0 ]
    fake podman false
    in_stub "rz_runtime_rootless podman"
    [ "$status" -eq 1 ]
}

@test "rootless docker is recognized, even with long output under pipefail" {
    printf '#!/bin/sh\necho "[name=seccomp name=rootless]"\ni=0\nwhile [ $i -lt 100000 ]; do echo x; i=$((i+1)); done\n' > "${STUB}/docker"
    chmod +x "${STUB}/docker"
    in_stub "set -o pipefail; rz_runtime_rootless docker"
    [ "$status" -eq 0 ]
}

@test "rootful docker is reported as not rootless" {
    fake docker "[name=seccomp,profile=builtin name=cgroupns]"
    in_stub "rz_runtime_rootless docker"
    [ "$status" -eq 1 ]
}

@test "the install hint matches the host distro" {
    rz_load
    printf 'ID=fedora\n' > "${BATS_TEST_TMPDIR}/os-release"
    run rz_runtime_install_hint "${BATS_TEST_TMPDIR}/os-release"
    [ "$output" = "Install podman: sudo dnf install -y podman" ]
    printf 'ID=kali\nID_LIKE=debian\n' > "${BATS_TEST_TMPDIR}/os-release"
    run rz_runtime_install_hint "${BATS_TEST_TMPDIR}/os-release"
    [ "$output" = "Install podman: sudo apt install -y podman" ]
}
