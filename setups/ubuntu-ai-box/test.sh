#!/usr/bin/env bash
# Offline regression checks. Runs in private HOME directories, without sudo or a daemon.
set -euo pipefail
cd "$(dirname "$0")"
# shellcheck source=ai-box
source ./ai-box help >/dev/null
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
export DOCKER_CONFIG="${DOCKER_CONFIG:-$HOME/.docker}"
unset SSH_CONNECTION SUDO_USER GIT_CONFIG_GLOBAL GIT_DIR GIT_WORK_TREE
export GIT_CONFIG_NOSYSTEM=1
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
export ASSUME_YES=1 LAN_SSH_CIDR='' FORCE=0 SSH_CONNECTION TARGET_HOME
as_root() { echo "unexpected privileged operation: $1" >&2; exit 2; }
require_ubuntu() { :; }

check_links() {
  printf 'old shell\n' >"$HOME/.zshrc"
  mkdir -p "$XDG_CONFIG_HOME/mise" "$CLAUDE_CONFIG_DIR"
  echo '# personal' >"$XDG_CONFIG_HOME/mise/config.toml"
  echo '{"hooks":{"Stop":[]},"permissions":{"deny":["Read(private)"]}}' >"$CLAUDE_CONFIG_DIR/settings.json"
  for _ in 1 2; do
    bash "$DOTFILES/.config/link-linux.sh" --ai-box >/dev/null
  done
  grep -qx '# personal' "$XDG_CONFIG_HOME/mise/config.toml"
  grep -qx 'old shell' "$HOME"/.zshrc.backup-*
  jq -e '.hooks.Stop == [] and (.permissions.deny | index("Read(private)"))' "$CLAUDE_CONFIG_DIR/settings.json" >/dev/null
  test -r "$XDG_CONFIG_HOME/ruff/ruff.toml"
  test -r "$XDG_CONFIG_HOME/mise/conf.d/ai-box.toml"
  jq -e '.model == "ollama/qwen3:14b" and (.policies | any(.action=="provider.use" and .resource=="*" and .effect=="deny"))' \
    "$XDG_CONFIG_HOME/opencode/opencode.json" >/dev/null
  test "$(find "$CLAUDE_CONFIG_DIR/backups" -name 'settings.json.*' | wc -l | tr -d ' ')" = 1
  jq -e 'has("statusLine") | not' "$CLAUDE_CONFIG_DIR"/backups/settings.json.* >/dev/null
  test -x "$HOME/.local/bin/ai-box"
  "$HOME/.local/bin/ai-box" --help >/dev/null
  mkdir -p "$HOME/.local/share/mise/shims"
  printf '#!/bin/sh\necho via-shims\n' >"$HOME/.local/share/mise/shims/probe-ssh"
  chmod +x "$HOME/.local/share/mise/shims/probe-ssh"
  test "$(zsh -c probe-ssh)" = via-shims
  zsh -ic '(( $+functions[tm] && $+functions[dbuild] && $+functions[work] )) &&
    [[ $RIPGREP_CONFIG_PATH == "$XDG_CONFIG_HOME/ripgrep/config" ]] && (( $+commands[ai-box] ))'
}

# Simulate the network/host interfaces. No command here may reach the real firewall.
access_fixture() {
  mkdir -p "$HOME/.ssh"
  ssh-keygen -q -t ed25519 -N '' -f "$HOME/.ssh/test"
  cp "$HOME/.ssh/test.pub" "$HOME/.ssh/authorized_keys"
  tailscale() {
    case "$1" in
      status) echo '{"BackendState":"Running","Self":{"DNSName":"devbox.example."}}' ;;
      ip) echo 100.64.0.1 ;;
    esac
  }
  install_managed() { echo changed >"$HOME/sshd"; }
  as_root() {
    case "$1" in
      ufw) echo "$*" >>"$HOME/firewall" ;;
      tailscale|/usr/sbin/sshd|systemctl) : ;;
      *) exit 2 ;;
    esac
  }
}

check_console() {
  access_fixture
  stage_access >/dev/null
  grep -q 'ufw --force enable' "$HOME/firewall"
  SSH_CONNECTION="fd7a:115c:a1e0::10 4567 fd7a:115c:a1e0::20 22"
  stage_access >/dev/null
  echo 'ssh-ed25519 invalid' >"$HOME/.ssh/authorized_keys"
  if (stage_access) >/dev/null 2>&1; then return 1; fi
}

check_lockout() {
  access_fixture
  local client
  for client in 100.128.0.1 192.168.1.1; do
    SSH_CONNECTION="$client 12345 192.168.1.2 22"
    if (stage_access) >/dev/null 2>&1; then return 1; fi
    test ! -e "$HOME/sshd"
    test ! -e "$HOME/firewall"
  done
  LAN_SSH_CIDR=192.168.2.0/24
  if (stage_access) >/dev/null 2>&1; then return 1; fi
  LAN_SSH_CIDR=0.0.0.0/0
  if (stage_access) >/dev/null 2>&1; then return 1; fi
  LAN_SSH_CIDR=192.168.1.0/24
  stage_access >/dev/null 2>&1
  grep -q 'allow from 192.168.1.0/24' "$HOME/firewall"
}

check_published_ports() {
  audit_docker_ports 'web 127.0.0.1:13000->8080/tcp, [::1]:13001->8080/tcp
db 5432/tcp' >/dev/null
  test "$CHECK_FAILS" = 0
  audit_docker_ports 'wrong 127.0.0.1:8888->80/tcp, 0.0.0.0:8080->80/tcp
wrong-v6 [::]:11434->11434/tcp' >/dev/null
  test "$CHECK_FAILS" = 2
}

