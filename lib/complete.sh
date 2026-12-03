#!/usr/bin/env bash
# lib/complete.sh: shell completion for redzone. Source-only.

# The commands offered by redzone <Tab>; _complete stays hidden.
RZ_COMMANDS=(run ps list df clean remove uninstall update completion version help)

# rz_cmd_completion <zsh|bash>: print the completion script to eval.
rz_cmd_completion() {
    case "${1:-}" in
        zsh|bash) cat -- "${RZ_ROOT}/completions/redzone.$1" ;;
        *)
            rz_fail "no completion for shell '${1:-}'" "Use: redzone completion zsh  (or bash)"
            return 1 ;;
    esac
}

# rz_cmd_complete [names]: the words the completion offers, one per line.
rz_cmd_complete() {
    local file line
    if [[ "${1:-}" != names ]]; then
        printf '%s\n' "${RZ_COMMANDS[@]}"
    fi
    file="$(rz_registry_file)"
    [[ -r "${file}" ]] || return 0
    while IFS= read -r line; do
        printf '%s\n' "${line%%=*}"
    done < "${file}"
}
