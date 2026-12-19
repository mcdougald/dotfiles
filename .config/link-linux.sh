#!/usr/bin/env bash
# Symlink dotfiles-managed configs into XDG locations on Linux (Ubuntu dev box / Pop!_OS).
# Headless-safe: no GUI apps. Run from anywhere: bash /path/to/dotfiles/.config/link-linux.sh
set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CFG="$DOTFILES/.config"
XDG="${XDG_CONFIG_HOME:-$HOME/.config}"
profile="${1:-default}"
case "$profile" in
  default|--ai-box) ;;
  *) echo "usage: link-linux.sh [--ai-box]" >&2; exit 2 ;;
esac
command -v jq >/dev/null || { echo "Install jq first" >&2; exit 1; }

backup() {
  local target="$1"
  if [[ -e "$target" || -L "$target" ]]; then
    mv "$target" "$target.backup-$(date +%Y%m%d%H%M%S)-$$"
    echo "Backed up $target"
  fi
}
link() { # repo-path dest
  [[ -e "$CFG/$1" ]] || { echo "Missing source: $1" >&2; exit 1; }
  if [[ -L "$2" && "$2" -ef "$CFG/$1" ]]; then return 0; fi
  mkdir -p "$(dirname "$2")"
  backup "$2"
  ln -s "$CFG/$1" "$2"
  echo "  $2 -> $1"
}

echo "Linking CLI configs into $XDG"
link tmux/tmux.conf        "$XDG/tmux/tmux.conf"
link git/ignore            "$XDG/git/ignore"
link bat/config            "$XDG/bat/config"
link fd/ignore             "$XDG/fd/ignore"
link ripgrep/config        "$XDG/ripgrep/config"
link lazygit/config.yml    "$XDG/lazygit/config.yml"
link helix/config.toml     "$XDG/helix/config.toml"
link zellij/config.linux.kdl "$XDG/zellij/config.kdl"
link zellij/layouts        "$XDG/zellij/layouts"
link ruff/ruff.toml        "$XDG/ruff/ruff.toml"
if [[ "$profile" == --ai-box ]]; then
  # Migrate only the old dotfiles link. Preserve any user-maintained global overrides.
  if [[ -L "$XDG/mise/config.toml" && "$XDG/mise/config.toml" -ef "$CFG/mise/config.toml" ]]; then
    backup "$XDG/mise/config.toml"
  fi
  link mise/ai-box.toml "$XDG/mise/conf.d/ai-box.toml"
  if [[ "${AI_BOX_AGENTS:-0}" == 1 ]]; then
    link mise/ai-agents.toml "$XDG/mise/conf.d/ai-agents.toml"
  fi
  link direnv/ai-box.toml "$XDG/direnv/direnv.toml"
  link zsh/ai-box.zshenv "$HOME/.zshenv"
  link zsh/ai-box.zsh "$HOME/.zshrc"
  link ../setups/ubuntu-ai-box/ai-box "$HOME/.local/bin/ai-box"
else
  link mise/config.toml    "$XDG/mise/config.toml"
  link direnv/direnv.toml  "$XDG/direnv/direnv.toml"
fi
link starship.toml         "$XDG/starship.toml"
link herdr/config.toml     "$XDG/herdr/config.toml"

echo "Linking opencode"
if [[ "$profile" == --ai-box ]]; then
  link opencode/ai-box.json "$XDG/opencode/opencode.json"
else
  link opencode/opencode.json "$XDG/opencode/opencode.json"
fi
for f in tui.json AGENTS.md agent command; do
  link "opencode/$f" "$XDG/opencode/$f"
done

# delta pager, only when delta is installed and the include isn't already there.
if command -v delta >/dev/null 2>&1 \
  && ! grep -qF "$CFG/git/include-delta.gitconfig" <<<"$(git config --global --get-all include.path 2>/dev/null)"; then
  git config --global --add include.path "$CFG/git/include-delta.gitconfig"
  echo "  git: include.path += git/include-delta.gitconfig"
fi

echo "Claude Code"
bash "$CFG/claude/install.sh"

[[ -e "$HOME/.tmux.conf" ]] && echo "Note: ~/.tmux.conf exists and takes precedence over $XDG/tmux/tmux.conf"
echo "Done. The Linux shell profiles set RIPGREP_CONFIG_PATH."
