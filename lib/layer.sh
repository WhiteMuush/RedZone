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
        elif [[ "${kind}" == zip ]]; then
            # python3 is in the base image; unzip is not.
            printf 'RUN curl -fsSLo /tmp/%s.zip %s \\\n' "${b}" "${url}"
            printf ' && echo "%s  /tmp/%s.zip" | sha256sum -c - \\\n' "${sha}" "${b}"
            printf ' && python3 -m zipfile -e /tmp/%s.zip /tmp/%s.d \\\n' "${b}" "${b}"
            printf ' && install -m 0755 /tmp/%s.d/%s /usr/local/bin/%s \\\n' "${b}" "${member}" "${b}"
            printf ' && rm -rf /tmp/%s.zip /tmp/%s.d\n' "${b}" "${b}"
        elif [[ "${kind}" == tree ]]; then
            printf 'RUN curl -fsSLo /tmp/%s.tgz %s \\\n' "${b}" "${url}"
            printf ' && echo "%s  /tmp/%s.tgz" | sha256sum -c - \\\n' "${sha}" "${b}"
            printf ' && mkdir -p /opt/%s && tar -xzf /tmp/%s.tgz -C /opt/%s --strip-components=1 \\\n' "${b}" "${b}" "${b}"
            printf ' && ln -sf /opt/%s/%s /usr/local/bin/%s && rm -f /tmp/%s.tgz\n' "${b}" "${member}" "${b}" "${b}"
        else
            printf 'RUN curl -fsSLo /tmp/%s.tgz %s \\\n' "${b}" "${url}"
            printf ' && echo "%s  /tmp/%s.tgz" | sha256sum -c - \\\n' "${sha}" "${b}"
            printf ' && tar -xzf /tmp/%s.tgz -C /tmp %s \\\n' "${b}" "${member}"
            printf ' && install -m 0755 /tmp/%s /usr/local/bin/%s \\\n' "${member}" "${b}"
            printf ' && rm -rf /tmp/%s.tgz /tmp/%s\n' "${b}" "${member%%/*}"
        fi
    done
    # One RUN per tool: a failed install names the tool in the build output.
    # Root install under /opt/pipx keeps every tool in its own venv, off the system Python.
    for spec in ${RZ_PIPX}; do
        printf "RUN PIPX_HOME=/opt/pipx PIPX_BIN_DIR=/usr/local/bin PIPX_MAN_DIR=/usr/local/share/man PIP_NO_CACHE_DIR=1 pipx install '%s'\n" "${spec}"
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
# Captured by the caller: stdout carries only the tag.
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
        rm -rf -- "${ctx}"
        (( rc == 0 )) || { rz_fail "could not build the ${RZ_NAME} box" "Run again with RZ_DEBUG=1 to see the build output."; return 1; }
    fi
    printf '%s\n' "${tag}"
}
