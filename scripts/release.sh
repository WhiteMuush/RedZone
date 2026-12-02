#!/usr/bin/env bash
# scripts/release.sh: build and publish a RedZone release with its one-command installer.
set -euo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPO_ROOT
readonly TEMPLATE="${REPO_ROOT}/bootstrap/redzone-bootstrap.sh"

usage() {
    cat >&2 <<'EOF'
Usage: scripts/release.sh render <template> <version> <sha256>   print the installer
       scripts/release.sh publish <version>                      tag must exist: build assets, create the GitHub release
EOF
}

die() { printf 'release: %s\n' "$*" >&2; exit 1; }

# render <template> <version> <sha256>: stdout is the installer, nothing else.
render() {
    local template="$1" version="$2" sha="$3"
    [[ "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "version must look like 1.2.3, got '${version}'"
    [[ "${sha}" =~ ^[0-9a-f]{64}$ ]] || die "sha256 must be 64 hex characters"
    sed -e "s/@VERSION@/${version}/" -e "s/@SHA256@/${sha}/" "${template}"
}

check_publishable() {
    local version="$1" tag="v$1"
    git -C "${REPO_ROOT}" rev-parse -q --verify "refs/tags/${tag}" >/dev/null \
        || die "tag ${tag} not found: create it on main first (git tag ${tag} && git push origin ${tag})"
    grep -q "^readonly RZ_VERSION=\"${version}\"$" <(git -C "${REPO_ROOT}" show "${tag}:redzone") \
        || die "RZ_VERSION in redzone at ${tag} is not ${version}"
    ! gh release view "${tag}" >/dev/null 2>&1 || die "release ${tag} already exists"
}

# The archive comes from the tag, never from the working tree.
publish() {
    local version="$1" tag="v$1" dist archive sha
    check_publishable "${version}"
    dist="$(mktemp -d)"
    archive="${dist}/redzone-${version}.tar.gz"
    git -C "${REPO_ROOT}" archive --format=tar.gz --prefix="redzone-${version}/" -o "${archive}" "${tag}"
    sha="$(sha256sum "${archive}" | cut -d' ' -f1)"
    render "${TEMPLATE}" "${version}" "${sha}" > "${dist}/install.sh"
    gh release create "${tag}" "${archive}" "${dist}/install.sh" --verify-tag --title "RedZone ${tag}" \
        --notes "Install or update: \`curl -fsSL https://github.com/WhiteMuush/RedZone/releases/latest/download/install.sh | bash\`

redzone-${version}.tar.gz sha256: \`${sha}\`"
    rm -rf -- "${dist}"
    printf 'release: %s published, archive sha256 %s\n' "${tag}" "${sha}" >&2
}

main() {
    case "${1:-}" in
        render)  (( $# == 4 )) || { usage; exit 2; }; render "$2" "$3" "$4" ;;
        publish) (( $# == 2 )) || { usage; exit 2; }; publish "$2" ;;
        *)       usage; exit 2 ;;
    esac
}

main "$@"
