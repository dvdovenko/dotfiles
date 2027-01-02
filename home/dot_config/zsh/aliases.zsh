# Aliases: plain, suffix (`file.md` opens it) and global (`cmd L` pipes to less).

alias vim="$EDITOR"
alias df="df -h"
(( ! $+commands[rg] )) || alias grep="rg --color=auto"
alias diff="diff --color=auto"

# Suffix aliases
if command -v bat >/dev/null 2>&1; then
  alias -s md="bat"
  alias -s yaml="bat -l yaml"
else
  alias -s md="cat"
  alias -s yaml="cat"
fi
alias -s go="$EDITOR"
alias -s js="$EDITOR"
alias -s jsx="$EDITOR"
alias -s ts="$EDITOR"
alias -s tsx="$EDITOR"
alias -s json="jq ."

# global aliases
[[ "$OSTYPE" != darwin* ]] || alias -g C="| pbcopy"
alias -g L="| less"
alias -g JQ="| jq ."
alias -g NE="2>/dev/null"
alias -g DN=">/dev/null"
alias -g NUL=">/dev/null 2>&1"

if command -v bat >/dev/null 2>&1; then
    alias cat="bat"
fi

if command -v eza >/dev/null 2>&1; then
    alias ls='eza'
    alias ll='eza -lah'
    alias la='eza -lah'
    alias l='eza -lah --git'
    alias tree='eza --tree'
else
    alias ll='ls -lah'
    alias l='ls -CF'
    alias ls='ls -h --color=auto'
    alias la='ls -lah --color=auto'
fi

[[ "$OSTYPE" != darwin* ]] || alias flushdns="sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder"

alias pnpmpublic="pnpm config set registry https://registry.npmjs.org/ && pnpm config get registry"
alias npmpublic="npm config set registry https://registry.npmjs.org/ && npm config get registry && pnpmpublic"

alias pnpmlocal="pnpm set registry http://localhost:4873; pnpm config get registry"
alias npmlocal="npm set registry http://localhost:4873; npm config get registry && pnpmlocal"

alias psaux='ps aux | grep -i'
alias digs='dig +short'

alias uuid="uuidgen | tr '[:upper:]' '[:lower:]'"
alias guid="uuid"
alias gensalt32="xxd -g 2 -l 32 -p /dev/random | tr -d '\n'"
alias gensalt16="xxd -g 2 -l 16 -p /dev/random | tr -d '\n'"
alias gensalt8="xxd -g 2 -l 8 -p /dev/random | tr -d '\n'"

# Coding agents; the functions are in functions.zsh.
alias vibecode="codex-tmux-local"
alias vibecode-claude="claude-tmux-local"
alias vibecode-claude-stable="claude-tmux"
alias vibecode-codex="codex-tmux-local"
alias vibecode-codex-stable="codex-tmux"

alias k="kubectl"
alias a="ansible"
alias ap="ansible-playbook"
alias lg="lazygit"
