setup() {
    load helper
    rz_load
    RZ_NAME=demo RZ_ENTRY=run.sh RZ_CAPS="" RZ_NETWORK=private RZ_MOUNTS=""
    RZ_MEMORY=2g RZ_CPUS=2 RZ_PIDS=1024
}

args() { run rz_run_args "$@"; [ "$status" -eq 0 ]; }

@test "the hardening flags are always present" {
    args podman 1 img /tk /data 0
    has_arg --rm
    has_arg --cap-drop=ALL
    has_arg --security-opt=no-new-privileges
    has_arg --read-only
    has_pair --tmpfs /tmp:rw,nosuid,nodev,size=512m
    has_pair --memory 2g
    has_pair --cpus 2
    has_pair --pids-limit 1024
}

@test "privileged mode is never used" {
    RZ_CAPS="NET_RAW NET_ADMIN" RZ_NETWORK=host RZ_MOUNTS=kube
    args docker 0 img /tk /data 1
    [[ "$output" != *privileged* ]]
}

@test "the toolkit is read-only and only /data is writable" {
    args podman 1 img /tk /data 0
    has_pair -v /tk:/opt/toolkit:ro,z
    has_pair -v /data:/data:rw,z
    has_pair -w /data
    has_pair -e HOME=/tmp
}

@test "rootless podman maps the host user to redzone" {
    args podman 1 img /tk /data 0
    has_arg --userns=keep-id:uid=1000,gid=1000
    has_pair --user 1000:1000
}

@test "other runtimes run as the host user" {
    args docker 0 img /tk /data 0
    has_pair --user "$(id -u):$(id -g)"
    not has_arg --userns=keep-id:uid=1000,gid=1000
}

@test "only the declared capabilities are added" {
    RZ_CAPS="NET_RAW"
    args podman 1 img /tk /data 0
    has_pair --cap-add NET_RAW
    not has_pair --cap-add NET_ADMIN
}

@test "private network keeps a hostname, host network drops it" {
    args podman 1 img /tk /data 0
    has_pair --hostname redzone-demo
    not has_pair --network host
    RZ_NETWORK=host
    args podman 1 img /tk /data 0
    has_pair --network host
    not has_pair --hostname redzone-demo
}

@test "the kube mount is read-only and points KUBECONFIG at it" {
    RZ_MOUNTS=kube
    args podman 1 img /tk /data 0
    has_pair -v "${HOME}/.kube:/run/redzone/kube:ro,z"
    has_pair -e KUBECONFIG=/run/redzone/kube/config
}

@test "a terminal adds -t, and the command comes last" {
    args podman 1 img /tk /data 1
    has_arg -t
    [ "${lines[-3]}" = img ]
    [ "${lines[-2]}" = bash ]
    [ "${lines[-1]}" = /opt/toolkit/run.sh ]
}

@test "docker grants the declared caps by switching user with setpriv" {
    RZ_CAPS="NET_RAW NET_ADMIN"
    args docker 0 img /tk /data 0
    has_pair --user 0:0
    has_pair --cap-add SETUID
    has_pair --cap-add SETGID
    has_pair --cap-add SETPCAP
    local want=-all,+net_raw,+net_admin
    [ "${lines[-11]}" = img ]
    [ "${lines[-10]}" = setpriv ]
    [ "${lines[-9]}" = "--reuid=$(id -u)" ]
    [ "${lines[-8]}" = "--regid=$(id -g)" ]
    [ "${lines[-7]}" = --clear-groups ]
    [ "${lines[-6]}" = "--inh-caps=${want}" ]
    [ "${lines[-5]}" = "--ambient-caps=${want}" ]
    [ "${lines[-4]}" = "--bounding-set=${want}" ]
    [ "${lines[-3]}" = -- ]
    [ "${lines[-2]}" = bash ]
    [ "${lines[-1]}" = /opt/toolkit/run.sh ]
}

@test "docker without caps never starts as root" {
    args docker 0 img /tk /data 0
    has_pair --user "$(id -u):$(id -g)"
    not has_arg setpriv
}

@test "podman never needs the setpriv switch" {
    RZ_CAPS="NET_RAW"
    args podman 0 img /tk /data 0
    has_pair --user "$(id -u):$(id -g)"
    not has_arg setpriv
}
