setup() { load helper; rz_load; }

@test "kubectl amd64 is pinned to v1.37.2 with its checksum" {
    run rz_binary_spec kubectl amd64
    [ "$status" -eq 0 ]
    [ "$output" = "https://dl.k8s.io/release/v1.37.2/bin/linux/amd64/kubectl c04487523e7aa7d1493f7808174c899db93d7a9cf57531420cd76b9bd415f8f4 bin kubectl" ]
}

@test "helm arm64 is a tgz with its member path" {
    run rz_binary_spec helm arm64
    [ "$status" -eq 0 ]
    [[ "$output" == *" tgz linux-arm64/helm" ]]
}

@test "unknown tools and arches are refused" {
    run rz_binary_spec netcat amd64
    [ "$status" -eq 1 ]
    run rz_binary_spec kubectl riscv64
    [ "$status" -eq 1 ]
    run rz_binary_known netcat
    [ "$status" -eq 1 ]
}

@test "nikto is a tree pinned to 2.5.0, the same archive on every arch" {
    run rz_binary_spec nikto amd64
    [ "$status" -eq 0 ]
    [ "$output" = "https://github.com/sullo/nikto/archive/refs/tags/2.5.0.tar.gz fb0dc4b2bc92cb31f8069f64ea4d47295bcd11067a7184da955743de7d97709d tree program/nikto.pl" ]
    [ "$(rz_binary_spec nikto arm64)" = "$output" ]
}
