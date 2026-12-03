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

The installer checks your machine and finds podman or docker. It downloads the release archive and refuses it if its SHA-256 differs from the one pinned in the installer. It then builds the base image (about 750 MB of disk, one-time, a few minutes; see [Disk space](#disk-space)) and links `redzone` into `~/.local/bin`. Prefer to read it first? Download `install.sh` from the [latest release](https://github.com/WhiteMuush/RedZone/releases/latest), read it, then run `bash install.sh`.

**Update.** `redzone version` tells you when a newer release exists, and `redzone update` installs it with the same SHA-256 check, then deletes the previous release folder. Old images stay until `redzone clean`. These two commands are the only ones that contact GitHub: running a toolkit never does. Set `RZ_NO_UPDATE_CHECK=1` to keep `redzone version` offline.

**Shell setup.** For zsh and bash, the installer adds a block marked `# >>> redzone >>>` at the end of `~/.zshrc` (or `$ZDOTDIR/.zshrc`) or `~/.bashrc`, following `$SHELL`. It puts `~/.local/bin` on the PATH when needed and turns on Tab completion: `redzone <Tab>` offers the commands and your toolkits. Open a new terminal afterwards. Running the installer again keeps a single block, `--uninstall` removes it, and `RZ_NO_RC=1` leaves your rc file alone. Other shells: add the PATH line yourself; completion exists for zsh and bash only (`redzone completion zsh`).

Then, once per toolkit, from its folder:

```bash
cd ~/path/to/Nuke && redzone run .   # runs it and registers its call_name
redzone nuke                          # afterwards, from any folder
```

## Disk space

RedZone builds its images on your machine, once, and reuses them. Plan for **about 750 MB** for the shared base, plus one image per toolkit you run: **about 2.5 GB** with the five WhiteMuush toolkits.

| Image | Disk | What takes the space |
|---|---|---|
| Base, shared by every toolkit | 750 MB | Debian 13 slim (80 MB), the Go toolchain (280 MB) and the C build tools (260 MB) that toolkits use to compile their tools, plus git, curl and Python |
| Nuke | +370 MB | kubectl (60 MB) and helm (64 MB); stress-ng pulls LLVM and Mesa (190 MB) for its GPU stressors |
| sandevistan | +855 MB | hashcat and its CPU OpenCL runtime (pocl, LLVM, Clang: 340 MB), then hydra, john, sqlmap, recon-ng and the scanners |
| Kraken | +41 MB | nmap and its scripts |
| Ghostline | +184 MB | Samba and LDAP clients, impacket, ICU (36 MB) |
| FeedYourSpider | +255 MB | tshark and the Wireshark libraries (126 MB), whatweb (Ruby) |

Measured on x86_64 in December 2026: sizes move with Debian package updates.

**Old images stay behind.** When an update changes the base image or a `box.conf`, RedZone builds a new image under a new tag and keeps the old one. On a machine that updates or rebuilds often, these leftovers can grow to several GB. To see them:

```bash
redzone ps     # boxes running now
redzone list   # known toolkits: image built, outdated or absent, and data size
redzone df     # every RedZone image (base, current, old), each data folder, and a total
```

`df` marks the leftovers as `old`. To reclaim them:

```bash
redzone clean                  # old images and untagged RedZone leftovers; current images stay
redzone clean --all            # every RedZone image, rebuilt on the next run
redzone remove nuke            # forget a toolkit and remove its images
redzone remove nuke --data     # same, and delete its data folder
```

Each command lists what goes and its size, then asks. Without a terminal (scripts, CI) add `--yes`. Your toolkit data is never deleted unless you pass `--data`, and RedZone only touches its own images: `localhost/redzone-*`, and untagged images carrying the label `org.whitemuush.redzone=1`.

### Where RedZone keeps things

| What | Where | Removed by |
|---|---|---|
| The `redzone` command (a link) | `~/.local/bin/redzone` | `uninstall` |
| Shell setup (PATH, Tab completion) | the `# >>> redzone >>>` block in `~/.zshrc` or `~/.bashrc` | `uninstall` |
| Registered toolkits | `~/.config/redzone/toolkits` | `remove`, `uninstall` |
| Downloaded releases | `~/.local/share/redzone/app/<version>` | `update` (the previous one), `uninstall` |
| Images | `localhost/redzone-*` in podman or docker | `clean`, `remove`, `uninstall` |
| Your toolkit outputs | `~/.local/share/redzone/<toolkit>` | `remove --data`, `uninstall --purge` |

To remove RedZone completely:

```bash
redzone uninstall           # everything above except your toolkit outputs
redzone uninstall --purge   # your toolkit outputs too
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
pipx=impacket==0.13.1 git+https://github.com/Pennyw0rth/NetExec@v1.5.1
caps=
network=host
mounts=kube
host_modules=ip_tables sch_netem
memory=2g
cpus=2
pids=1024
```

Only `name` and `entry` are required. `call_name` defaults to `name`: the first run by path (`cd <toolkit> && redzone run .`) registers it in `~/.config/redzone/toolkits`, then `redzone <call_name>` works from any folder. Allowed capabilities: `NET_RAW`, `NET_ADMIN`, `NET_BIND_SERVICE`.

Where a tool comes from:

- `packages`: Debian packages, installed with apt.
- `binaries`: tools not in Debian, downloaded at a version and SHA-256 pinned in `lib/binaries.sh`. A single file goes to `/usr/local/bin`; a zip archive (`subfinder`) is unpacked with python3; a script tool such as `nikto` is kept whole in `/opt/<name>` and linked into the PATH. Its interpreter goes in `packages`.
- `pipx`: Python tools not in Debian. Each one gets its own virtual environment, away from the system Python. The version is required: `name==version` from PyPI, or `git+https://host/repo@tag` (a tag or a commit). A tool that fails to install stops the build.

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

## License

[MIT](LICENSE)
