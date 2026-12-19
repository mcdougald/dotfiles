# ubuntu-ai-box

Staged provisioning for the headless **Ubuntu Server 24.04 LTS** local-AI box: Ryzen 9 9900X,
64 GB, one RTX 3090 (24 GB), Ollama + Open WebUI in Docker, reachable over Tailscale only.
It must stay up 24/7 and be recoverable from far away.

The plan lives in `portfolio-v5`. This directory turns its commands into re-runnable scripts.

| Plan doc | What it owns |
| --- | --- |
| `docs/plans/local-ai-desktop-build/README.md` | Tracker: phases, concerns (C1–C22), baselines |
| `docs/plans/local-ai-desktop/purchased-hardware-build-and-deployment-runbook.md` | OS, hardening, models, frontier routing, recovery (§3–7) |
| `docs/plans/local-ai-desktop/software-stack.md` | Why: engines, the dev-box role, 24/7 ops |
| `docs/kt/95-local-box.mdx` | Hardware and bench acceptance; wins on fit questions |

## Before provisioning

Finish hardware acceptance at the console (tracker Phase 3). Install Ubuntu Server with
OpenSSH on the **990 PRO**, using LUKS. Identify the **9100 PRO** by model and serial before
partitioning. It holds private chats, adapters, the stack secret and weights. Encrypt that
volume too and arrange its unlock at boot. Keep the recovery keys off the machine.

Mount the data filesystem at `/srv/ai` by UUID in `/etc/fstab`. For an encrypted drive,
use the filesystem UUID inside the unlocked mapping. Use `nofail` for the data mount and
check the matching unlock policy so a failed secondary drive doesn't prevent SSH recovery.
The Docker unit installed here requires the mount. The OS disk still needs its own unlock
at boot. Prove the entire boot path from the KVM before travelling.

```bash
lsblk -o NAME,MODEL,SERIAL,SIZE,FSTYPE,UUID,MOUNTPOINTS
findmnt --mountpoint /srv/ai
df -h / /srv/ai
mkdir -p ~/workspace
git clone https://github.com/trevormcdougald/dotfiles.git ~/workspace/dotfiles
cd ~/workspace/dotfiles/setups/ubuntu-ai-box
./ai-box check
```

Keep the checkout in place. The shell, Git and tool configurations link back to it.
Use your normal account for every stage. The installer invokes sudo for system changes.

## Stages

Run one stage at a time, reading the output and repeating `./ai-box check` between stages.
Resolve failures before relying on remote access. Warnings for later stages are expected.
There is no unattended full-machine install.

| Run | What changes | Verify before continuing |
| --- | --- | --- |
| `./ai-box base` | Ubuntu upgrades and tools, unattended security updates excluding the kernel and NVIDIA packages, persistent journal, smartd and user linger | Check the upgrade dry run. Reboot at the console if required. |
| `./ai-box nvidia` | Ubuntu driver, then on the second run driver holds, persistence and optional power limit | Reboot and enrol the MOK if prompted. Repeat this stage. Check the 3090, VRAM and x16 link. |
| `./ai-box access --hostname devbox` | Tailscale SSH, OpenSSH drop-in, default-deny ufw and tailnet SSH/mosh rules | Test a second session from the Mac before closing the console. Review the access checks below. |
| `./ai-box devbox --agents` | Developer tools, shell and optional agents | Reconnect and run `ssh devbox ai-box dev-check` from the Mac. |
| `./ai-box docker` | Docker CE, NVIDIA runtime, storage dependency, log rotation and live restore | The GPU test container sees the 3090. This stage restarts Docker. |
| `./ai-box stack-init` | Create a root-only `/srv/ai/.env` with a random WebUI secret once | Use `sudoedit /srv/ai/.env` to pin `OLLAMA_VERSION` and `OPEN_WEBUI_VERSION`. Keep the generated secret. |
| `./ai-box stack` | Install Compose files, start Ollama and Open WebUI, publish the UI via Tailscale Serve | Restrict tailnet access to yourself first. Create the first administrator privately and turn off registration in the admin panel. |
| `./ai-box bench qwen3:14b 8192` | Pull the model, prompt it and append throughput and sampled peak VRAM to `/srv/ai/ops-log.md` | Confirm GPU offload in `ollama ps`. Record quality, thermals and power before and after the attended power-limit change. |
| `./ai-box ops` | Health and backup timers, USB UPS setup when detected | Configure alerts and a backup destination below. Test an actual restore, alert delivery, shutdown and recovery while present. |

