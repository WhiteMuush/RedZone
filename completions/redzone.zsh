# zsh completion for redzone. Loaded by: eval "$(redzone completion zsh)"
# Names are read at Tab time, so a newly registered toolkit shows up at once.
_redzone() {
    local -a choices
    if (( CURRENT == 2 )); then
        choices=(${(f)"$(redzone _complete 2>/dev/null)"})
        compadd -a choices
    elif (( CURRENT == 3 )) && [[ ${words[2]} == (run|remove) ]]; then
        choices=(${(f)"$(redzone _complete names 2>/dev/null)"})
        compadd -a choices
        [[ ${words[2]} == run ]] && _files -/
    elif (( CURRENT == 3 )) && [[ ${words[2]} == completion ]]; then
        compadd zsh bash
    fi
}
# The rc block runs after frameworks like oh-my-zsh, which already ran compinit.
if (( ! $+functions[compdef] )); then
    autoload -Uz compinit && compinit
fi
compdef _redzone redzone
