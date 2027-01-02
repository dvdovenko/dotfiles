# Load secrets only for Codex and its children, not the calling shell.
codex() (
  local env_file="${CODEX_HOME:-$HOME/.codex}/.env"
  if [[ -f "$env_file" ]]; then
    set -a
    source "$env_file" || return
    set +a
  fi
  local brew_codex="${HOMEBREW_PREFIX:-/opt/homebrew}/bin/codex"
  if [[ "$OSTYPE" == darwin* && -x "$brew_codex" ]]; then
    "$brew_codex" "$@"
  else
    command codex "$@"
  fi
)

claude() {
  local brew_claude="${HOMEBREW_PREFIX:-/opt/homebrew}/bin/claude"
  if [[ "$OSTYPE" == darwin* && -x "$brew_claude" ]]; then
    "$brew_claude" "$@"
  else
    command claude "$@"
  fi
}

# Open an agent in a tmux session named after the current directory:
#   _agent_tmux COMMAND [NAME=VALUE]
# `-e` matters: a running tmux server ignores the environment of its clients, so
# `NAME=VALUE tmux new-session` would silently talk to the real API.
_agent_tmux() {
  tmux new-session -A -s "$1${2:+-local}-${PWD##*/}" -c "$PWD" ${2:+-e} ${2:+"$2"} "$1"
}
codex-tmux() { _agent_tmux codex }
claude-tmux() { _agent_tmux claude }
copilot-tmux() { _agent_tmux copilot }

# The same through a local API proxy.
codex-local() { OPENAI_BASE_URL=http://localhost:8787/v1 codex "$@" }
codex-tmux-local() { _agent_tmux codex OPENAI_BASE_URL=http://localhost:8787/v1 }
claude-tmux-local() { _agent_tmux claude ANTHROPIC_BASE_URL=http://localhost:8787 }

# Print the 256 terminal colors.
colormap() {
  for i in {0..255}; do print -Pn "%K{$i}  %k%F{$i}${(l:3::0:)i}%f " ${${(M)$((i%6)):#3}:+$'\n'}; done
}
