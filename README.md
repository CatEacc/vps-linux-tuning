<div align="center">

<img src="tuning_banner.svg" alt="CatEacc vps-linux-tuning Banner" width="100%" />

<br />

[![Release](https://img.shields.io/github/v/release/CatEacc/vps-linux-tuning?style=flat-square&color=f97316&label=Release)](https://github.com/CatEacc/vps-linux-tuning/releases)
[![Stars](https://img.shields.io/github/stars/CatEacc/vps-linux-tuning?style=flat-square&color=22c55e&label=Stars)](https://github.com/CatEacc/vps-linux-tuning/stargazers)
[![Linux](https://img.shields.io/badge/Linux-Debian%20%7C%20Ubuntu-3b82f6?style=flat-square&logo=linux&logoColor=white)](#)
[![Kernel](https://img.shields.io/badge/Kernel-BBR%20%2B%20FQ-22c55e?style=flat-square)](#)
[![CI Check](https://github.com/CatEacc/vps-linux-tuning/actions/workflows/ci.yml/badge.svg)](https://github.com/CatEacc/vps-linux-tuning/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-f59e0b?style=flat-square)](LICENSE)
[![Telegram](https://img.shields.io/badge/Telegram-%E7%8C%ABe%2Facc-26A5E4?style=flat-square&logo=telegram&logoColor=white)](https://t.me/CatCryptoMaster)

<p>
  <a href="#一键执行4-种模式--改前自动快照支持一键回滚"><b>一键调优</b></a> ·
  <a href="#核心解决的-6-个运维痛点"><b>6 大痛点</b></a> ·
  <a href="#参数分档对照表"><b>内存分档表</b></a> ·
  <a href="https://github.com/CatEacc/vps-xray-runbook">Xray 套件</a> ·
  <a href="https://github.com/CatEacc/vps-singbox-runbook">sing-box 套件</a> ·
  <a href="https://github.com/CatEacc/vps-clash-runbook">Clash 客户端</a> ·
  <a href="https://github.com/CatEacc/vps-ip-check">IP 体检与防泄漏规则</a>
</p>

<sub><b>纯 Linux VPS 底层内核与内存调优脚本</b> — 512M/1G 小内存分档防 OOM · <code>99-zzz</code> 防重启覆盖 · Hyper-V <code>hv_balloon</code> 与 GRO 修复 · 主机级 <code>nftables</code> 封禁出站 TCP 25 · 改前自动快照一键回滚</sub>

</div>

> - **适用系统**：Debian 11 / 12 / 13、Ubuntu 20.04 / 22.04 / 24.04（AMD64 / ARM64），纯开源 Shell 文本无闭源二进制，修改前自动保存原厂快照，随时可一键还原。

---

## 一键执行（4 种模式 · 改前自动快照支持一键回滚）

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/tune.sh)
```

![CatEacc vps-linux-tuning 终端菜单](https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/tune_menu.png)

<details>
<summary><b>系统不是 Debian / Ubuntu，或想重装干净系统？（第三方开源一键 DD 指引，仅限 KVM）</b></summary>

若当前 VPS 为 CentOS / AlmaLinux / Rocky 或脏系统，可使用开源社区维护的 [`bin456789/reinstall`](https://github.com/bin456789/reinstall) 一键重装为干净的 **Debian 12**（最推荐）或 **Ubuntu 24.04**：

> **重要提醒**：
> 1. **仅限 KVM / 独立服务器**，LXC / OpenVZ 容器切勿运行 DD 脚本（请直接在商家面板重装系统）。
> 2. **会清空整块硬盘所有数据**，操作前请确认无重要文件。
> 3. 执行 `reboot` 后等待约 5–10 分钟，用 `root` 与你设置的新密码重新登录 SSH，再运行本仓库脚本。

```bash
# 1. 下载重装脚本
curl -O https://raw.githubusercontent.com/bin456789/reinstall/main/reinstall.sh || wget -O reinstall.sh $_

# 2. 重装成 Debian 12（最推荐，把 你的新密码 换成强密码）
bash reinstall.sh debian 12 --password '你的新密码' && reboot

# 或重装成 Ubuntu 24.04
bash reinstall.sh ubuntu 24.04 --password '你的新密码' && reboot
```

</details>

---

## 核心解决的 6 个运维痛点

1. **512M / 1G 小内存防 OOM（按内存分档网络缓冲）**：
   - 不再无脑套用 64MB 缓冲区导致小内存机器并发高时触发 OOM Killer。
   - 自动识别物理内存分三档：`<=700MB`（16M/8M/256K）、`700MB~1500MB`（32M/16M/512K）、`>=1500MB`（64M/32M/1M），配合 1GB Swap 兜底与 `vm.swappiness=10`。
2. **`/etc/sysctl.d/99-zzz-network-tuning.conf` 防重启覆盖**：
   - 利用 `systemd-sysctl` 字典序加载机制排在末尾兜底，彻底防止云镜像自带的 `99-cloudimg-*.conf` / `99-sysctl.conf` 重启后覆盖调优参数。
   - 使用官方 `-` 前缀兼容不同内核模块（`-net.mptcp.enabled = 0`、`-net.netfilter.nf_conntrack_max`）。
3. **`systemd-journald` 日志与内存映射收敛**：
   - 同时锁定 `SystemMaxUse=50M`、`SystemMaxFileSize=10M`、`RuntimeMaxUse=20M`，防止小硬盘被日志写满并压低常驻 RSS。
4. **Hyper-V `hv_balloon` 动态内存回收（Memory Ballooning）排查与防护**：
   - 自动检测 `hv_balloon` 模块；在用户二次确认后自动备份 `/etc/default/grub`、写入 `modprobe` + GRUB 黑名单，并在 `update-grub` 后强校验根分区引导项（UUID / LVM 设备路径，校验失败自动回滚）。
   - *注：部分超售 Hyper-V 商家 TOS 可能不允许禁用动态内存驱动，动手前请先确认商家条款。*
5. **Hyper-V 虚拟网卡 `GRO` 合包异常修复**：
   - 自动识别默认路由网卡名（兼容 `eth0` / `ens3` / `enp0s3` 等），通过 `ethtool -K <IFACE> gro off` 关闭并注册为 `nic-gro-off.service` 开机自启。
6. **主机级默认封禁出站 `TCP 25`（防恶意发信拖黑 IP）**：
   - 使用独立 `nftables` 表（`table inet smtp_guard`）与 `smtp-guard.service` 开机持久化拒绝出站 `TCP 25`（不影响 `465`/`587`/`993` 正常加密收发信，且不影响已有防火墙表）。

---

## 命令行直达模式

```bash
# 模式 1：一键全套底层调优
bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/tune.sh) 1

# 模式 2：Hyper-V 虚拟化专项排查与加固
bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/tune.sh) 2

# 模式 3：只读系统体检（零修改）
bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/tune.sh) 3

# 模式 4：一键回滚还原（恢复脚本修改前的原厂快照）
bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/tune.sh) 4
```

---

## 参数分档对照表

| 物理内存档位 | `rmem_max` / `wmem_max` | `tcp_rmem` / `tcp_wmem` 上限 | `rmem_default` / `wmem_default` | `nf_conntrack_max` |
| :--- | :---: | :---: | :---: | :---: |
| `<= 700 MB` (512M 小鸡) | 16 MB | 8 MB | 256 KB | 65,536 |
| `700 ~ 1500 MB` (1G 机器) | 32 MB | 16 MB | 512 KB | 65,536 |
| `>= 1500 MB` (2G+ 机器) | 64 MB | 32 MB | 1 MB | 131,072 |

---

## 开源协议

MIT License · 由 [猫e/acc (CatEacc)](https://github.com/CatEacc) 维护 · TG 频道：[https://t.me/CatCryptoMaster](https://t.me/CatCryptoMaster)
