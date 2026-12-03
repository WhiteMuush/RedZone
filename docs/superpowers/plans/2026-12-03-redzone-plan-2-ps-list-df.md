# RedZone plan 2: ps, list and df (issue #34)

Goal: let the user see what RedZone runs, knows and stores, without reading podman or docker output.

First of three PRs for the management commands. Deletions (clean, remove, uninstall) come in the next two.

## Commands

- `redzone ps`: running boxes, matched by the container name prefix `redzone-`.
- `redzone list`: every registered toolkit: call name, folder, image state, data size.
  - Image state: `built` (the current tag exists), `outdated` (only older tags exist), `absent`, `no base` (base image missing), `folder missing`, `bad box.conf`.
- `redzone df`: base image, each toolkit image (current or old), data folders, and a total.
  - Toolkit images are built on the base, so the total counts the base once and each toolkit image minus the base size. It is an estimate, shown with `~`.

## Design

- New `lib/manage.sh`. Pure bash plus the runtime CLI: no `column` or `numfmt`, so it works in minimal images.
- Sizes come from `image inspect --format '{{.Size}}'` (bytes on podman and docker) and `du -sk`.
- The current tag of a toolkit is computed exactly as `redzone run` does (`rz_layer_containerfile` then `rz_layer_tag`), in a subshell so one toolkit's settings never leak into the next.
- `ps list df clean remove uninstall base` become reserved call names.

## Tests

`tests/manage.bats` drives a fake runtime script through `RZ_RUNTIME`, so no real podman is needed. It answers `ps`, `images` and `image inspect` from fixture files.

## Steps

1. RED: tests for reserved names, usage, ps, list states, df rows and total.
2. GREEN: `lib/manage.sh`, the dispatch in `redzone`, the reserved names.
3. README: a short "See what RedZone uses" section.