## Developer workstation

After the base install you can run `./ai-box devbox` independently of the GPU, data drive,
containers or UPS. Add `--agents` to include the coding CLIs. The stage offers to switch
your login shell to Zsh and create a host-specific GitHub key. With `--yes` it sets Zsh
but skips key generation and signing. It never grants the user Docker access.

- **Ubuntu packages** provide compilers, Git LFS, delta, ccache, just, pre-commit, ShellCheck,
  shfmt, Neovim, tmux, mosh, fzf, ripgrep, fd, bat, eza, direnv and zoxide.
- **[mise](https://mise.jdx.dev/installing-mise.html)** comes from the signed apt repository via
  extrepo on a fresh box. The [server manifest](../../.config/mise/ai-box.toml) installs
  Node 22 and pnpm 10.34.5 for `portfolio-v5`, Python 3.13, Go, Rust, uv, Ruff, gh,
  Lazygit, Helix, Zellij, Atuin, Starship and yq. Review CLI pins when upgrading.
  Keep project versions in the project. Review a repo's mise file before granting trust.
- **Optional agents** include [Claude Code stable](https://code.claude.com/docs/en/setup)
  and [versioned Codex, OpenCode and RTK](../../.config/mise/ai-agents.toml). Authentication
  and hook registration are separate. Review `rtk init -g` before using it to change agent hooks.
  Treat Claude Code and Codex as external services unless separately configured and verified.
- **Shell files** are backed up alongside the originals as `*.backup-*`. Move personal
  interactive settings to `~/.zshrc.local`. The silent `.zshenv` adds mise shims and
  `~/.local/bin` for SSH commands. The interactive shell enables history search, completions,
  highlighting and autosuggestions. Review each `.envrc` before `direnv allow`. Keep
  secrets out of command arguments and history. Set the terminal font on the Mac.
  When migrating from the old Pop!_OS bootstrap, review any Linuxbrew initialization
  left in `~/.zprofile`. The installer leaves existing Homebrew packages in place.
- **Git identity** stays personal. Set `git config --global user.name` and
  `git config --global user.email` with your own values. If using SSH signing, register
  the box's public key on GitHub for both authentication and signing. Keep the private key
  on the box. Verify with `ssh -T git@github.com` and a signed test commit in a scratch repo.

From the Mac, install the [SSH host block](../../.config/ssh/config.devbox.example) with
your MagicDNS hostname and Linux username. Use `devbox` for VS Code or Cursor Remote-SSH.

```bash
ssh devbox ai-box dev-check                 # command paths and runnable runtimes
ssh devbox                                  # start an interactive shell
# On the box
tm                                          # attach to main, Ctrl-b d detaches
work                                        # fzf picker for ~/workspace directories
work portfolio-v5                           # resume that checkout's tmux session
lg                                          # Lazygit in the current checkout
dbuild pnpm build                           # foreground build in a systemd user scope
gpuq                                        # snapshot of GPU usage and power
aistack ps                                  # privileged Compose status
ai-models                                   # locally installed Ollama models
git diff --stat | ai-ask qwen3:14b          # send stdin to loopback Ollama
```

`dbuild` lowers CPU and I/O priority, starts reclaim at 24 GiB and caps one build at
32 GiB. It needs a systemd user session. Ollama defaults to 12 logical CPUs and 28 GiB
of host RAM, with one loaded model and one parallel request. These are adjustable ceilings
for the 64 GB machine. Avoid running multiple heavy builds concurrently. Keep the pnpm store
and build caches under your home directory on the OS drive.

The [OpenCode server profile](../../.config/opencode/ai-box.json) selects `ollama/qwen3:14b`
and restricts provider use to [Ollama](https://opencode.ai/docs/providers/#ollama).
Use `opencode models` after pulling the model. Project config, plugins and approved shell
commands can change what leaves the box. Review them before giving an agent private data.
For a direct local request, `ai-ask` bypasses HTTP proxies and never pulls a model.

## Access, ports and recovery

- Use a trusted console for `access`. Put a valid public key in `~/.ssh/authorized_keys`
  first. OpenSSH checks keys while Tailscale SSH uses tailnet policy. Restrict access to
  trusted identities and devices, enable SSH check mode and keep Funnel off.
- When working over LAN during setup, use a narrow exception such as
  `--lan-ssh 192.168.1.12/32` for the actual client. This rule persists across runs.
  From a tested tailnet session, remove that example with
  `sudo ufw delete allow from 192.168.1.12/32 to any port 22 proto tcp`. Review
  `sudo ufw status numbered` for earlier broad OpenSSH rules. `check` flags extra inbound
  grants. `--force` bypasses the key and session checks and can lock you out.
- Bind development servers to loopback. From the laptop, use
  `ssh -NT -o ExitOnForwardFailure=yes -L 127.0.0.1:3000:127.0.0.1:3000 devbox`
  to preview one app. Use port 11434 on both ends for the API. Close the tunnel with Ctrl-C.
  `--serve-ollama` explicitly publishes the unauthenticated API to permitted tailnet clients.
- **Port migration** — Open WebUI now uses `127.0.0.1:13000` behind
  [Tailscale Serve](https://tailscale.com/docs/features/tailscale-serve) on HTTPS 443.
  The optional LiteLLM profile uses `127.0.0.1:14000`. This leaves 3000 and 4000 for
  `portfolio-v5`. Re-run `stack` and update any old tunnels or bookmarks. The API stays on
  `127.0.0.1:11434`. [Docker's port publishing guide](https://docs.docker.com/engine/network/port-publishing/)
  explains why explicit host addresses matter. Use Docker Engine 28 or newer.
- Run `docker` again during an attended maintenance window on existing machines to install
  the mount requirement. If the data disk fails, recover via SSH, verify the mount and then
  restart Docker. The script only sets a new data root on an empty daemon. It leaves
  existing images and volumes in place. Keep Docker group access opt-in and root-equivalent.
- The installer backs up managed system files under `/var/backups/ai-box/`. Restic covers
  the stack configuration, local service secrets, WebUI data, model manifest, adapters
  under `/srv/ai/adapters` and operations log. Keep the recovery credentials offline.
  Push code to private remotes or back up unpushed work separately. The backup excludes
  model weights and does not copy your home directory.

## Secrets

Secrets never go in git. Keep them in `/etc/local-ai/` (root, mode 700, each file mode 600):

| File | Holds | Read by |
| --- | --- | --- |
| `alerts.env` | `NTFY_URL`, `NTFY_TOKEN`, `HEARTBEAT_URL`, thresholds | health and backup units |
| `restic.env` | `RESTIC_REPOSITORY`, `RESTIC_PASSWORD_FILE`, backend keys | backup unit |
| `litellm.env` | `LITELLM_MASTER_KEY`, scoped provider keys with budget caps | `litellm` (profile `frontier`) |
| `gpu.env` | `GPU_POWER_LIMIT_W` (set after the stock baseline, C13) | `nvidia-power-limit.service` |

UPS alerts come from `upsmon`, which runs as the `nut` user. Put a copy of the ntfy lines in
`/etc/nut/alerts.env` (`root:nut`, mode 640) if you want those pushed as well.

## Attended GPU-stack upgrades

Schedule regular attended kernel and driver security updates at the console or KVM.
Review the holds and unhold only the packages for the branch you intend to upgrade.

```bash
sudo apt-mark showhold                       # the held nvidia-*-<branch> packages
sudo apt update                              # unhold the reviewed driver packages first
sudo apt full-upgrade && sudo reboot         # LUKS passphrase at the console
./ai-box nvidia && ./ai-box check            # re-pin, then verify
```

## Regression checks

Run `./test.sh` with Bash, Zsh, jq, Git, Python 3 and OpenSSH available. It uses disposable
home directories and simulated privileged operations. Linux adds storage and backup checks.
The Compose plugin adds a configuration check without pulling images or starting services.

## Manual acceptance

These stay with you:

- BIOS settings: Restore on AC Power Loss, ErP off, iGPU as the primary display (C20).
- The tailnet ACL and SSH `check` mode.
- Open WebUI's first admin account.
- The KVM, which lives on its own management path.
- The recovery card.

Each of these needs a human or a decision the tracker still has open (D1–D5).
