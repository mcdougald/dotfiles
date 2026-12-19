# Interactive SSH shell for Ubuntu Server. No desktop plugins or first-run wizard.
export EDITOR=nvim VISUAL=nvim
export RIPGREP_CONFIG_PATH="${XDG_CONFIG_HOME:-$HOME/.config}/ripgrep/config"
export HISTFILE="${XDG_STATE_HOME:-$HOME/.local/state}/zsh/history"
mkdir -p -m 700 "${HISTFILE:h}" "${XDG_CACHE_HOME:-$HOME/.cache}/zsh"
HISTSIZE=100000 SAVEHIST=80000
setopt extended_history share_history hist_ignore_space hist_ignore_all_dups hist_verify
setopt auto_pushd pushd_ignore_dups interactive_comments
bindkey -e
autoload -Uz compinit
compinit -d "${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompdump"
zstyle ':completion:*' menu select

alias ll='eza -lah --git'
alias lt='eza --tree --level=2'
alias gs='git status -sb'
alias lg='lazygit'
alias ports='ss -lntup'
alias gpu='watch -n1 nvidia-smi'
alias gpumon='nvidia-smi dmon -s pucvmet'
alias gpuq='nvidia-smi --query-gpu=name,temperature.gpu,power.draw,power.limit,memory.used,memory.total,utilization.gpu --format=csv'
alias aistack='sudo docker compose -p ai --project-directory ${AI_ROOT:-/srv/ai}'

# Reattach without nesting tmux. Exact targets avoid switching to a prefix match.
tm() {
  local session="${1:-main}"
  if [[ -n $TMUX ]]; then
    tmux has-session -t "=$session" 2>/dev/null || tmux new-session -d -s "$session" -c "$PWD" || return
    tmux switch-client -t "=$session"
  else
    tmux new-session -A -s "$session" -c "$PWD"
  fi
}

# Select a checkout under ~/workspace and resume its persistent session.
work() {
  local root="${WORKSPACE:-$HOME/workspace}" project="$1"
  if [[ -z $project ]]; then
    local -a projects=("$root"/*(-/N:t))
    (( ${#projects} )) || { print -u2 "No projects under $root"; return 1; }
    project=$(print -rl -- "${projects[@]}" | fzf --prompt='workspace > ') || return
  fi
  [[ $project != */* && $project != (.|..) && -d "$root/$project" ]] || { print -u2 'Select a workspace directory'; return 1; }
  (cd -- "$root/$project" && tm "${project//[.:]/_}")
}

# Run a foreground build with headroom for inference, SSH and services on the 64 GiB host.
dbuild() {
  (( $# )) || { print -u2 'usage: dbuild command [args...]'; return 2; }
  systemd-run --user --scope --quiet --collect -p CPUWeight=25 -p IOWeight=25 \
    -p MemoryHigh=24G -p MemoryMax=32G -- nice -n 10 ionice -c 2 -n 7 -- "$@"
}

# Use only models already present on this host. No proxy, provider key or automatic pull.
ai-models() {
  setopt localoptions pipefail
  curl --noproxy '*' -fsS -m 5 http://127.0.0.1:11434/api/tags | jq -r '.models[].name'
}
ai-ask() {
  local model="${1:-qwen3:14b}"
  [[ ! -t 0 ]] || { print -u2 'usage: printf "prompt" | ai-ask [model]'; return 2; }
  setopt localoptions pipefail
  jq -Rs --arg model "$model" '{model:$model, prompt:., stream:false}' |
    curl --noproxy '*' -fsS --max-time 600 -H 'Content-Type: application/json' \
      --data-binary @- http://127.0.0.1:11434/api/generate | jq -er '.response // error(.error)'
}

# Interactive hooks only. Preserve standard commands (cat, install, etc.) for pasted runbooks.
PROMPT='%n@%m %~ %# '
(( $+commands[mise] )) && eval "$(mise activate zsh)"
(( $+commands[zoxide] )) && eval "$(zoxide init zsh)"
for plugin in /usr/share/doc/fzf/examples/{completion,key-bindings}.zsh \
              /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh; do
  [[ -r $plugin ]] && source "$plugin"
done
unset plugin
(( $+commands[atuin] )) && eval "$(atuin init zsh --disable-up-arrow)"
(( $+commands[starship] )) && eval "$(starship init zsh)"
(( $+commands[direnv] )) && eval "$(direnv hook zsh)"
[[ ! -r ~/.zshrc.local ]] || source ~/.zshrc.local
[[ ! -r /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]] ||
  source /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
