#!/usr/bin/env bash
# .config/claude/install.sh — install the versioned Claude Code user config (macOS + Linux).
#
# Why a merge and not a symlink: ~/.claude/settings.json is also written by Claude Code
# itself (/config, /effort, /permissions) and by integrations (rtk, herdr, superset,
# orca, iTerm2 hooks with machine-specific absolute paths). Claude Code has no
# include/extends key, so a symlinked repo file would either be clobbered by those tools
# or clobber them. Instead this deep-merges the repo's portable base INTO the live file:
#
#   - scalars/objects from the base win (model, effortLevel, statusLine, marketplaces)
#   - permissions.allow/ask/deny and additionalDirectories are unioned, never dropped
#   - everything else in the live file (hooks, autoMode, modelSettings, theme...) is kept
#   - settings.<os>.json (linux|macos) is layered on top of the base when present
#
# Usage:
#   bash .config/claude/install.sh           # merge + link, backing up first
#   bash .config/claude/install.sh --check   # show what would change; exit 1 on drift
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
LIVE="$CLAUDE_DIR/settings.json"
BACKUPS="$CLAUDE_DIR/backups"
MODE="${1:-install}"

command -v jq >/dev/null || { echo "install.sh needs jq" >&2; exit 1; }

case "$(uname -s)" in
  Darwin) OS=macos ;;
  Linux)  OS=linux ;;
  *)      OS=other ;;
esac

if [[ -f "$SRC/settings.$OS.json" ]]; then
  base="$(jq -s '.[0] * .[1]' "$SRC/settings.json" "$SRC/settings.$OS.json")"
else
  base="$(jq . "$SRC/settings.json")"
fi

live='{}'
if [[ -e "$LIVE" ]]; then
  live="$(jq . "$LIVE")" || { echo "$LIVE is not valid JSON; fix it first" >&2; exit 1; }
fi

merged="$(jq -n --argjson live "$live" --argjson base "$base" '
  def union(a; b): (a // []) as $a | $a + ((b // []) - $a);
  ($live * $base)
  | .permissions = (
      ($live.permissions // {}) * ($base.permissions // {})
      | .allow = union($live.permissions.allow; $base.permissions.allow)
      | .ask   = union($live.permissions.ask;   $base.permissions.ask)
      | .deny  = union($live.permissions.deny;  $base.permissions.deny)
      | .additionalDirectories = union($live.permissions.additionalDirectories; $base.permissions.additionalDirectories)
      | with_entries(select(.value != []))
    )
  | if .permissions == {} then del(.permissions) else . end
')"

if [[ "$MODE" == "--check" ]]; then
  if diff -u --label "live: $LIVE" --label "after install" <(jq -S . <<<"$live") <(jq -S . <<<"$merged"); then
    echo "settings.json: in sync with dotfiles base ($OS)"
  else
    echo "settings.json: drift above (run without --check to apply)"
    exit 1
  fi
  [[ "$(readlink "$CLAUDE_DIR/statusline-command.sh" 2>/dev/null)" == "$SRC/statusline-command.sh" ]] \
    || echo "statusline-command.sh: not linked to $SRC/statusline-command.sh"
  exit 0
fi

mkdir -p "$CLAUDE_DIR" "$BACKUPS"
ts="$(date +%Y%m%d%H%M%S)-$$"

# An older link-macos.sh symlinked settings.json to the repo. Materialise it first so the
# merge writes a real file and the repo copy stays the portable base.
if [[ -L "$LIVE" ]]; then
  cp -L "$LIVE" "$BACKUPS/settings.json.$ts.from-symlink"
  rm "$LIVE"
fi
if [[ -f "$LIVE" ]] && cmp -s <(jq -S . <<<"$live") <(jq -S . <<<"$merged"); then
  echo "settings.json already in sync ($OS)"
else
  backup_note="no previous file"
  if [[ -f "$LIVE" ]]; then
    cp -p "$LIVE" "$BACKUPS/settings.json.$ts"
    backup_note="backup: $BACKUPS/settings.json.$ts"
  fi
  tmp="$(mktemp "$CLAUDE_DIR/.settings.json.XXXXXX")"
  jq . <<<"$merged" >"$tmp"
  mv -f "$tmp" "$LIVE"
  echo "Merged settings.json ($OS) into $LIVE ($backup_note)"
fi

# Repo-owned files: symlink, backing up a differing real file.
link() {
  local src="$1" dest="$2"
  if [[ -e "$dest" && ! -L "$dest" ]]; then
    if cmp -s "$src" "$dest"; then rm "$dest"; else mv "$dest" "$BACKUPS/$(basename "$dest").$ts"; echo "Backed up $dest"; fi
  fi
  ln -sfn "$src" "$dest"
  echo "Linked $dest -> $src"
}
link "$SRC/statusline-command.sh" "$CLAUDE_DIR/statusline-command.sh"

# CLAUDE.md is co-managed (codegraph and rtk rewrite their marked blocks), so seed it on a
# new machine and only report drift on an existing one.
if [[ ! -e "$CLAUDE_DIR/CLAUDE.md" ]]; then
  cp "$SRC/CLAUDE.md" "$CLAUDE_DIR/CLAUDE.md"
  echo "Seeded $CLAUDE_DIR/CLAUDE.md"
elif ! cmp -s "$SRC/CLAUDE.md" "$CLAUDE_DIR/CLAUDE.md"; then
  echo "Note: $CLAUDE_DIR/CLAUDE.md differs from the repo copy (diff -u $SRC/CLAUDE.md $CLAUDE_DIR/CLAUDE.md)"
fi

command -v rtk >/dev/null 2>&1 || echo "Note: rtk not installed; CLAUDE.md's @RTK.md import is skipped until 'rtk init -g' runs."
echo "Verify inside Claude Code: /status (settings sources) and /permissions."
