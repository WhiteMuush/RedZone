# RedZone

RedZone runs any toolkit or script in a fresh, hardened Debian box, on any Linux distro.

- One shared Debian 13 base, the same for every toolkit.
- A new box at every run, removed when the toolkit exits.
- Least privilege: non-root user, no added rights unless the toolkit declares them, read-only system.
- Your data stays on your machine, in `~/.local/share/redzone/<toolkit>/`.

## Requirements

- Linux, x86_64 or aarch64.
- podman (recommended, rootless) or docker.

## Install

```bash
curl -fsSL https://github.com/WhiteMuush/RedZone/releases/latest/download/install.sh | bash
```

The installer checks your machine and finds podman or docker. It downloads the release archive and refuses it if its SHA-256 differs from the one pinned in the installer. It then builds the base image (one-time, a few minutes) and links `redzone` into `~/.local/bin`. Run the same command again to update. Prefer to read it first? Download `install.sh` from the [latest release](https://github.com/WhiteMuush/RedZone/releases/latest), read it, then run `bash install.sh`.

Then, once per toolkit, from its folder:

```bash
cd ~/path/to/Nuke && redzone run .   # runs it and registers its call_name
redzone nuke                          # afterwards, from any folder
```

## Quick start (local build)

```bash
image/build.sh                  # build the base image once
scripts/install.sh              # link redzone into ~/.local/bin
redzone run ~/path/to/Nuke      # run a toolkit that has a box.conf, from any folder
redzone nuke                    # afterwards: run it by its call_name, from any folder
```

The command is a link to this clone, so `git pull` updates it. Remove it with `scripts/install.sh --uninstall`.

## box.conf

Each toolkit declares what it needs at its root:

```ini
name=nuke
call_name=nuke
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

Only `name` and `entry` are required. `call_name` defaults to `name`: the first run by path (`cd <toolkit> && redzone run .`) registers it in `~/.config/redzone/toolkits`, then `redzone <call_name>` works from any folder. Allowed capabilities: `NET_RAW`, `NET_ADMIN`, `NET_BIND_SERVICE`.

## Security model

See `docs/superpowers/specs/2026-11-24-redzone-design.md`, sections 6 and 7.
A box shares the host kernel. For full isolation, run them in a VM.
With docker, a box that declares caps starts as root with only SETUID, SETGID and SETPCAP, then `setpriv` drops to your user with the declared caps. Rootless podman needs no such step.

## Development

```bash
scripts/test.sh                                         # lint + unit tests
scripts/release.sh publish 0.2.0                        # after tagging v0.2.0: archive + install.sh on GitHub
image/build.sh && RZ_IT=1 bats tests/image.bats tests/security.bats   # integration
```
