# RedZone: design

Date: 2026-11-24
Status: draft, waiting for review

## 1. Goal

RedZone is a box manager for any toolkit or script. The WhiteMuush toolkits are its first users.

A user clones a toolkit and runs `./kraken.sh`: the toolkit runs directly on their machine. A user who wants isolation installs RedZone separately and runs `redzone kraken`: whatever their Linux distro, the toolkit then runs inside a hardened Debian box, with nothing to understand about containers.

> Revised 2026-12-02: toolkits stay native by default and never install or ask for RedZone. RedZone is a separate opt-in.

It replaces the `lib/compat.sh` file that is copy-pasted, and already diverging, across four toolkits.

### Why this project exists

On 2026-11-24, running Nuke on Fedora inside its current box failed in five different ways:

1. No UTF-8 locale, so every menu was misaligned.
2. Sessions stored inside the box, invisible from the host.
3. `kubectl` and `helm` missing, because `install.sh` never runs in the box.
4. `~/.kube` not mounted, so no cluster access.
5. Kernel modules needed by Chaos Mesh not loaded on the host, and nothing told the user.

Every one of them comes from the same cause: the box is an empty `debian:stable-slim` filled by hand, and nobody tests the real path (non-Debian host, box, real target).

## 2. Scope

### In v1

- The RedZone manager and its signed base image.
- Five toolkits wired to it: Kraken, Ghostline, sandevistan, Nuke, FeedYourSpider.
- Linux hosts, with podman (preferred) or docker.

### Later

- Medusa.
- An optional "bring your own VPN" mode for operator anonymity.
- macOS hosts (podman machine or Docker Desktop).

### Out of scope

- Bull. It creates virtual machines and needs host virtualization (KVM, libvirt). It stays on the host. A VM is also the right answer for users who want stronger isolation than a container.
- Gardik. It is a web service with its own Dockerfile and compose file.

## 3. Decisions taken during brainstorming

| Topic | Decision |
|---|---|
| Users | Public users of the toolkits, not only the author. |
| Where toolkits run | Natively by default. In a box only when the user runs them through RedZone, installed separately (revised 2026-12-02). |
| Package manager | `apt` only, inside the box. The host package manager is never used. |
| Box model | One shared, signed Debian base image. A fresh box per run (approach B). |
| Delivery | Base image and manager published on GitHub, fetched at launch. |
| Updates | Checked at every launch. The user is always asked before installing. |
| Toolkit tools | Each toolkit declares its packages; they are added on top of the base. |
| "Hidden" | Protect the user and their PC locally. Operator anonymity (VPN) comes later. |
| Distrobox | Rejected: it shares the whole home directory and is not a security boundary. |

## 4. Architecture

Four pieces.

### 4.1 The RedZone repository

- `image/Containerfile`: recipe of the base image.
- `redzone`: the manager, a Bash script.
- `bootstrap/redzone-bootstrap.sh`: RedZone's own installer, run by the user (see 4.4). Toolkits do not embed it.
- `tests/`: bats unit tests, in-box security tests, end-to-end tests.

### 4.2 The base image

Published as `ghcr.io/whitemuush/redzone-base`.

Content, and nothing else:

- Debian stable slim, pinned by digest.
- `LANG=C.UTF-8`.
- Runtimes and build tools for the languages the toolkits use or will use: Bash, Python 3 with pipx, a C toolchain, Go.
- `git`, `curl`, `ca-certificates`.
- A non-root user `redzone` (UID 1000), set as the default user. (`operator` cannot be used: Debian already ships a system group with that name.)

Build tools stay in the image on purpose: toolkits will compile C and Go code. This is a trade-off against image size, accepted because it makes "it just works" possible.

### 4.3 GitHub Actions pipeline

On every change to `image/` and every Monday:

1. Build the base image.
2. Scan it with Trivy. Any HIGH or CRITICAL vulnerability with a fix available blocks the release.
3. Generate an SBOM (CycloneDX) and publish it with the release.
4. Sign the image with cosign, keyless, through GitHub OIDC.
5. Publish it to ghcr.io with a version tag.

