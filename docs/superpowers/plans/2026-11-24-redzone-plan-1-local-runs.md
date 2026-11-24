# RedZone Plan 1: Local Runs Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use subagent-driven-development (recommended) or executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `redzone run <toolkit_dir>` starts any toolkit in a fresh, hardened Debian box built locally from a shared base image and the toolkit's `box.conf`.

**Architecture:** A Bash entry script (`redzone`) sources small single-purpose libraries from `lib/`. Each library only defines functions, so source order does not matter. The base image is built locally from `image/Containerfile`; each toolkit gets a cached layer on top of it, generated from its `box.conf`. Publishing, signatures and updates are Plan 2.

**Tech Stack:** Bash 5, podman (preferred) or docker, Debian 13 (trixie) slim, bats-core, shellcheck, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-11-24-redzone-design.md`

## Plan series

This spec is split into four plans. Each one ships working software.

1. **Plan 1, local runs (this file):** manager, base image, `box.conf`, hardened runs, security tests.
2. **Plan 2, publish and updates:** CI build, Trivy scan, SBOM, cosign signing, ghcr.io, bootstrap, update check and prompt, verified toolkit updates.
3. **Plan 3, Nuke pilot:** migrate Nuke, end-to-end kind test in CI, old `pentest-*` box cleanup, docker capability gap, Fedora release checklist.
4. **Plan 4, toolkit migrations:** Kraken, Ghostline, sandevistan, FeedYourSpider, and `apt_repos=kali`.

## Global Constraints

- Bash 5. The entry script uses `set -euo pipefail`. Libraries are source-only and define functions and variables only.
- Every function and global is prefixed `rz_` / `RZ_`; private helpers `_rz_`.
- Every user-facing error goes through `rz_fail "<cause>" "<fix>"`: one cause line, one fix line, on stderr.
- `shellcheck redzone $(git ls-files '*.sh')` passes with no warnings.
- Never pass `--privileged` to a runtime. Always pass `--cap-drop=ALL`, `--security-opt=no-new-privileges`, `--read-only`.
- Base image: `docker.io/library/debian:trixie-slim@sha256:ab3b3c8c5159eebfca4376430132d53c4d425f869c765ecbe47177a030da575d`, local tag `localhost/redzone-base:dev`.
- In-box user: `redzone`, UID/GID 1000. `HOME=/tmp`, working directory `/data`.
- Allowed capabilities: `NET_RAW NET_ADMIN NET_BIND_SERVICE`. Anything else is refused.
- Resource defaults: `memory=2g`, `cpus=2`, `pids=1024`.
- Host data folder: `${XDG_DATA_HOME:-$HOME/.local/share}/redzone/<name>`, mounted at `/data`.
- No em dash (U+2014) in any file, message or commit.
- Commit messages: Conventional Commits, no AI attribution line.

## File map

| File | Responsibility |
|---|---|
| `redzone` | Entry point: source `lib/*.sh`, dispatch `run`, `version`, `help`. |
| `lib/log.sh` | `rz_info`, `rz_ok`, `rz_warn`, `rz_fail`, `rz_confirm`. |
| `lib/binaries.sh` | Catalog of non-Debian tools pinned by version and SHA-256; host arch. |
| `lib/conf.sh` | Parse and validate `box.conf` into `RZ_*` globals. |
| `lib/runtime.sh` | Detect podman/docker, rootless check, install hint. |
| `lib/preflight.sh` | Detect missing host kernel modules and explain the fix. |
| `lib/layer.sh` | Generate, tag and build the per-toolkit image layer. |
| `lib/runargs.sh` | Build the hardened `run` arguments. |
| `lib/run.sh` | `rz_cmd_run`: the whole launch flow. |
| `image/Containerfile` | Base image recipe. |
| `image/build.sh` | Build the base image locally. |
| `scripts/test.sh` | Run lint and unit tests locally, through containers if tools are missing. |
| `tests/helper.bash` | Shared bats helpers. |
| `tests/*.bats` | Unit tests; `image.bats` and `security.bats` are integration tests (`RZ_IT=1`). |
| `tests/fixtures/sec-toolkit/` | A fake toolkit whose entry script checks every hardening rule from inside the box. |
| `.github/workflows/ci.yml` | Lint, unit tests, integration tests on podman and docker. |

---

### Task 1: Scaffold, logging, CLI, test harness, CI

**Files:**
- Create: `redzone`, `lib/log.sh`, `tests/helper.bash`, `tests/log.bats`, `tests/cli.bats`, `scripts/test.sh`, `.github/workflows/ci.yml`, `.gitignore`

**Interfaces:**
- Produces: `rz_info <msg>`, `rz_ok <msg>`, `rz_warn <msg>` (stderr, return 0); `rz_fail <cause> <fix>` (stderr, returns 1); `rz_confirm <question>` (returns 0 on y/Y/o/O, 1 otherwise or without a terminal); `RZ_ROOT`, `RZ_VERSION`.
- Produces (tests): `rz_load`, `rz_it`, `rz_rt`, `not <cmd...>`, `has_arg <value>`, `has_pair <a> <b>` in `tests/helper.bash`.

- [ ] **Step 1: Write the test helper**

`tests/helper.bash`:

```bash
# Shared bats helpers for RedZone.
RZ_ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"

# Source every library, the same way the entry script does.
rz_load() {
    local f
    for f in "${RZ_ROOT}"/lib/*.sh; do
        # shellcheck source=/dev/null
        source "${f}"
    done
}

# Integration tests need a real runtime and the base image.
rz_it() {
    [[ "${RZ_IT:-}" == 1 ]] || skip "integration test: set RZ_IT=1"
}

rz_rt() {
    if [[ -n "${RZ_RUNTIME:-}" ]]; then
        printf '%s' "${RZ_RUNTIME}"
    elif command -v podman >/dev/null 2>&1; then
        printf podman
    else
        printf docker
    fi
}

# True when one line of $lines equals $1.
has_arg() {
    local l
    for l in "${lines[@]}"; do
        [[ "${l}" == "$1" ]] && return 0
    done
    return 1
}

# not <cmd...>: fail when cmd succeeds. Use it instead of "! cmd": bats ignores
# a leading "!" on any line that is not the last one of a test.
not() {
    if "$@"; then return 1; fi
}

# True when $1 is immediately followed by $2 in $lines.
has_pair() {
    local i
    for (( i = 0; i + 1 < ${#lines[@]}; i++ )); do
        [[ "${lines[i]}" == "$1" && "${lines[i+1]}" == "$2" ]] && return 0
    done
    return 1
}
```

- [ ] **Step 2: Write the failing tests**

`tests/log.bats`:

```bash
setup() { load helper; rz_load; }

@test "rz_fail prints a cause line and a fix line, then returns 1" {
    run rz_fail "box.conf not found" "Add one."
    [ "$status" -eq 1 ]
    [ "${#lines[@]}" -eq 2 ]
    [[ "${lines[0]}" == *"error:"*"box.conf not found" ]]
    [[ "${lines[1]}" == *"fix:"*"Add one." ]]
}

@test "rz_confirm says no when there is no terminal" {
    run rz_confirm "Continue?" < /dev/null
    [ "$status" -eq 1 ]
}
```

`tests/cli.bats`:

```bash
setup() { load helper; }

@test "redzone version prints the version" {
    run "${RZ_ROOT}/redzone" version
    [ "$status" -eq 0 ]
    [ "$output" = "redzone 0.1.0" ]
}

@test "redzone help prints the usage" {
    run "${RZ_ROOT}/redzone" help
    [ "$status" -eq 0 ]
    [[ "$output" == *"redzone run <toolkit_dir>"* ]]
}

@test "an unknown command fails with a fix line" {
    run "${RZ_ROOT}/redzone" bogus
    [ "$status" -eq 1 ]
    [[ "$output" == *"fix:"* ]]
}
```

- [ ] **Step 3: Run the tests to see them fail**

Run: `bats tests/`
Expected: FAIL, `rz_fail: command not found` and `redzone: No such file or directory`.

- [ ] **Step 4: Write `lib/log.sh`**

```bash
#!/usr/bin/env bash
# lib/log.sh: one-line messages on stderr, and the yes/no prompt. Source-only.

if [[ -t 2 && -z "${NO_COLOR:-}" ]]; then
    _RZ_RED=$'\033[31m' _RZ_YEL=$'\033[33m' _RZ_GRN=$'\033[32m'
    _RZ_DIM=$'\033[2m' _RZ_RST=$'\033[0m'
else
    _RZ_RED="" _RZ_YEL="" _RZ_GRN="" _RZ_DIM="" _RZ_RST=""
fi

rz_info() { printf '%sredzone:%s %s\n' "${_RZ_DIM}" "${_RZ_RST}" "$*" >&2; }
rz_ok()   { printf '%sredzone:%s %s\n' "${_RZ_GRN}" "${_RZ_RST}" "$*" >&2; }
rz_warn() { printf '%sredzone:%s %s\n' "${_RZ_YEL}" "${_RZ_RST}" "$*" >&2; }

# rz_fail <cause> <fix>: the error contract, one cause line and one fix line.
rz_fail() {
    printf '%sredzone: error:%s %s\n' "${_RZ_RED}" "${_RZ_RST}" "$1" >&2
    printf '%sredzone: fix:%s   %s\n' "${_RZ_RED}" "${_RZ_RST}" "$2" >&2
    return 1
}

# rz_confirm <question>: default No. Without a terminal the answer is No.
rz_confirm() {
    local reply
    [[ -t 0 ]] || return 1
    printf '%s [y/N] ' "$1" >&2
    read -r reply || return 1
    [[ "${reply}" =~ ^[YyOo]$ ]]
}
```

- [ ] **Step 5: Write the entry script `redzone`**

```bash
#!/usr/bin/env bash
# redzone: run WhiteMuush toolkits in a fresh, hardened Debian box.
set -euo pipefail

RZ_ROOT="$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)"
RZ_VERSION="0.1.0"

for _rz_lib in "${RZ_ROOT}"/lib/*.sh; do
    # shellcheck source=/dev/null
    source "${_rz_lib}"
done
unset _rz_lib

rz_usage() {
    printf 'Usage: redzone run <toolkit_dir>\n       redzone version\n'
}

case "${1:-}" in
    run)               shift; rz_cmd_run "$@" ;;
    version|--version) printf 'redzone %s\n' "${RZ_VERSION}" ;;
    ""|help|-h|--help) rz_usage ;;
    *)                 rz_fail "unknown command: $1" "Run: redzone help"; exit 1 ;;
esac
```

Then: `chmod +x redzone`

- [ ] **Step 6: Run the tests to see them pass**

Run: `bats tests/`
Expected: 5 tests, all `ok`.

- [ ] **Step 7: Write `scripts/test.sh`**

Runs lint and unit tests even when shellcheck or bats are not installed on the host, by using their official images.

```bash
#!/usr/bin/env bash
# scripts/test.sh: shellcheck + unit tests. Uses containers for missing tools.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

rt="$(command -v podman >/dev/null 2>&1 && echo podman || echo docker)"
mapfile -t files < <(git ls-files '*.sh')
files+=(redzone)

if command -v shellcheck >/dev/null 2>&1; then
    shellcheck "${files[@]}"
else
    "${rt}" run --rm -v "${PWD}:/mnt:ro,z" -w /mnt docker.io/koalaman/shellcheck:stable "${files[@]}"
fi
echo "shellcheck OK"

if command -v bats >/dev/null 2>&1; then
    bats tests/
else
    "${rt}" run --rm -v "${PWD}:/code:ro,z" -w /code docker.io/bats/bats:latest tests/
fi
```

Then: `chmod +x scripts/test.sh` and run `scripts/test.sh`.
Expected: `shellcheck OK`, then 5 tests `ok`.

- [ ] **Step 8: Write the CI workflow and `.gitignore`**

`.github/workflows/ci.yml`:

```yaml
name: ci
on:
  push:
    branches: [main]
  pull_request:

permissions:
  contents: read

jobs:
  unit:
    runs-on: ubuntu-24.04
    steps:
      - uses: actions/checkout@v5
      - name: Install shellcheck and bats
        run: sudo apt-get update && sudo apt-get install -y shellcheck bats
      - name: Lint
        run: shellcheck redzone $(git ls-files '*.sh')
      - name: Unit tests
        run: bats tests/
```

`.gitignore`:

```
*.swp
/.cache/
```

- [ ] **Step 9: Commit**

```bash
git add redzone lib/log.sh tests/helper.bash tests/log.bats tests/cli.bats scripts/test.sh .github/workflows/ci.yml .gitignore
git commit -m "feat: scaffold the redzone CLI, logging and test harness"
```

---

### Task 2: Base image

**Files:**
- Create: `image/Containerfile`, `image/build.sh`, `tests/image.bats`
- Modify: `.github/workflows/ci.yml` (add the `integration` job)

**Interfaces:**
- Produces: local image `localhost/redzone-base:dev` with user `redzone` (UID 1000), `LANG=C.UTF-8`, Python 3, pipx, gcc, Go, git, curl. `image/build.sh` honors `RZ_RUNTIME`.

- [ ] **Step 1: Write the failing integration test**

`tests/image.bats`:

```bash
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
```

- [ ] **Step 2: Run it to see it fail**

Run: `RZ_IT=1 bats tests/image.bats`
Expected: FAIL, image `localhost/redzone-base:dev` not found.

- [ ] **Step 3: Write `image/Containerfile`**

```dockerfile
# RedZone base image: the shared, minimal Debian every toolkit layer builds on.
FROM docker.io/library/debian:trixie-slim@sha256:ab3b3c8c5159eebfca4376430132d53c4d425f869c765ecbe47177a030da575d

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

# Build tools stay on purpose: toolkits compile C and Go code (see spec 4.2).
RUN export DEBIAN_FRONTEND=noninteractive \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
        bash ca-certificates curl git \
        python3 python3-venv pipx \
        build-essential golang-go \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --uid 1000 --user-group --create-home --shell /bin/bash redzone

USER redzone
WORKDIR /data
```

- [ ] **Step 4: Write `image/build.sh`**

```bash
#!/usr/bin/env bash
# image/build.sh: build the RedZone base image locally as localhost/redzone-base:dev.
set -euo pipefail
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
rt="${RZ_RUNTIME:-$(command -v podman >/dev/null 2>&1 && echo podman || echo docker)}"
"${rt}" build -t localhost/redzone-base:dev -f "${here}/Containerfile" "${here}"
```

Then: `chmod +x image/build.sh`

- [ ] **Step 5: Build and run the test**

Run: `image/build.sh && RZ_IT=1 bats tests/image.bats`
Expected: build succeeds, then 1 test `ok`.

- [ ] **Step 6: Add the integration job to CI**

Append to `.github/workflows/ci.yml`, under `jobs:`:

```yaml
  integration:
    needs: unit
    runs-on: ubuntu-24.04
    strategy:
      fail-fast: false
      matrix:
        runtime: [podman, docker]
    # docker: non-root capabilities are a known gap until plan 3 (spec section 7).
    continue-on-error: ${{ matrix.runtime == 'docker' }}
    env:
      RZ_RUNTIME: ${{ matrix.runtime }}
      RZ_IT: "1"
    steps:
      - uses: actions/checkout@v5
      - name: Install bats
        run: sudo apt-get update && sudo apt-get install -y bats
      - name: Build the base image
        run: image/build.sh
      - name: Integration tests
        run: bats tests/image.bats
```

- [ ] **Step 7: Commit**

```bash
git add image/Containerfile image/build.sh tests/image.bats .github/workflows/ci.yml
git commit -m "feat(image): minimal Debian 13 base with UTF-8 and a non-root user"
```

---

### Task 3: Tool catalog and `box.conf` parser

**Files:**
- Create: `lib/binaries.sh`, `lib/conf.sh`, `tests/binaries.bats`, `tests/conf.bats`

**Interfaces:**
- Consumes: `rz_fail` (Task 1).
- Produces:
  - `rz_binary_spec <name> <arch>`: prints `<url> <sha256> <kind> <member>`, kind `bin` or `tgz`; returns 1 for an unknown name or arch.
  - `rz_binary_known <name>`: returns 0 when the name is in the catalog.
  - `rz_host_arch`: prints `amd64` or `arm64`; returns 1 otherwise.
  - `rz_conf_load <file>`: sets `RZ_NAME RZ_ENTRY RZ_PACKAGES RZ_BINARIES RZ_CAPS RZ_NETWORK RZ_MOUNTS RZ_HOST_MODULES RZ_MEMORY RZ_CPUS RZ_PIDS`; returns 1 with an `rz_fail` message on any invalid line.
  - `RZ_CAPS_ALLOWED` array.

- [ ] **Step 1: Write the failing tests**

`tests/binaries.bats`:

```bash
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
```

`tests/conf.bats`:

```bash
setup() {
    load helper
    rz_load
    CONF="${BATS_TEST_TMPDIR}/box.conf"
}

conf() { printf '%s\n' "$@" > "${CONF}"; }

@test "a full box.conf is loaded" {
    conf "# Nuke" "name=nuke" "entry=nuke.sh" "packages=iproute2 stress-ng" \
         "binaries=kubectl helm" "caps=NET_RAW NET_ADMIN" "network=host" "mounts=kube" \
         "host_modules=ip_tables sch_netem" "memory=4g" "cpus=1.5" "pids=2048" ""
    rz_conf_load "${CONF}"
    [ "${RZ_NAME}" = nuke ]
    [ "${RZ_ENTRY}" = nuke.sh ]
    [ "${RZ_PACKAGES}" = "iproute2 stress-ng" ]
    [ "${RZ_BINARIES}" = "kubectl helm" ]
    [ "${RZ_CAPS}" = "NET_RAW NET_ADMIN" ]
    [ "${RZ_NETWORK}" = host ]
    [ "${RZ_MOUNTS}" = kube ]
    [ "${RZ_HOST_MODULES}" = "ip_tables sch_netem" ]
    [ "${RZ_MEMORY}" = 4g ]
    [ "${RZ_CPUS}" = 1.5 ]
    [ "${RZ_PIDS}" = 2048 ]
}

@test "defaults apply when only name and entry are given" {
    conf "name=demo" "entry=run.sh"
    rz_conf_load "${CONF}"
    [ "${RZ_NETWORK}" = private ]
    [ "${RZ_CAPS}" = "" ]
    [ "${RZ_MEMORY}" = 2g ]
    [ "${RZ_CPUS}" = 2 ]
    [ "${RZ_PIDS}" = 1024 ]
}

@test "a missing file fails with a fix line" {
    run rz_conf_load "${BATS_TEST_TMPDIR}/nope.conf"
    [ "$status" -eq 1 ]
    [[ "$output" == *"fix:"* ]]
}

@test "name and entry are required" {
    conf "entry=run.sh"
    run rz_conf_load "${CONF}"
    [ "$status" -eq 1 ]
    [[ "$output" == *"'name' is missing"* ]]
}

@test "dangerous or unknown values are refused" {
    local bad
    for bad in "caps=SYS_ADMIN" "network=bridge" "mounts=home" "entry=../escape.sh" \
               "entry=/abs.sh" "name=Bad_Name" "binaries=netcat" "memory=lots" \
               "packages=nmap;rm" "colour=red" "just text"; do
        conf "name=demo" "entry=run.sh" "${bad}"
        run rz_conf_load "${CONF}"
        [ "$status" -eq 1 ] || { echo "accepted: ${bad}"; return 1; }
    done
}
```

- [ ] **Step 2: Run them to see them fail**

Run: `bats tests/binaries.bats tests/conf.bats`
Expected: FAIL, `rz_binary_spec: command not found`.

- [ ] **Step 3: Write `lib/binaries.sh`**

```bash
#!/usr/bin/env bash
# lib/binaries.sh: tools that are not in Debian, pinned by version and SHA-256.
# Source-only. To bump a version, update the URL and the checksum together.

# rz_binary_spec <name> <arch>: print "<url> <sha256> <kind> <member>".
# kind "bin" is a single file; kind "tgz" is an archive and member its path.
rz_binary_spec() {
    case "$1/$2" in
        kubectl/amd64) echo "https://dl.k8s.io/release/v1.37.2/bin/linux/amd64/kubectl c04487523e7aa7d1493f7808174c899db93d7a9cf57531420cd76b9bd415f8f4 bin kubectl" ;;
        kubectl/arm64) echo "https://dl.k8s.io/release/v1.37.2/bin/linux/arm64/kubectl fcc16f63186659d9722014b7e02d5fdd2d4e669cb8c0ab66365d7d3b8ba03509 bin kubectl" ;;
        helm/amd64)    echo "https://get.helm.sh/helm-v4.3.2-linux-amd64.tar.gz d1c0278d46beab79582d7e50f5b3dc206944ba8e577cde618513fd07daa53983 tgz linux-amd64/helm" ;;
        helm/arm64)    echo "https://get.helm.sh/helm-v4.3.2-linux-arm64.tar.gz df31cb61680ef728f82c770e5280dd565617bee6b039d37e85c677288be4bbb0 tgz linux-arm64/helm" ;;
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
```

- [ ] **Step 4: Write `lib/conf.sh`**

```bash
#!/usr/bin/env bash
# lib/conf.sh: parse and validate a toolkit box.conf. Source-only.
# The RZ_* globals set here are read by the other libraries.
# shellcheck disable=SC2034

# Capabilities a toolkit may request. Anything else is refused.
RZ_CAPS_ALLOWED=(NET_RAW NET_ADMIN NET_BIND_SERVICE)

_rz_conf_reset() {
    RZ_NAME="" RZ_ENTRY="" RZ_PACKAGES="" RZ_BINARIES="" RZ_CAPS=""
    RZ_NETWORK="private" RZ_MOUNTS="" RZ_HOST_MODULES=""
    RZ_MEMORY="2g" RZ_CPUS="2" RZ_PIDS="1024"
}

# _rz_conf_bad <line_no> <key> <expected>
_rz_conf_bad() {
    rz_fail "box.conf line $1: invalid value for '$2'" "Expected $3."
}

_rz_conf_caps_ok() {
    local cap ok
    for cap in $1; do
        ok=0
        [[ " ${RZ_CAPS_ALLOWED[*]} " == *" ${cap} "* ]] && ok=1
        (( ok )) || return 1
    done
}

_rz_conf_binaries_ok() {
    local b
    for b in $1; do
        rz_binary_known "${b}" || return 1
    done
}

# rz_conf_load <file>: fill the RZ_* globals from a box.conf.
rz_conf_load() {
    local file="$1" line key val n=0
    local words='^[a-z0-9][a-z0-9+.-]*( +[a-z0-9][a-z0-9+.-]*)*$'
    [[ -r "${file}" ]] || { rz_fail "box.conf not found: ${file}" "Add a box.conf at the toolkit root."; return 1; }
    _rz_conf_reset
    while IFS= read -r line || [[ -n "${line}" ]]; do
        n=$(( n + 1 ))
        line="${line%%#*}"
        line="${line%"${line##*[![:space:]]}"}"
        [[ -z "${line}" ]] && continue
        if [[ ! "${line}" =~ ^([a-z_]+)=(.*)$ ]]; then
            rz_fail "box.conf line ${n}: expected key=value" "Write one setting per line, for example: name=nuke"
            return 1
        fi
        key="${BASH_REMATCH[1]}"
        val="${BASH_REMATCH[2]}"
        case "${key}" in
            name)
                [[ "${val}" =~ ^[a-z0-9][a-z0-9-]{0,31}$ ]] || { _rz_conf_bad "${n}" name "lowercase letters, digits and dashes"; return 1; }
                RZ_NAME="${val}" ;;
            entry)
                [[ "${val}" =~ ^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$ && "${val}" != *..* ]] || { _rz_conf_bad "${n}" entry "a relative path inside the toolkit, like nuke.sh"; return 1; }
                RZ_ENTRY="${val}" ;;
            packages)
                [[ -z "${val}" || "${val}" =~ ${words} ]] || { _rz_conf_bad "${n}" packages "Debian package names separated by spaces"; return 1; }
                RZ_PACKAGES="${val}" ;;
            binaries)
                [[ -z "${val}" ]] || _rz_conf_binaries_ok "${val}" || { _rz_conf_bad "${n}" binaries "tools listed in lib/binaries.sh"; return 1; }
                RZ_BINARIES="${val}" ;;
            caps)
                _rz_conf_caps_ok "${val}" || { _rz_conf_bad "${n}" caps "only ${RZ_CAPS_ALLOWED[*]}"; return 1; }
                RZ_CAPS="${val}" ;;
            network)
                [[ "${val}" == private || "${val}" == host ]] || { _rz_conf_bad "${n}" network "private or host"; return 1; }
                RZ_NETWORK="${val}" ;;
            mounts)
                [[ -z "${val}" || "${val}" == kube ]] || { _rz_conf_bad "${n}" mounts "empty or kube"; return 1; }
                RZ_MOUNTS="${val}" ;;
            host_modules)
                [[ -z "${val}" || "${val}" =~ ^[a-z0-9_]+( +[a-z0-9_]+)*$ ]] || { _rz_conf_bad "${n}" host_modules "kernel module names separated by spaces"; return 1; }
                RZ_HOST_MODULES="${val}" ;;
            memory)
                [[ "${val}" =~ ^[1-9][0-9]*[mg]$ ]] || { _rz_conf_bad "${n}" memory "a size like 512m or 2g"; return 1; }
                RZ_MEMORY="${val}" ;;
            cpus)
                [[ "${val}" =~ ^([1-9][0-9]*|0)(\.[0-9]+)?$ && "${val}" != 0 ]] || { _rz_conf_bad "${n}" cpus "a number like 1 or 1.5"; return 1; }
                RZ_CPUS="${val}" ;;
            pids)
                [[ "${val}" =~ ^[1-9][0-9]*$ ]] || { _rz_conf_bad "${n}" pids "a whole number like 1024"; return 1; }
                RZ_PIDS="${val}" ;;
            *)
                rz_fail "box.conf line ${n}: unknown key '${key}'" "Allowed keys: name entry packages binaries caps network mounts host_modules memory cpus pids"
                return 1 ;;
        esac
    done < "${file}"
    [[ -n "${RZ_NAME}" ]]  || { rz_fail "box.conf: 'name' is missing" "Add a line like: name=nuke"; return 1; }
    [[ -n "${RZ_ENTRY}" ]] || { rz_fail "box.conf: 'entry' is missing" "Add a line like: entry=nuke.sh"; return 1; }
}
```

- [ ] **Step 5: Run the tests to see them pass**

Run: `bats tests/binaries.bats tests/conf.bats`
Expected: 8 tests, all `ok`.

- [ ] **Step 6: Lint and commit**

Run: `scripts/test.sh` (expected: `shellcheck OK`, all tests `ok`).

```bash
git add lib/binaries.sh lib/conf.sh tests/binaries.bats tests/conf.bats
git commit -m "feat(conf): parse and validate box.conf, pin kubectl and helm"
```

---

### Task 4: Runtime detection

**Files:**
- Create: `lib/runtime.sh`, `tests/runtime.bats`

**Interfaces:**
- Produces:
  - `rz_runtime_detect`: prints `$RZ_RUNTIME` if set, else `podman`, `docker` or `none`.
  - `rz_runtime_rootless <runtime>`: returns 0 when the runtime runs rootless.
  - `rz_runtime_install_hint [os_release_file]`: prints one install command for the host distro.

- [ ] **Step 1: Write the failing tests**

`tests/runtime.bats`:

```bash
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

@test "the install hint matches the host distro" {
    load helper; rz_load
    printf 'ID=fedora\n' > "${BATS_TEST_TMPDIR}/os-release"
    run rz_runtime_install_hint "${BATS_TEST_TMPDIR}/os-release"
    [ "$output" = "Install podman: sudo dnf install -y podman" ]
    printf 'ID=kali\nID_LIKE=debian\n' > "${BATS_TEST_TMPDIR}/os-release"
    run rz_runtime_install_hint "${BATS_TEST_TMPDIR}/os-release"
    [ "$output" = "Install podman: sudo apt install -y podman" ]
}
```

- [ ] **Step 2: Run them to see them fail**

Run: `bats tests/runtime.bats`
Expected: FAIL, `lib/runtime.sh: No such file or directory`.

- [ ] **Step 3: Write `lib/runtime.sh`**

```bash
#!/usr/bin/env bash
# lib/runtime.sh: find the container runtime and describe it. Source-only.

# rz_runtime_detect: podman first, then docker. RZ_RUNTIME forces a choice.
rz_runtime_detect() {
    if [[ -n "${RZ_RUNTIME:-}" ]]; then
        printf '%s\n' "${RZ_RUNTIME}"
    elif command -v podman >/dev/null 2>&1; then
        echo podman
    elif command -v docker >/dev/null 2>&1; then
        echo docker
    else
        echo none
    fi
}

# rz_runtime_rootless <runtime>: 0 when containers do not run as host root.
rz_runtime_rootless() {
    case "$1" in
        podman) [[ "$(podman info --format '{{.Host.Security.Rootless}}' 2>/dev/null)" == true ]] ;;
        docker) docker info --format '{{.SecurityOptions}}' 2>/dev/null | grep -q rootless ;;
        *)      return 1 ;;
    esac
}

# rz_runtime_install_hint [os_release]: one command to install podman.
rz_runtime_install_hint() {
    local osr="${1:-/etc/os-release}" ids=""
    # shellcheck source=/dev/null
    [[ -r "${osr}" ]] && ids="$(. "${osr}" 2>/dev/null; printf '%s %s' "${ID:-}" "${ID_LIKE:-}")"
    case " ${ids} " in
        *" fedora "*|*" rhel "*|*" centos "*) echo "Install podman: sudo dnf install -y podman" ;;
        *" debian "*|*" ubuntu "*)            echo "Install podman: sudo apt install -y podman" ;;
        *" arch "*)                           echo "Install podman: sudo pacman -S podman" ;;
        *" opensuse"*|*" suse "*)             echo "Install podman: sudo zypper install podman" ;;
        *)                                    echo "Install podman: https://podman.io/docs/installation" ;;
    esac
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `bats tests/runtime.bats`
Expected: 6 tests, all `ok`.

- [ ] **Step 5: Lint and commit**

Run: `scripts/test.sh`

```bash
git add lib/runtime.sh tests/runtime.bats
git commit -m "feat(runtime): detect podman or docker and give an install hint"
```

---

### Task 5: Host kernel module preflight

**Files:**
- Create: `lib/preflight.sh`, `tests/preflight.bats`

**Interfaces:**
- Consumes: `rz_warn` (Task 1).
- Produces:
  - `rz_preflight_missing_modules <sys_module_dir> [module...]`: prints missing modules one per line; returns 1 if any is missing.
  - `rz_preflight_report <toolkit_name> <module...>`: prints the `modprobe` and persistent `modules-load.d` commands on stderr.

- [ ] **Step 1: Write the failing tests**

`tests/preflight.bats`:

```bash
setup() {
    load helper
    rz_load
    SYS="${BATS_TEST_TMPDIR}/sys"
    mkdir -p "${SYS}/ip_tables" "${SYS}/xt_set"
}

@test "loaded modules are not reported" {
    run rz_preflight_missing_modules "${SYS}" ip_tables xt_set
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

@test "missing modules are listed one per line" {
    run rz_preflight_missing_modules "${SYS}" ip_tables sch_netem ip_set
    [ "$status" -eq 1 ]
    [ "${lines[0]}" = sch_netem ]
    [ "${lines[1]}" = ip_set ]
}

@test "no modules requested means nothing missing" {
    run rz_preflight_missing_modules "${SYS}"
    [ "$status" -eq 0 ]
}

@test "the report gives the modprobe and the persistent command" {
    run rz_preflight_report nuke sch_netem ip_set
    [[ "$output" == *"sudo modprobe -a sch_netem ip_set"* ]]
    [[ "$output" == *"printf '%s\n' sch_netem ip_set | sudo tee /etc/modules-load.d/redzone-nuke.conf"* ]]
}
```

- [ ] **Step 2: Run them to see them fail**

Run: `bats tests/preflight.bats`
Expected: FAIL, `rz_preflight_missing_modules: command not found`.

- [ ] **Step 3: Write `lib/preflight.sh`**

```bash
#!/usr/bin/env bash
# lib/preflight.sh: host checks a box cannot fix by itself. Source-only.
# A box shares the host kernel, so it can neither load nor ship kernel modules.

# rz_preflight_missing_modules <sys_module_dir> [module...]
rz_preflight_missing_modules() {
    local dir="$1" m rc=0
    shift
    for m in "$@"; do
        [[ -d "${dir}/${m}" ]] || { printf '%s\n' "${m}"; rc=1; }
    done
    return "${rc}"
}

# rz_preflight_report <toolkit_name> <module...>
rz_preflight_report() {
    local name="$1"
    shift
    rz_warn "${name} needs kernel modules that are not loaded on this machine: $*"
    rz_warn "A box cannot load them, it shares the host kernel. Load them now with:"
    printf '    sudo modprobe -a %s\n' "$*" >&2
    rz_warn "And to load them at every boot:"
    printf '    %s %s | sudo tee /etc/modules-load.d/redzone-%s.conf\n' "printf '%s\\n'" "$*" "${name}" >&2
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `bats tests/preflight.bats`
Expected: 4 tests, all `ok`.

- [ ] **Step 5: Lint and commit**

Run: `scripts/test.sh`

```bash
git add lib/preflight.sh tests/preflight.bats
git commit -m "feat(preflight): report missing host kernel modules with the fix"
```

---

### Task 6: Toolkit image layer

**Files:**
- Create: `lib/layer.sh`, `tests/layer.bats`

**Interfaces:**
- Consumes: `RZ_NAME RZ_PACKAGES RZ_BINARIES` (Task 3), `rz_binary_spec` (Task 3), `rz_fail`, `rz_info` (Task 1).
- Produces:
  - `rz_layer_containerfile <base_image> <arch>`: prints the layer recipe; returns 1 if a binary has no pinned build for the arch.
  - `rz_layer_tag <base_id> <recipe>`: prints `localhost/redzone-<name>:<12 hex chars>`.
  - `rz_layer_ensure <runtime> <base_image> <arch>`: builds the layer if missing; prints its tag on stdout.

- [ ] **Step 1: Write the failing tests**

`tests/layer.bats`:

```bash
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
```

- [ ] **Step 2: Run them to see them fail**

Run: `bats tests/layer.bats`
Expected: FAIL, `rz_layer_containerfile: command not found`.

- [ ] **Step 3: Write `lib/layer.sh`**

```bash
#!/usr/bin/env bash
# lib/layer.sh: the per-toolkit image, built once on top of the base. Source-only.

# rz_layer_containerfile <base_image> <arch>: print the layer recipe.
rz_layer_containerfile() {
    local base="$1" arch="$2" b spec url sha kind member
    printf 'FROM %s\nUSER root\n' "${base}"
    if [[ -n "${RZ_PACKAGES}" ]]; then
        printf 'RUN export DEBIAN_FRONTEND=noninteractive \\\n'
        printf ' && apt-get update \\\n'
        printf ' && apt-get install -y --no-install-recommends %s \\\n' "${RZ_PACKAGES}"
        printf ' && rm -rf /var/lib/apt/lists/*\n'
    fi
    for b in ${RZ_BINARIES}; do
        spec="$(rz_binary_spec "${b}" "${arch}")" \
            || { rz_fail "no pinned build of '${b}' for ${arch}" "Add it to lib/binaries.sh."; return 1; }
        read -r url sha kind member <<< "${spec}"
        if [[ "${kind}" == bin ]]; then
            printf 'RUN curl -fsSLo /tmp/%s %s \\\n' "${b}" "${url}"
            printf ' && echo "%s  /tmp/%s" | sha256sum -c - \\\n' "${sha}" "${b}"
            printf ' && install -m 0755 /tmp/%s /usr/local/bin/%s && rm -f /tmp/%s\n' "${b}" "${b}" "${b}"
        else
            printf 'RUN curl -fsSLo /tmp/%s.tgz %s \\\n' "${b}" "${url}"
            printf ' && echo "%s  /tmp/%s.tgz" | sha256sum -c - \\\n' "${sha}" "${b}"
            printf ' && tar -xzf /tmp/%s.tgz -C /tmp %s \\\n' "${b}" "${member}"
            printf ' && install -m 0755 /tmp/%s /usr/local/bin/%s \\\n' "${member}" "${b}"
            printf ' && rm -rf /tmp/%s.tgz /tmp/%s\n' "${b}" "${member%%/*}"
        fi
    done
    printf 'USER redzone\n'
}

# rz_layer_tag <base_id> <recipe>: same inputs, same tag; any change, new tag.
rz_layer_tag() {
    local hash
    hash="$(printf '%s\n%s\n' "$1" "$2" | sha256sum | cut -c1-12)"
    printf 'localhost/redzone-%s:%s\n' "${RZ_NAME}" "${hash}"
}

# rz_layer_ensure <runtime> <base_image> <arch>: build if missing, print the tag.
rz_layer_ensure() {
    local rt="$1" base="$2" arch="$3" base_id recipe tag ctx rc=0
    base_id="$("${rt}" image inspect --format '{{.Id}}' "${base}" 2>/dev/null)" \
        || { rz_fail "base image '${base}' is not available" "Build it with: image/build.sh"; return 1; }
    recipe="$(rz_layer_containerfile "${base}" "${arch}")" || return 1
    tag="$(rz_layer_tag "${base_id}" "${recipe}")"
    if ! "${rt}" image inspect "${tag}" >/dev/null 2>&1; then
        rz_info "Preparing the ${RZ_NAME} box (first run, one-time step)..."
        ctx="$(mktemp -d)"
        printf '%s\n' "${recipe}" > "${ctx}/Containerfile"
        if [[ -n "${RZ_DEBUG:-}" ]]; then
            "${rt}" build -t "${tag}" -f "${ctx}/Containerfile" "${ctx}" >&2 || rc=$?
        else
            "${rt}" build -q -t "${tag}" -f "${ctx}/Containerfile" "${ctx}" >/dev/null 2>&1 || rc=$?
        fi
        rm -rf "${ctx}"
        (( rc == 0 )) || { rz_fail "could not build the ${RZ_NAME} box" "Run again with RZ_DEBUG=1 to see the build output."; return 1; }
    fi
    printf '%s\n' "${tag}"
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `bats tests/layer.bats`
Expected: 6 tests, all `ok`.

- [ ] **Step 5: Lint and commit**

Run: `scripts/test.sh`

```bash
git add lib/layer.sh tests/layer.bats
git commit -m "feat(layer): build a cached per-toolkit image from box.conf"
```

---

### Task 7: Hardened run arguments

**Files:**
- Create: `lib/runargs.sh`, `tests/runargs.bats`

**Interfaces:**
- Consumes: `RZ_NAME RZ_ENTRY RZ_CAPS RZ_NETWORK RZ_MOUNTS RZ_MEMORY RZ_CPUS RZ_PIDS` (Task 3).
- Produces: `rz_run_args <runtime> <rootless:0|1> <image> <toolkit_dir> <data_dir> <tty:0|1>`: prints one runtime argument per line, starting with `run`, ending with `<image> bash /opt/toolkit/<entry>`.

- [ ] **Step 1: Write the failing tests**

`tests/runargs.bats`:

```bash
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
```

- [ ] **Step 2: Run them to see them fail**

Run: `bats tests/runargs.bats`
Expected: FAIL, `rz_run_args: command not found`.

- [ ] **Step 3: Write `lib/runargs.sh`**

```bash
#!/usr/bin/env bash
# lib/runargs.sh: the hardened runtime arguments for one toolkit run. Source-only.
# Every rule here maps to spec section 7. Never add --privileged.

# rz_run_args <runtime> <rootless:0|1> <image> <toolkit_dir> <data_dir> <tty:0|1>
rz_run_args() {
    local rt="$1" rootless="$2" image="$3" tk="$4" data="$5" tty="$6" cap
    local -a a=(run --rm -i)
    (( tty )) && a+=(-t)
    a+=(--name "redzone-${RZ_NAME}-$$"
        --cap-drop=ALL
        --security-opt=no-new-privileges
        --read-only
        --tmpfs /tmp:rw,nosuid,nodev,size=512m
        --memory "${RZ_MEMORY}" --cpus "${RZ_CPUS}" --pids-limit "${RZ_PIDS}"
        -e HOME=/tmp -e LANG=C.UTF-8 -e REDZONE=1 -e REDZONE_DATA=/data
        -v "${tk}:/opt/toolkit:ro,z"
        -v "${data}:/data:rw,z"
        -w /data)
    if [[ "${rt}" == podman && "${rootless}" == 1 ]]; then
        a+=(--userns=keep-id:uid=1000,gid=1000 --user 1000:1000)
    else
        a+=(--user "$(id -u):$(id -g)")
    fi
    for cap in ${RZ_CAPS}; do
        a+=(--cap-add "${cap}")
    done
    if [[ "${RZ_NETWORK}" == host ]]; then
        a+=(--network host)
    else
        a+=(--hostname "redzone-${RZ_NAME}")
    fi
    if [[ " ${RZ_MOUNTS} " == *" kube "* ]]; then
        a+=(-v "${HOME}/.kube:/run/redzone/kube:ro,z" -e KUBECONFIG=/run/redzone/kube/config)
    fi
    a+=("${image}" bash "/opt/toolkit/${RZ_ENTRY}")
    printf '%s\n' "${a[@]}"
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `bats tests/runargs.bats`
Expected: 9 tests, all `ok`.

- [ ] **Step 5: Lint and commit**

Run: `scripts/test.sh`

```bash
git add lib/runargs.sh tests/runargs.bats
git commit -m "feat(runargs): hardened, least-privilege run arguments"
```

---

### Task 8: The `redzone run` command

**Files:**
- Create: `lib/run.sh`, `tests/run.bats`

**Interfaces:**
- Consumes: every function from Tasks 1 to 7.
- Produces: `rz_cmd_run <toolkit_dir>`: validates, builds if needed, then `exec`s the runtime. Honors `RZ_RUNTIME`, `RZ_BASE_IMAGE` (default `localhost/redzone-base:dev`), `RZ_SYS_MODULE_DIR` (default `/sys/module`), `XDG_DATA_HOME`.

- [ ] **Step 1: Write the failing tests**

`tests/run.bats` uses a fake `podman` that records its arguments, so the whole flow runs without containers.

```bash
setup() {
    load helper
    STUB="${BATS_TEST_TMPDIR}/bin"
    LOG="${BATS_TEST_TMPDIR}/podman.log"
    TK="${BATS_TEST_TMPDIR}/toolkit"
    mkdir -p "${STUB}" "${TK}" "${BATS_TEST_TMPDIR}/sys/ip_tables" "${BATS_TEST_TMPDIR}/home/.kube"
    cat > "${STUB}/podman" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${STUB_LOG}"
case "$1" in
    info)  echo true ;;
    image) if [[ "$*" == *localhost/redzone-demo* && -n "${STUB_NO_LAYER:-}" ]]; then exit 1; fi
           echo sha256:stub ;;
esac
exit 0
EOF
    chmod +x "${STUB}/podman"
    printf 'name=demo\nentry=run.sh\ncaps=NET_RAW\nhost_modules=ip_tables\n' > "${TK}/box.conf"
    printf '#!/usr/bin/env bash\necho hi\n' > "${TK}/run.sh"
}

redzone() {
    run env PATH="${STUB}:/usr/bin:/bin" RZ_RUNTIME=podman STUB_LOG="${LOG}" \
        HOME="${BATS_TEST_TMPDIR}/home" XDG_DATA_HOME="${BATS_TEST_TMPDIR}/data" \
        RZ_SYS_MODULE_DIR="${BATS_TEST_TMPDIR}/sys" STUB_NO_LAYER="${STUB_NO_LAYER:-}" \
        "${RZ_ROOT}/redzone" run "$@"
}

@test "run starts a hardened box for the toolkit" {
    redzone "${TK}"
    [ "$status" -eq 0 ]
    grep -q -- '^run --rm -i ' "${LOG}"
    grep -q -- '--cap-drop=ALL' "${LOG}"
    grep -q -- '--cap-add NET_RAW' "${LOG}"
    grep -q -- 'localhost/redzone-demo:[0-9a-f]\{12\} bash /opt/toolkit/run.sh$' "${LOG}"
    [ -d "${BATS_TEST_TMPDIR}/data/redzone/demo" ]
}

@test "the layer is built only when it is missing" {
    redzone "${TK}"
    not grep -q '^build ' "${LOG}"
    STUB_NO_LAYER=1 redzone "${TK}"
    grep -q '^build -q -t localhost/redzone-demo:' "${LOG}"
}

@test "a missing toolkit folder fails with a fix" {
    redzone "${BATS_TEST_TMPDIR}/nope"
    [ "$status" -eq 1 ]
    [[ "$output" == *"toolkit folder not found"* ]]
}

@test "a missing entry script fails with a fix" {
    rm "${TK}/run.sh"
    redzone "${TK}"
    [ "$status" -eq 1 ]
    [[ "$output" == *"entry script not found: run.sh"* ]]
}

@test "missing kernel modules stop a non-interactive run" {
    printf 'host_modules=ip_tables sch_netem\n' >> "${TK}/box.conf"
    sed -i '/^host_modules=ip_tables$/d' "${TK}/box.conf"
    redzone "${TK}"
    [ "$status" -eq 1 ]
    [[ "$output" == *"sudo modprobe -a sch_netem"* ]]
    not grep -q '^run ' "${LOG}"
}

@test "the kube mount needs ~/.kube on the host" {
    printf 'mounts=kube\n' >> "${TK}/box.conf"
    rm -rf "${BATS_TEST_TMPDIR}/home/.kube"
    redzone "${TK}"
    [ "$status" -eq 1 ]
    [[ "$output" == *".kube not found"* ]]
}
```

- [ ] **Step 2: Run them to see them fail**

Run: `bats tests/run.bats`
Expected: FAIL, `rz_cmd_run: command not found`.

- [ ] **Step 3: Write `lib/run.sh`**

```bash
#!/usr/bin/env bash
# lib/run.sh: `redzone run`, the whole launch flow (spec section 5). Source-only.

# rz_cmd_run <toolkit_dir>
rz_cmd_run() {
    local tk rt rootless=0 arch base layer data tty=0
    local -a mods=() missing=() args=()

    [[ -n "${1:-}" ]] || { rz_fail "no toolkit folder given" "Usage: redzone run <toolkit_dir>"; return 1; }
    tk="$(cd -- "$1" 2>/dev/null && pwd -P)" \
        || { rz_fail "toolkit folder not found: $1" "Check the path and try again."; return 1; }
    rz_conf_load "${tk}/box.conf" || return 1
    [[ -f "${tk}/${RZ_ENTRY}" ]] \
        || { rz_fail "entry script not found: ${RZ_ENTRY}" "Fix 'entry' in ${tk}/box.conf."; return 1; }
    if [[ " ${RZ_MOUNTS} " == *" kube "* && ! -d "${HOME}/.kube" ]]; then
        rz_fail "${HOME}/.kube not found, ${RZ_NAME} needs cluster access" "Create a cluster or copy a kubeconfig to ~/.kube/config."
        return 1
    fi

    rt="$(rz_runtime_detect)"
    [[ "${rt}" != none ]] || { rz_fail "no container runtime found" "$(rz_runtime_install_hint)"; return 1; }
    if rz_runtime_rootless "${rt}"; then
        rootless=1
    else
        rz_warn "${rt} runs as root: controlling a box is close to being root on this machine. Prefer rootless podman."
    fi

    read -ra mods <<< "${RZ_HOST_MODULES}"
    mapfile -t missing < <(rz_preflight_missing_modules "${RZ_SYS_MODULE_DIR:-/sys/module}" "${mods[@]}" || true)
    if (( ${#missing[@]} )); then
        rz_preflight_report "${RZ_NAME}" "${missing[@]}"
        rz_confirm "Continue without them?" || return 1
    fi

    arch="$(rz_host_arch)" || { rz_fail "unsupported CPU: $(uname -m)" "RedZone supports x86_64 and aarch64."; return 1; }
    base="${RZ_BASE_IMAGE:-localhost/redzone-base:dev}"
    layer="$(rz_layer_ensure "${rt}" "${base}" "${arch}")" || return 1

    data="${XDG_DATA_HOME:-${HOME}/.local/share}/redzone/${RZ_NAME}"
    mkdir -p "${data}"
    [[ -t 0 && -t 1 ]] && tty=1
    mapfile -t args < <(rz_run_args "${rt}" "${rootless}" "${layer}" "${tk}" "${data}" "${tty}")
    rz_ok "Entering the ${RZ_NAME} box (${rt}). Data: ${data}"
    exec "${rt}" "${args[@]}"
}
```

- [ ] **Step 4: Run the tests to see them pass**

Run: `bats tests/run.bats`
Expected: 6 tests, all `ok`.

- [ ] **Step 5: Run the whole suite, lint and commit**

Run: `scripts/test.sh`
Expected: `shellcheck OK`, every unit test `ok`, integration tests `skipped`.

```bash
git add lib/run.sh tests/run.bats
git commit -m "feat(run): launch a toolkit in a fresh hardened box"
```

---

### Task 9: In-box security tests

**Files:**
- Create: `tests/fixtures/sec-toolkit/box.conf`, `tests/fixtures/sec-toolkit/checks.sh`, `tests/security.bats`
- Modify: `.github/workflows/ci.yml` (integration step runs `security.bats` too)

**Interfaces:**
- Consumes: `redzone run` (Task 8), `localhost/redzone-base:dev` (Task 2).
- Produces: a fake toolkit that prints one `PASS`/`FAIL` line per hardening rule and exits non-zero on any failure.

- [ ] **Step 1: Write the fixture toolkit**

`tests/fixtures/sec-toolkit/box.conf`:

```ini
# A fake toolkit that checks the box from the inside.
name=rz-sectest
entry=checks.sh
caps=NET_RAW
```

`tests/fixtures/sec-toolkit/checks.sh`:

```bash
#!/usr/bin/env bash
# Runs INSIDE a RedZone box: one PASS/FAIL line per hardening rule (spec section 7).
# The checks are single-quoted on purpose: eval runs them inside check().
# shellcheck disable=SC2016
fail=0
check() {
    if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fail=1; fi
}

check "not root"              '[[ "$(id -u)" != 0 ]]'
check "no new privileges"     'grep -q "^NoNewPrivs:[[:space:]]*1$" /proc/self/status'
check "only NET_RAW"          'grep -q "^CapEff:[[:space:]]*0000000000002000$" /proc/self/status'
check "root fs read-only"     '! touch /etc/rz-probe 2>/dev/null'
check "toolkit read-only"     '! touch /opt/toolkit/rz-probe 2>/dev/null'
check "data writable"         'touch /data/rz-probe && rm -f /data/rz-probe'
check "home is tmp"           '[[ "${HOME}" == /tmp ]] && touch /tmp/rz-probe'
check "host homes hidden"     '[[ "$(ls -A /home)" == redzone ]]'
check "UTF-8 width"           's="─"; [[ ${#s} -eq 1 ]]'
exit "${fail}"
```

Then: `chmod +x tests/fixtures/sec-toolkit/checks.sh`

- [ ] **Step 2: Write the integration test**

`tests/security.bats`:

```bash
setup() { load helper; }

@test "a RedZone box enforces every hardening rule" {
    rz_it
    run "${RZ_ROOT}/redzone" run "${RZ_ROOT}/tests/fixtures/sec-toolkit"
    echo "${output}"
    [ "$status" -eq 0 ]
    [[ "$output" != *FAIL* ]]
    [[ "$output" == *"PASS UTF-8 width"* ]]
}
```

- [ ] **Step 3: Run it**

Run: `image/build.sh && RZ_IT=1 bats tests/security.bats`
Expected: 1 test `ok`. On failure, the printed `FAIL` line names the broken rule: fix `lib/runargs.sh` or `image/Containerfile`, never the check.

- [ ] **Step 4: Run it in CI**

In `.github/workflows/ci.yml`, change the last step of the `integration` job to:

```yaml
      - name: Integration tests
        run: bats tests/image.bats tests/security.bats
```

- [ ] **Step 5: Lint and commit**

Run: `scripts/test.sh`

```bash
git add tests/fixtures/sec-toolkit tests/security.bats .github/workflows/ci.yml
git commit -m "test(security): check every hardening rule from inside a real box"
```

---

### Task 10: README

**Files:**
- Create: `README.md`

- [ ] **Step 1: Write `README.md`**

````markdown
# RedZone

RedZone runs the WhiteMuush toolkits in a fresh, hardened Debian box, on any Linux distro.

- One shared Debian 13 base, the same for every toolkit.
- A new box at every run, removed when the toolkit exits.
- Least privilege: non-root user, no added rights unless the toolkit declares them, read-only system.
- Your data stays on your machine, in `~/.local/share/redzone/<toolkit>/`.

## Requirements

- Linux, x86_64 or aarch64.
- podman (recommended, rootless) or docker.

## Quick start (local build)

```bash
image/build.sh                  # build the base image once
./redzone run ~/path/to/Nuke    # run a toolkit that has a box.conf
```

## box.conf

Each toolkit declares what it needs at its root:

```ini
name=nuke
entry=nuke.sh
packages=iproute2 stress-ng
binaries=kubectl helm
caps=
network=host
mounts=kube
host_modules=ip_tables sch_netem
memory=2g
cpus=2
pids=1024
```

Only `name` and `entry` are required. Allowed capabilities: `NET_RAW`, `NET_ADMIN`, `NET_BIND_SERVICE`.

## Security model

See `docs/superpowers/specs/2026-11-24-redzone-design.md`, sections 6 and 7.
A box shares the host kernel. For full isolation, run the toolkits in a VM.

## Development

```bash
scripts/test.sh                                         # lint + unit tests
image/build.sh && RZ_IT=1 bats tests/image.bats tests/security.bats   # integration
```
````

- [ ] **Step 2: Commit**

```bash
git add README.md
git commit -m "docs: README with quick start, box.conf and security model"
```

---

## Self-review notes

- Spec coverage for Plan 1: sections 4.1 (repo layout), 4.2 (base image), 4.4 (`box.conf` except `apt_repos`), 5 steps 1, 4, 5, 6, 7 and Data, 7 (hardening), 8 (two-line errors), 9 items 1 and 2. Sections 4.3, 5 steps 2 and 3, 6, and toolkit updates belong to Plan 2. Section 10 and old box cleanup belong to Plans 3 and 4.
- The docker capability gap is visible in CI from Task 9 on (`continue-on-error` on the docker job) and is settled in Plan 3.
