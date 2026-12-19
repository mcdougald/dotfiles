#!/usr/bin/env bash
# Symlink dotfiles-managed configs into XDG locations on Linux (Ubuntu dev box / Pop!_OS).
# Headless-safe: no GUI apps. Run from anywhere: bash /path/to/dotfiles/.config/link-linux.sh
set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CFG="$DOTFILES/.config"
XDG="${XDG_CONFIG_HOME:-$HOME/.config}"

backup() {
  local target="$1"
  if [[ -e "$target" && ! -L "$target" ]]; then
    mv "$target" "$target.backup-$(date +%Y%m%d%H%M%S)"
    echo "Backed up $target"
  fi
}
link() { # repo-path dest
  mkdir -p "$(dirname "$2")"
  backup "$2"
  ln -sfn "$CFG/$1" "$2"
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
link zellij/config.kdl     "$XDG/zellij/config.kdl"
link zellij/layouts        "$XDG/zellij/layouts"
link mise/config.toml      "$XDG/mise/config.toml"
link direnv/direnv.toml    "$XDG/direnv/direnv.toml"
link starship.toml         "$XDG/starship.toml"
link herdr/config.toml     "$XDG/herdr/config.toml"

echo "Linking opencode"
for f in opencode.json tui.json AGENTS.md agent command; do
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
echo "Done. ripgrep reads its config via RIPGREP_CONFIG_PATH (set in .zshrc-ubuntu)."