The manager itself is released the same way: a GitHub release whose files are signed with cosign keyless.

### 4.4 Inside each toolkit

One file, `box.conf`. The toolkit never calls RedZone: the entry point (`kraken.sh`) always runs natively.

**`redzone-bootstrap.sh`** is not in the toolkits (revised 2026-12-02). It is RedZone's own installer, about 50 lines, that the user runs once. It:

- holds the expected RedZone repository and signing identity, written in the file itself;
- downloads the manager, verifies it (see section 6), and installs it;
- is the trust anchor: everything else is verified from what it pins.

**`box.conf`**, which declares what the toolkit needs:

```ini
name=nuke
entry=nuke.sh
packages=iproute2 stress-ng
binaries=kubectl helm
caps=
network=host
mounts=kube
host_modules=ip_tables iptable_filter iptable_mangle iptable_nat ip_set ip_set_hash_ip ip_set_hash_net ip_set_hash_netport xt_set sch_netem
memory=2g
cpus=2
```

- `packages`: Debian packages, installed with `apt`.
- `binaries`: tools that are not in Debian (`kubectl`, `helm`). The manager installs them from a list of known tools, each pinned to a version and a SHA-256 checksum.
- `pipx` (issue #35, replaces the planned `apt_repos`): Python tools that Debian does not package, each in its own virtual environment under `/opt/pipx`, at a pinned version (`name==version` or `git+https://host/repo@tag`). No Kali repository: mixing Kali and Debian packages can replace Debian libraries and changes every day. It stays a last resort for a tool that cannot be installed this way.
- `caps`: Linux capabilities to add, for example `NET_RAW NET_ADMIN` for Kraken. Empty means none.
- `network`: `private` (default) or `host`.
- `mounts`: optional host folders. Only `kube` exists in v1: `~/.kube`, read-only, mounted at `/run/redzone/kube` with `KUBECONFIG` pointing to it.
- `host_modules`: kernel modules the host must have loaded.
- `memory`, `cpus`, `pids`: resource limits. Defaults: `2g`, `2` and `1024`.

## 5. Launch flow

When the user runs `./kraken.sh`:

1. **Runtime check.** Find podman, else docker. If neither exists, print the install command for the detected host distro and stop.
2. **Update check.** Ask GitHub for the latest manager, base image and toolkit versions, with a 3-second timeout.
   - Offline or timeout: continue with what is installed.
   - Newer version: ask `Update available (v1.3), install? [Y/n]`.
3. **Verification.** Every download is verified before use (section 6). A failure keeps the current version and says why.
4. **Toolkit layer.** On first run, or when `box.conf` or the base image changed, build a local image `redzone-<toolkit>` on top of the base, with the declared packages and binaries. Cached afterwards.
5. **Host preflight.** Check `host_modules` against `/sys/module`. For each missing module, print the exact `modprobe` command and the file to add under `/etc/modules-load.d/`. The manager never runs `sudo` itself.
6. **Run.** Start a fresh box with the options in section 7.
7. **Exit.** The box is removed (`--rm`). Data stays on the host.

### Data

Each toolkit gets `~/.local/share/redzone/<toolkit>/` on the host, mounted at `/data` in the box. Sessions, outputs and reports live there. Toolkits must write only under `/data` (Nuke: `NUKE_HOME=/data`).

### Toolkit updates

A toolkit release is a GitHub release with a signed source archive and a signed file recording the release commit SHA.

- Toolkit folder installed from an archive: updating replaces the folder with the verified archive.
- Toolkit folder that is a git clone: the manager fetches the release tag and checks it out only if the tag points to the commit recorded in the signed file.
- A git clone with uncommitted changes is never touched: the manager warns and skips the toolkit update.

## 6. Update security

- The bootstrap downloads a pinned `cosign` binary and checks its SHA-256 against the value written in the bootstrap.
- Images are verified with `cosign verify`, and release files with `cosign verify-blob`. Both check the exact expected identity: repository `WhiteMuush/<repo>`, its release workflow, issuer `https://token.actions.githubusercontent.com`.
- Images are pulled and run by digest, never by a moving tag.
- If verification fails or cannot run, the update is refused (fail closed).
- A valid signature proves who built an artifact, not that it is safe. Protecting the GitHub account (2FA, protected `main`, required reviews on release workflows) is part of the security model and is documented for the author.

## 7. Box hardening

Every run uses:

- user `redzone` (UID 1000), never root; `HOME=/tmp` and working directory `/data`;
- `--cap-drop=ALL`, then only the `caps` from `box.conf`;
- `--security-opt=no-new-privileges`;
- `--read-only`, with `/tmp` as tmpfs and `/data` as the only writable mount;
- the toolkit folder mounted read-only at `/opt/toolkit`;
- no home directory, no host socket, no `--privileged`, ever;
- default seccomp and SELinux/AppArmor profiles, never disabled;
- `--memory`, `--cpus`, `--pids-limit` from `box.conf` (`memory`, `cpus`, `pids`);
- `--network=private` unless `box.conf` asks for `host`;
- podman rootless with `--userns=keep-id:uid=1000,gid=1000`, so files in `/data` belong to the user; other runtimes use `--user <host uid>:<host gid>`.

### Docker

Docker in its classic rootful mode gives root-equivalent access to anyone who controls a container. With rootful docker, the manager prints a warning and recommends podman or rootless docker. It still runs, with the same options.

### Known limit

A container shares the host kernel. A kernel vulnerability can allow an escape. Users who need full isolation should run the toolkits in a VM (Bull).

### Capabilities for a non-root user (spike, 2026-11-24)

Checked on Fedora 45, rootless podman, Debian 13 image, user UID 1000, `--cap-drop=ALL --cap-add NET_RAW --cap-add NET_ADMIN --security-opt=no-new-privileges --read-only`:

- `CapEff` and `CapAmb` are both `0x3000` (NET_ADMIN + NET_RAW, nothing else).
- `nmap --privileged -sS` works with the plain Debian binary. No `setcap` is needed.

Still open: docker. Docker may not put added capabilities in the ambient set for a non-root user. The CI integration job runs the security tests on docker too, marked as a known gap until plan 3 settles it.

## 8. Error handling

- Every failure prints one line with the cause and one line with the fix.
- No runtime, a missing module, a refused signature, a failed build: each has its own message.
- The manager never leaves a box running behind it.
- Old `pentest-<toolkit>` boxes from `compat.sh` are detected; the manager offers to remove them once.

## 9. Testing

1. **Unit tests (bats), on every change.** `box.conf` parsing; generated run options (never `--privileged`, always `--cap-drop=ALL`, always `--read-only`); update decision; a bad signature is refused.
2. **Security tests inside a real box.** Not root; `CapEff` equals the declared caps; writing outside `/data` and `/tmp` fails; `$HOME` of the host is not visible; `no-new-privileges` is set.
3. **End-to-end in GitHub Actions, on every release.** With podman and with docker: Nuke launched through RedZone against a kind cluster, with a real fault; a tampered image is refused.
4. **Fedora check before every release.** GitHub runners are Ubuntu only, so a short manual checklist runs on a Fedora host.

## 10. Migration of existing toolkits

For each of the five v1 toolkits (revised 2026-12-02):

1. Add `box.conf`, with a `call_name`, and a RedZone section at the bottom of the README: what RedZone is, and that without it the toolkit runs on the machine. Done 2026-12-02.
2. Remove `lib/compat.sh`: the entry script never offers a box. Done 2026-12-02. The native install logic stays.
3. Keep every write path inside `/data` when run in a box: relative paths, or `${REDZONE_DATA:-$HOME}` for home-based ones. Done for sandevistan and FeedYourSpider; Nuke's `NUKE_HOME` remains.
4. Add the toolkit to the RedZone end-to-end tests.

Nuke goes first, as the pilot: it is the most demanding (cluster access, kernel modules, Chaos Mesh).
