<div align="center">

<img src="tuning_banner.svg" alt="CatEacc vps-linux-tuning Banner" width="100%" />

<br />

[![Release](https://img.shields.io/github/v/release/CatEacc/vps-linux-tuning?style=flat-square&color=f97316&label=Release)](https://github.com/CatEacc/vps-linux-tuning/releases)
[![Stars](https://img.shields.io/github/stars/CatEacc/vps-linux-tuning?style=flat-square&color=22c55e&label=Stars)](https://github.com/CatEacc/vps-linux-tuning/stargazers)
[![Linux](https://img.shields.io/badge/Linux-Debian%20%7C%20Ubuntu-3b82f6?style=flat-square&logo=linux&logoColor=white)](#)
[![Kernel](https://img.shields.io/badge/Kernel-BBR%20%2B%20FQ-22c55e?style=flat-square)](#)
[![CI Check](https://img.shields.io/github/actions/workflow/status/CatEacc/vps-linux-tuning/ci.yml?style=flat-square&label=CI)](https://github.com/CatEacc/vps-linux-tuning/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-f59e0b?style=flat-square)](LICENSE)

<p>
  <a href="README.md"><b>中文文档</b></a> ·
  <a href="#quick-start"><b>Quick Start</b></a> ·
  <a href="#what-it-tunes"><b>What It Tunes</b></a> ·
  <a href="SNI_STATUS.md"><b>Daily SNI Monitor</b></a> ·
  <a href="#faq"><b>FAQ</b></a> ·
  <a href="https://cateacc.github.io/"><b>Portal</b></a>
</p>

<sub><b>Pure Linux VPS kernel & memory tuning script</b> — BBR + FQ congestion control, memory-tiered anti-OOM TCP buffers (512MB / 1GB / 2GB+), <code>99-zzz</code> reboot-safe persistence, Hyper-V <code>hv_balloon</code> & GRO fixes, persistent host-level <code>nftables</code> outbound TCP 25 blocking, and automatic pre-change snapshot with one-click rollback.</sub>

</div>

---

## Quick Start

Run as `root` on Debian 11/12/13 or Ubuntu 20.04/22.04/24.04 (AMD64 / ARM64):

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/tune.sh)
```

Before changing any kernel parameter, `tune.sh` saves a snapshot of your original configuration so you can roll back cleanly at any time.

---

## What It Tunes

| Area | Behavior | Why It Matters |
| :--- | :--- | :--- |
| **Congestion Control** | Enables `BBR` + `fq` qdisc | Dramatically improves throughput and tail latency on cross-border high-RTT links |
| **Memory-Tiered Buffers** | Scales `rmem_max` / `wmem_max` / `tcp_rmem` / `tcp_wmem` by physical RAM | Prevents OOM kills on 512MB-1GB VPS caused by blindly pasting 64MB buffer snippets |
| **Reboot Persistence** | Writes to `/etc/sysctl.d/99-zzz-vps-tuning.conf` | Ensures cloud-init or distro defaults do not override your tuning after reboot |
| **Outbound TCP 25 Guard** | Independent persistent `nftables` table (`smtp-guard.service`) | Blocks outbound plaintext SMTP (`TCP 25`) to prevent spam-related VPS suspension while keeping `465`/`587`/`993` open |
| **Journald & Swap** | Caps systemd journal size and configures safe swappiness | Prevents log growth from filling small VPS root disks |
| **LXC / Docker & Hyper-V Safety** | Gracefully skips read-only container sysctls; handles Hyper-V `hv_balloon` and GRO issues | Safe to run on both KVM and container-based VPS |
| **Standalone Sub-Scripts** | Includes reusable REALITY SNI probe and BT blocking helper scripts | Zero-intrusion utilities callable from other deployment workflows |

---

## FAQ

### Is it safe on 512MB or 1GB low-RAM VPS?
Yes. Unlike one-size-fits-all sysctl scripts that set huge 64MB socket buffers and crash small servers under load, `tune.sh` detects total physical memory and applies conservative anti-OOM buffer tiers automatically.

### Will blocking outbound TCP 25 break my normal email client?
No. Only plaintext SMTP port `25` is blocked. Encrypted submission and retrieval ports (`465`, `587`, `993`) remain untouched.

### Can I revert the changes if something behaves unexpectedly?
Yes. `tune.sh` automatically snapshots your original settings before applying changes and provides a one-click rollback mode in the interactive menu.

---

## CatEacc Open-Source Suite

| Repository | Purpose |
| :--- | :--- |
| [CatEacc/vps-linux-tuning](https://github.com/CatEacc/vps-linux-tuning) | Linux kernel BBR + FQ tuning, anti-OOM buffers, and TCP 25 guard |
| [CatEacc/vps-xray-runbook](https://github.com/CatEacc/vps-xray-runbook) | Xray-core & 3x-ui one-click deployment (`setup.sh` & `pure.sh`) |
| [CatEacc/vps-singbox-runbook](https://github.com/CatEacc/vps-singbox-runbook) | sing-box v1.14.8 zero-deprecation single-binary deployment (`singbox.sh`) |
| [CatEacc/vps-clash-runbook](https://github.com/CatEacc/vps-clash-runbook) | Clash / Mihomo / FlClash / Shadowrocket / v2rayN client setup & AI anti-leak rules |
| [CatEacc/vps-ip-check](https://github.com/CatEacc/vps-ip-check) | Multi-database IP quality inspection, VPS leak audit, and Claude OTLP/Datadog telemetry check |
