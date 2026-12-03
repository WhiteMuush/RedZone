#!/usr/bin/env bash
# lib/binaries.sh: tools that are not in Debian, pinned by version and SHA-256.
# Source-only. To bump a version, update the URL and the checksum together.

# rz_binary_spec <name> <arch>: print "<url> <sha256> <kind> <member>".
# kind "bin" is a single file; kind "tgz" is an archive and member its path;
# kind "tree" is a script tool kept whole in /opt/<name>, member is its program;
# kind "zip" is a zip archive and member the binary's path inside it.
rz_binary_spec() {
    case "$1/$2" in
        kubectl/amd64) echo "https://dl.k8s.io/release/v1.37.2/bin/linux/amd64/kubectl c04487523e7aa7d1493f7808174c899db93d7a9cf57531420cd76b9bd415f8f4 bin kubectl" ;;
        kubectl/arm64) echo "https://dl.k8s.io/release/v1.37.2/bin/linux/arm64/kubectl fcc16f63186659d9722014b7e02d5fdd2d4e669cb8c0ab66365d7d3b8ba03509 bin kubectl" ;;
        helm/amd64)    echo "https://get.helm.sh/helm-v4.3.2-linux-amd64.tar.gz d1c0278d46beab79582d7e50f5b3dc206944ba8e577cde618513fd07daa53983 tgz linux-amd64/helm" ;;
        helm/arm64)    echo "https://get.helm.sh/helm-v4.3.2-linux-arm64.tar.gz df31cb61680ef728f82c770e5280dd565617bee6b039d37e85c677288be4bbb0 tgz linux-arm64/helm" ;;
        nikto/amd64|nikto/arm64) echo "https://github.com/sullo/nikto/archive/refs/tags/2.5.0.tar.gz fb0dc4b2bc92cb31f8069f64ea4d47295bcd11067a7184da955743de7d97709d tree program/nikto.pl" ;;
        subfinder/amd64) echo "https://github.com/projectdiscovery/subfinder/releases/download/v2.17.0/subfinder_2.17.0_linux_amd64.zip a39c3e5c7a26ef3c430915c4d6cbf7716a00f26769a75e9405aba796142eba37 zip subfinder" ;;
        subfinder/arm64) echo "https://github.com/projectdiscovery/subfinder/releases/download/v2.17.0/subfinder_2.17.0_linux_arm64.zip 24913d49dddc1d3a5e99a4a7580da5be980959b9415b96f52c4f7f4124392190 zip subfinder" ;;
        *) return 1 ;;
    esac
}

rz_binary_known() {
    rz_binary_spec "$1" amd64 >/dev/null
}

# rz_host_arch: Debian name of the host CPU architecture.
rz_host_arch() {
    case "$(uname -m)" in
        x86_64)        echo amd64 ;;
        aarch64|arm64) echo arm64 ;;
        *)             return 1 ;;
    esac
}
