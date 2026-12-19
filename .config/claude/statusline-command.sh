#!/usr/bin/env bash
# Claude Code statusLine — multi-line, code-development focused
#
# Line 1 ▎  user@host  cwd  on branch  ●staged ✚modified ✦untracked  ↑ahead ↓behind  •  session name
# Line 2 ▎  model effort ⚡fast  •  ctx N% [bar] of size  •  in/out  •  cache hit% · expiry  •  $cost  •  +/- lines
# Line 3 ▎  5h N% [bar] ↻reset  •  7d N% [bar] ↻reset  •  ⏱ time
#
# Written against the Claude Code 2.1.x statusLine payload (effort, prompt_cache,
# cost, rate_limits.*.resets_at, …). Every field is optional — missing ones are
# simply skipped.

input=$(cat)

# ── Usage-rail sidecar ───────────────────────────────────────────────────────
# Claude exposes a Max seat's 5h/7d windows ONLY through this statusline
# payload. Tee the `rate_limits` block to a file so `pnpm me-at credits gen`
# (portfolio-v5 · scripts/me-at/producers/credits/claude.ts) can read it.
# Atomic write; skipped when the payload carries no rate_limits.
usage_rail_dir="$HOME/.claude/usage-rail"
if jq -e '.rate_limits != null' >/dev/null 2>&1 <<< "$input"; then
  mkdir -p "$usage_rail_dir" 2>/dev/null && \
  jq -c '{writtenAt: (now | todate), model: (.model.display_name // null), rateLimits: .rate_limits}' \
    <<< "$input" > "$usage_rail_dir/claude.json.tmp" 2>/dev/null && \
  mv -f "$usage_rail_dir/claude.json.tmp" "$usage_rail_dir/claude.json" 2>/dev/null
fi

# ── Inputs from Claude Code (single jq call) ─────────────────────────────────
# Fields are joined with \x1f (unit separator), NOT tabs: tab is IFS whitespace,
# so `read` would merge consecutive tabs and shift every value after an empty
# field (e.g. a missing five_hour window put the 7d % under the 5h label).
US=$'\x1f'
IFS="$US" read -r cwd model effort fast session_name used_pct ctx_size \
  total_in total_out cache_read cache_write cache_hit cache_warm cache_ttl cache_exp \
  cost lines_add lines_del five_pct five_reset week_pct week_reset <<< "$(
  jq -r '[
    .workspace.current_dir // .cwd,
    .model.display_name,
    .effort.level,
    (if .fast_mode == true then "1" else null end),
    .session_name,
    .context_window.used_percentage,
    .context_window.context_window_size,
    .context_window.total_input_tokens,
    .context_window.total_output_tokens,
    .context_window.current_usage.cache_read_input_tokens,
    .context_window.current_usage.cache_creation_input_tokens,
    .prompt_cache.hit_ratio,
    (if .prompt_cache.warm == null then null else (.prompt_cache.warm | tostring) end),
    .prompt_cache.ttl,
    .prompt_cache.expires_at,
    .cost.total_cost_usd,
    .cost.total_lines_added,
    .cost.total_lines_removed,
    .rate_limits.five_hour.used_percentage,
    .rate_limits.five_hour.resets_at,
    .rate_limits.seven_day.used_percentage,
    .rate_limits.seven_day.resets_at
  ] | map(if . == null then "" else tostring end) | join("\u001f")' <<< "$input" 2>/dev/null
)"
now=$(date +%s)

# ── Colors (ANSI) ────────────────────────────────────────────────────────────
C_RESET=$'\033[0m'
C_DIM=$'\033[2m'

C_USER=$'\033[1;32m'    # bright green
C_HOST=$'\033[0;32m'    # green
C_CWD=$'\033[1;34m'     # bright blue
C_BRANCH=$'\033[1;33m'  # bright yellow
C_MODEL=$'\033[1;36m'   # bright cyan
C_NUM=$'\033[0;37m'     # white
C_OK=$'\033[1;32m'      # green
C_WARN=$'\033[1;33m'    # yellow
C_BAD=$'\033[1;31m'     # red
C_STAGED=$'\033[0;32m'  # green
C_MOD=$'\033[0;33m'     # yellow
C_UNTR=$'\033[0;35m'    # magenta
C_AHEAD=$'\033[0;36m'   # cyan
C_BEHIND=$'\033[0;35m'  # magenta
C_ACCENT=$'\033[38;5;75m' # soft blue accent
C_EFFORT=$'\033[0;36m'  # cyan
C_FAST=$'\033[1;33m'    # yellow
C_SESSION=$'\033[0;35m' # magenta
C_COST=$'\033[0;33m'    # yellow
C_ADD=$'\033[0;32m'     # green
C_DEL=$'\033[0;31m'     # red

