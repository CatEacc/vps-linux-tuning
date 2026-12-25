---
name: cateacc-linux-tuning
description: >-
  Automated Linux VPS kernel tuning, BBR+fq, memory-tiered TCP buffers, 1GB Swap, Hyper-V GRO fix, and persistent outbound TCP 25 blocking skill using CatEacc/vps-linux-tuning.
  Use when the user asks an AI agent (Claude Code, Codex, Antigravity, Cursor) to optimize a Debian/Ubuntu/Alpine Linux VPS network stack, audit sysctl settings, block outbound SMTP port 25 via nftables, check REALITY SNIs, or safely roll back tuning changes.
---

# CatEacc Linux VPS Kernel Tuning Skill

Use this skill to safely inspect, tune, or roll back Linux VPS kernel and network settings using `https://github.com/CatEacc/vps-linux-tuning`.

## Safety & Prerequisites (Mandatory)

1. **Confirm target host before executing**:
   - Confirm VPS IP, SSH port, and user (`root` or `sudo`) before running remote tuning commands.
2. **Preserve snapshots and rollback path**:
   - `tune.sh 1` automatically saves original sysctl and network snapshots before writing `/etc/sysctl.d/99-zzz-network-tuning.conf`. Always inform the user that `tune.sh 4` performs a lossless rollback.
3. **Outbound TCP 25 protection**:
   - Verify persistent `nftables` blocking of outbound `TCP 25` without blocking `465 / 587 / 993`, and never flush unrelated firewall tables.

## Core Commands

```bash
# Interactive menu
bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/tune.sh)

# Non-interactive modes:
# tune.sh 1   Full memory-tiered tuning (BBR + fq + safe buffers + 1GB Swap + TCP 25 block)
# tune.sh 2   Hyper-V dynamic memory & GRO speed-drop fix
# tune.sh 3   Read-only system health check (zero modifications)
# tune.sh 4   Lossless rollback to original snapshot
```

## Verification Checklist
After running `tune.sh 1`, confirm and report:
- `sysctl net.ipv4.tcp_congestion_control` = `bbr` and `net.core.default_qdisc` = `fq`
- Swap active (if RAM <= 2 GB)
- Outbound TCP 25 blocked in `nftables` while SSH and proxy ports remain intact
