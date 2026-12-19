# Keep this silent and cheap. SSH remote commands, editors and scp also start zsh.
typeset -U path PATH
path=("$HOME/.local/bin" "${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/shims" $path)
export PATH