# ── Helpers ──────────────────────────────────────────────────────────────────
fmt_num() {
  local n=$1
  [ -z "$n" ] && { echo "-"; return; }
  if [ "$n" -ge 1000000 ] 2>/dev/null; then
    awk -v n="$n" 'BEGIN{printf "%.1fM", n/1000000}'
  elif [ "$n" -ge 1000 ] 2>/dev/null; then
    awk -v n="$n" 'BEGIN{printf "%.1fk", n/1000}'
  else
    echo "$n"
  fi
}

# pct_color N  → ANSI color string based on threshold
pct_color() {
  local n=$1
  if [ "$n" -ge 80 ]; then printf '%s' "$C_BAD"
  elif [ "$n" -ge 50 ]; then printf '%s' "$C_WARN"
  else printf '%s' "$C_OK"
  fi
}

# make_bar PCT WIDTH  → colored filled/empty unicode bar
make_bar() {
  local pct=$1 width=${2:-10}
  local filled=$(( pct * width / 100 ))
  [ "$filled" -gt "$width" ] && filled=$width
  [ "$filled" -lt 0 ] && filled=0
  local color
  color=$(pct_color "$pct")
  local fill="" empty=""
  local i
  for ((i=0;i<filled;i++)); do fill+="█"; done
  for ((i=filled;i<width;i++)); do empty+="░"; done
  printf '%s%s%s%s%s' "$color" "$fill" "$C_DIM" "$empty" "$C_RESET"
}

# fmt_until EPOCH  → compact time-until string (3d4h, 2h13m, 45m, <1m)
fmt_until() {
  local t=$1
  [ -z "$t" ] && return
  t=${t%%.*}
  local d=$(( t - now ))
  [ "$d" -le 0 ] && { echo "now"; return; }
  if   [ "$d" -ge 86400 ]; then echo "$((d/86400))d$(( (d%86400)/3600 ))h"
  elif [ "$d" -ge 3600 ];  then echo "$((d/3600))h$(( (d%3600)/60 ))m"
  elif [ "$d" -ge 60 ];    then echo "$((d/60))m"
  else echo "<1m"
  fi
}

# fmt_size N  → 1M / 200k style window size
fmt_size() {
  local n=$1
  [ -z "$n" ] && return
  if [ "$n" -ge 1000000 ] 2>/dev/null && [ $((n % 1000000)) -eq 0 ]; then echo "$((n/1000000))M"
  elif [ "$n" -ge 1000 ] 2>/dev/null; then echo "$((n/1000))k"
  else echo "$n"
  fi
}

# ── Identity / location ──────────────────────────────────────────────────────
user="${USER:-$(id -un 2>/dev/null)}"
host=$(hostname -s)
home="$HOME"
short_cwd="${cwd/#$home/~}"

# ── Git: one porcelain=v2 --branch call gets branch + ab + dirty counts ──────
git_branch=""
git_status_str=""
git_track_str=""
if [ -n "$cwd" ] && git -C "$cwd" --no-optional-locks rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  staged=0; modified=0; untracked=0; ahead=0; behind=0
  while IFS= read -r line; do
    case "$line" in
      "# branch.head "*)
        git_branch="${line#\# branch.head }"
        [ "$git_branch" = "(detached)" ] && git_branch="detached"
        ;;
      "# branch.ab "*)
        ab="${line#\# branch.ab }"
        ahead="${ab%% *}";  ahead="${ahead#+}"
        behind="${ab##* }"; behind="${behind#-}"
        ;;
      "1 "*|"2 "*)
        # XY status — char 1 = staged (index), char 2 = unstaged (worktree)
        xy="${line:2:2}"
        [ "${xy:0:1}" != "." ] && staged=$((staged+1))
        [ "${xy:1:1}" != "." ] && modified=$((modified+1))
        ;;
      "? "*) untracked=$((untracked+1));;
    esac
  done < <(git -C "$cwd" --no-optional-locks status --porcelain=v2 --branch 2>/dev/null)

  if [ "$git_branch" = "detached" ]; then
    sha=$(git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null)
    [ -n "$sha" ] && git_branch="detached@$sha"
  fi

  parts=""
  [ "$staged"    -gt 0 ] && parts+=" ${C_STAGED}●${staged}${C_RESET}"
  [ "$modified"  -gt 0 ] && parts+=" ${C_MOD}✚${modified}${C_RESET}"
  [ "$untracked" -gt 0 ] && parts+=" ${C_UNTR}✦${untracked}${C_RESET}"
  git_status_str="$parts"

  tparts=""
  [ "$ahead"  -gt 0 ] && tparts+=" ${C_AHEAD}↑${ahead}${C_RESET}"
  [ "$behind" -gt 0 ] && tparts+=" ${C_BEHIND}↓${behind}${C_RESET}"
  git_track_str="$tparts"
fi

# ── Build lines ──────────────────────────────────────────────────────────────
ACCENT="${C_ACCENT}▎${C_RESET}"
SEP=" ${C_DIM}•${C_RESET} "