check_firewall() {
  local policy='Status: active
Default: deny (incoming), allow (outgoing), disabled (routed)
22/tcp on tailscale0       ALLOW IN    Anywhere
41641/udp                  ALLOW IN    Anywhere'
  audit_ufw "$policy" >/dev/null
  test "$CHECK_FAILS" = 0
  audit_ufw "$policy
OpenSSH                    ALLOW IN    Anywhere" >/dev/null
  test "$CHECK_FAILS" = 1
  audit_ufw 'Status: active
Default: allow (incoming), allow (outgoing)' >/dev/null
  test "$CHECK_FAILS" = 2
}

check_ups_credentials() {
  # Replay the generated files on a second pass without real UPS hardware or services.
  apt_install() { :; }
  sleep() { :; }
  upsc() { echo 'ups.status: OL'; }
  as_root() {
    case "$1" in
      test|grep|awk) "${@//\/etc\/nut/$HOME}" ;;
      chgrp|systemctl) : ;;
      *) exit 2 ;;
    esac
  }
  install_managed() { cp "$1" "$HOME/${2##*/}"; }
  setup_nut >/dev/null
  cp "$HOME/upsd.users" "$HOME/initial"
  setup_nut >/dev/null
  cmp "$HOME/initial" "$HOME/upsd.users"
  echo '  password = by' >"$HOME/broken"
  sed -e '/^  password =/d' "$HOME/initial" >>"$HOME/broken"
  mv "$HOME/broken" "$HOME/upsd.users"
  setup_nut >/dev/null
  grep -Eq '^  password = [a-f0-9]{32}$' "$HOME/upsd.users"
}

check_missing_storage() {
  export STATE_DIRECTORY="$HOME/health" AI_ROOT
  mkdir "$HOME/bin"
  for cmd in logger journalctl nvidia-smi tailscale docker curl upsc restic; do
    printf '#!/bin/sh\nexit 1\n' >"$HOME/bin/$cmd"
    chmod +x "$HOME/bin/$cmd"
  done
  export PATH="$HOME/bin:$PATH"
  if "$FILES/sbin/ai-box-backup" >/dev/null 2>&1; then return 1; fi
  test ! -d "$AI_ROOT"
  "$FILES/sbin/ai-box-health"
  grep -qx 'storage=bad' "$STATE_DIRECTORY/health.state"
  grep -qx 'docker=bad' "$STATE_DIRECTORY/health.state"
}

check_stack_init() {
  mkdir "$AI_ROOT"
  mountpoint() { return 0; }
  as_root() {
    case "$1" in test|install|chmod|grep|cmp) "$@" ;; *) exit 2 ;; esac
  }
  stage_stack_init >/dev/null
  grep -Eq '^WEBUI_SECRET_KEY=[a-f0-9]{64}$' "$AI_ROOT/.env"
  test "$(stat -c %a "$AI_ROOT/.env")" = 600
  sed -i 's/CHANGE_ME/v1.2.3/g' "$AI_ROOT/.env"
  cp "$AI_ROOT/.env" "$HOME/original"
  stage_stack_init >/dev/null
  cmp "$HOME/original" "$AI_ROOT/.env"
}

check_disk_gate() {
  docker() { exit 2; }
  mountpoint() { return 1; }
  if (stage_stack) >"$HOME/result" 2>&1; then return 1; fi
  grep -q '^FAIL .*mount' "$HOME/result"
  test ! -d "$AI_ROOT"
  if (stage_docker) >"$HOME/result" 2>&1; then return 1; fi
  grep -q '^FAIL .*mount' "$HOME/result"
}

check_compose() {
  OLLAMA_VERSION=0.0.1 OPEN_WEBUI_VERSION=v0.0.1 WEBUI_SECRET_KEY=test \
    docker compose --env-file /dev/null -f "$SRV_TEMPLATES/compose.yaml" config --format json |
    jq -e 'all(.services[].ports[]; .host_ip == "127.0.0.1") and
      .services["open-webui"].ports[0].published == "13000" and
      .services.ollama.environment.OLLAMA_NO_CLOUD == "1" and
      .services.ollama.environment.OLLAMA_NUM_PARALLEL == "1" and
      (.services.ollama.mem_limit | tonumber) > 0 and
      (.services | has("litellm") | not)' >/dev/null
}

failures=0
tests=(check_links check_console check_lockout check_firewall check_published_ports check_disk_gate check_ups_credentials)
if [[ $(uname -s) == Linux ]]; then tests+=(check_missing_storage check_stack_init); fi
if docker compose version >/dev/null 2>&1; then tests+=(check_compose); else echo "SKIP compose (plugin missing)"; fi
for name in "${tests[@]}"; do
  export HOME="$tmpdir/$name"
  export XDG_CONFIG_HOME="$HOME/xdg" CLAUDE_CONFIG_DIR="$HOME/.claude" ZDOTDIR="$HOME"
  export XDG_CACHE_HOME="$HOME/.cache" XDG_DATA_HOME="$HOME/.local/share" XDG_STATE_HOME="$HOME/.local/state"
  TARGET_HOME="$HOME"
  AI_ROOT="$HOME/data"
  mkdir -p "$HOME"
  set +e
  (set -e; cd "$HOME"; "$name")
  result=$?
  set -e
  if ((result)); then echo "FAIL $name"; failures=$((failures + 1)); else echo "PASS $name"; fi
done
exit "$failures"
