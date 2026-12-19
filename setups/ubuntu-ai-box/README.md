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

## Before any of this

Hardware acceptance (tracker Phase 3) comes first, at the console. This means Ubuntu Server
installed on the **990 PRO** with LUKS on LVM, OpenSSH ticked, no featured snaps, and the
monitor and keyboard still attached. Mount the **9100 PRO** at `/srv/ai`, then clone this
repo to `~/workspace/dotfiles`.

```bash
sudo mkfs.ext4 -L ai /dev/nvme0n1          # the 9100 PRO; confirm with lsblk -d -o NAME,MODEL first
echo 'LABEL=ai /srv/ai ext4 defaults,noatime,nofail 0 2' | sudo tee -a /etc/fstab
sudo mkdir -p /srv/ai && sudo mount /srv/ai
```

`nofail` keeps a dead models drive from dropping the box into emergency mode, which would
leave you without SSH.

## Stages

Run one stage at a time and read the output. Run `ai-box check` between stages. There is no
"all" stage on purpose: reboots and MOK enrolment need the console.

| Stage | Tracker phase | What it does | Gate before the next stage |
| --- | --- | --- | --- |
| `check` | all | Read-only PASS/WARN/FAIL report. Flags Docker ports published beyond loopback, because those bypass ufw. | No FAIL rows |
| `base` | 4 | `full-upgrade`, base packages, unattended **security** upgrades that skip the NVIDIA stack and the kernel, never auto-reboot, `needrestart` set to list only, persistent journal, smartd, linger | `unattended-upgrade --dry-run` is clean |
| `nvidia` | 4 | `ubuntu-drivers install`, then reboot and enrol the MOK at the console. Re-run it to hold every package of the driver branch, enable `nvidia-persistenced` and install the power-limit unit | `nvidia-smi` shows 24,576 MiB at x16 |
| `access` | 4 | Tailscale with SSH, a key-only sshd drop-in, ufw deny-by-default with SSH and mosh on `tailscale0` | `ssh <user>@<magicdns>` works from another device |
| `docker` | 5 | Docker CE (deb822 repo) and NVIDIA Container Toolkit. Log rotation, `live-restore`, and `data-root` on `/srv/ai` while Docker holds no images. Runs NVIDIA's GPU-in-container check | The container lists the 3090 |
| `stack` | 5 | `/srv/ai/compose.yaml` and `.env` (mode 600, generated `WEBUI_SECRET_KEY`), then Open WebUI via `tailscale serve` (never Funnel) | Open WebUI opens from a tailnet browser |
| `bench <model> [ctx]` | 5 | Pulls the model, measures tokens/s and peak VRAM, appends a row to `/srv/ai/ops-log.md` | One row each: small, primary, embedding |
| `ops` | 6 | Health timer with ntfy and a heartbeat, restic backup timer, NUT UPS shutdown | Pull-the-plug test, restore test |
| `devbox` | — | Linuxbrew and zsh stack, Claude Code (native, stable channel), `link-linux.sh`, the box's own GitHub key | `ssh devbox`, then `tm`, then `claude` |

```bash
cd ~/workspace/dotfiles/setups/ubuntu-ai-box
./ai-box check
./ai-box base
./ai-box nvidia                  # reboot at the console, enrol the MOK, then:
./ai-box nvidia
./ai-box access --lan-ssh 192.168.1.0/24 --hostname devbox   # drop --lan-ssh once Tailscale works
./ai-box docker
sudoedit /srv/ai/.env            # pin OLLAMA_VERSION / OPEN_WEBUI_VERSION
./ai-box stack
./ai-box bench qwen3:14b
./ai-box ops
./ai-box devbox
```

## Safety rails

The scripts refuse to run when a step would lock you out:

- `access` stops if `~/.ssh/authorized_keys` is empty. It also stops if you're connected over
  SSH from a non-tailnet address and haven't passed `--lan-ssh <cidr>`, since enabling ufw would
  cut that session. `--force` overrides both.
- `stack` refuses `CHANGE_ME` image tags. It warns on `latest` and `main`.
- `docker` doesn't add you to the `docker` group unless you pass `--docker-group`. That group is
  root-equivalent, and that includes any agent you run as yourself.
- Managed files are backed up to `/var/backups/ai-box/` before they're overwritten. They're kept
  out of `*.conf.d/` directories, which would read a backup sitting next to the file.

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

Unattended upgrades never touch the driver or the kernel. To move them, sit at the console or
the KVM:

```bash
sudo apt-mark showhold                       # the held nvidia-*-<branch> packages
sudo apt-mark unhold $(apt-mark showhold | grep nvidia)
sudo apt full-upgrade && sudo reboot         # LUKS passphrase at the console
./ai-box nvidia && ./ai-box check            # re-pin, then verify
```

## Not automated, on purpose

These stay with you:

- BIOS settings: Restore on AC Power Loss, ErP off, iGPU as the primary display (C20).
- The tailnet ACL and SSH `check` mode.
- Open WebUI's first admin account.
- The KVM, which lives on its own management path.
- The recovery card.

Each of these needs a human or a decision the tracker still has open (D1–D5).
