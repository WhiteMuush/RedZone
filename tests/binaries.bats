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

@test "subfinder is a zip pinned to 2.17.0, per arch" {
    run rz_binary_spec subfinder amd64
    [ "$output" = "https://github.com/projectdiscovery/subfinder/releases/download/v2.17.0/subfinder_2.17.0_linux_amd64.zip a39c3e5c7a26ef3c430915c4d6cbf7716a00f26769a75e9405aba796142eba37 zip subfinder" ]
    run rz_binary_spec subfinder arm64
    [[ "$output" == *"_linux_arm64.zip 24913d49dddc1d3a5e99a4a7580da5be980959b9415b96f52c4f7f4124392190 zip subfinder" ]]
}
