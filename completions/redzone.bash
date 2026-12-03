# bash completion for redzone. Loaded by: eval "$(redzone completion bash)"
# Names are read at Tab time, so a newly registered toolkit shows up at once.
_redzone() {
    local cur="${COMP_WORDS[COMP_CWORD]}"
    COMPREPLY=()
    if (( COMP_CWORD == 1 )); then
        mapfile -t COMPREPLY < <(compgen -W "$(redzone _complete 2>/dev/null)" -- "${cur}")
    elif (( COMP_CWORD == 2 )) && [[ "${COMP_WORDS[1]}" == run ]]; then
        mapfile -t COMPREPLY < <(compgen -W "$(redzone _complete names 2>/dev/null)" -- "${cur}"; compgen -d -- "${cur}")
    elif (( COMP_CWORD == 2 )) && [[ "${COMP_WORDS[1]}" == remove ]]; then
        mapfile -t COMPREPLY < <(compgen -W "$(redzone _complete names 2>/dev/null)" -- "${cur}")
    elif (( COMP_CWORD == 2 )) && [[ "${COMP_WORDS[1]}" == completion ]]; then
        mapfile -t COMPREPLY < <(compgen -W "zsh bash" -- "${cur}")
    fi
}
complete -F _redzone redzone