# Line 1: identity + location + git
line1="${ACCENT} "
line1+="${C_USER}${user}${C_DIM}@${C_RESET}${C_HOST}${host}${C_RESET}"
line1+=" ${C_CWD}${short_cwd}${C_RESET}"
if [ -n "$git_branch" ]; then
  line1+="  ${C_DIM}on${C_RESET} ${C_BRANCH}${git_branch}${C_RESET}"
  line1+="${git_status_str}${git_track_str}"
fi
[ -n "$session_name" ] && line1+="${SEP}${C_SESSION}${session_name}${C_RESET}"

# Line 2: model + effort + context + tokens + cache + cost
line2="${ACCENT} "
[ -n "$model" ] && line2+="${C_MODEL}${model}${C_RESET}"
[ -n "$effort" ] && line2+=" ${C_EFFORT}${effort}${C_RESET}"
[ -n "$fast" ] && line2+=" ${C_FAST}⚡fast${C_RESET}"

if [ -n "$used_pct" ]; then
  ctx=$(printf '%.0f' "$used_pct")
  cc=$(pct_color "$ctx")
  line2+="${SEP}${C_DIM}ctx${C_RESET} ${cc}${ctx}%${C_RESET} [$(make_bar "$ctx" 10)]"
  size=$(fmt_size "$ctx_size")
  [ -n "$size" ] && line2+=" ${C_DIM}of ${size}${C_RESET}"
fi

if [ -n "$total_in" ] && [ -n "$total_out" ]; then
  tin=$(fmt_num "$total_in")
  tout=$(fmt_num "$total_out")
  line2+="${SEP}${C_DIM}in${C_RESET} ${C_NUM}${tin}${C_RESET}  ${C_DIM}out${C_RESET} ${C_NUM}${tout}${C_RESET}"
fi

# Cache: prefer the prompt_cache block (hit ratio + expiry); fall back to raw
# per-turn read/write token counts on payloads that lack it.
cache_seg=""
if [ -n "$cache_hit" ]; then
  hit=$(awk -v r="$cache_hit" 'BEGIN{printf "%.0f", r*100}')
  # inverse threshold: low hit ratio is bad
  if   [ "$hit" -ge 80 ]; then hc=$C_OK
  elif [ "$hit" -ge 50 ]; then hc=$C_WARN
  else hc=$C_BAD
  fi
  cache_seg+="${C_DIM}cache${C_RESET} ${hc}${hit}%${C_RESET}"
  if [ "$cache_warm" = "false" ]; then
    cache_seg+=" ${C_BAD}cold${C_RESET}"
  elif [ -n "$cache_exp" ]; then
    left=$(fmt_until "$cache_exp")
    [ -n "$left" ] && cache_seg+=" ${C_DIM}⌛${left}${cache_ttl:+/${cache_ttl}}${C_RESET}"
  fi
else
  if [ -n "$cache_read" ] && [ "$cache_read" -gt 0 ] 2>/dev/null; then
    cache_seg+="${C_DIM}cache${C_RESET} ${C_NUM}$(fmt_num "$cache_read")${C_RESET}"
  fi
  if [ -n "$cache_write" ] && [ "$cache_write" -gt 0 ] 2>/dev/null; then
    [ -n "$cache_seg" ] && cache_seg+=" "
    cache_seg+="${C_DIM}+w${C_RESET} ${C_NUM}$(fmt_num "$cache_write")${C_RESET}"
  fi
fi
[ -n "$cache_seg" ] && line2+="${SEP}${cache_seg}"

if [ -n "$cost" ]; then
  line2+="${SEP}${C_COST}\$$(printf '%.2f' "$cost")${C_RESET}"
fi
if [ "${lines_add:-0}" -gt 0 ] 2>/dev/null || [ "${lines_del:-0}" -gt 0 ] 2>/dev/null; then
  line2+=" ${C_ADD}+${lines_add:-0}${C_RESET}${C_DIM}/${C_RESET}${C_DEL}-${lines_del:-0}${C_RESET}"
fi

# Line 3: rate limits (+ time to reset) + clock
# rl_seg LABEL PCT RESETS_AT
rl_seg() {
  local p c r
  p=$(printf '%.0f' "$2")
  c=$(pct_color "$p")
  printf '%s' "${C_DIM}$1${C_RESET} ${c}$(printf '%3s' "$p")%${C_RESET} [$(make_bar "$p" 10)]"
  r=$(fmt_until "$3")
  [ -n "$r" ] && printf '%s' " ${C_DIM}↻${r}${C_RESET}"
}
line3="${ACCENT} "
rl_built=""
[ -n "$five_pct" ] && rl_built+="$(rl_seg 5h "$five_pct" "$five_reset")"
if [ -n "$week_pct" ]; then
  [ -n "$rl_built" ] && rl_built+="${SEP}"
  rl_built+="$(rl_seg 7d "$week_pct" "$week_reset")"
fi
[ -n "$rl_built" ] && line3+="${rl_built}${SEP}"
line3+="${C_DIM}⏱ $(date +%H:%M:%S)${C_RESET}"

# ── Output ──────────────────────────────────────────────────────────────────
printf '%s\n%s\n%s' "$line1" "$line2" "$line3"
