# 介绍

新买海外 VPS 后 10 秒跑完的底层内核调优脚本：自动按物理内存分档开启 **BBR + fq**、创建 1GB Swap 防 OOM、持久化封禁出站 `TCP 25` 防拖黑，并内置 **`CVE-2026-157840`（ConfusedTCP）零重启 `nftables` 防打崩规则**；改前自动留原厂快照，随时一键无损回滚。

![vps-linux-tuning 底层内核调优菜单实拍](docs/tuning_preview.png)

# 纯新手 3 步调优（10 秒完成，改坏能秒还原）

### 第 1 步：复制下面命令，粘进 VPS 的 SSH 终端回车

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/tune.sh)
```

如果你用 `Claude Code` / `Codex` / `Antigravity`，也可以直接装 Skill 或发提示词让 AI 帮你远程调优：

```bash
npx skills add CatEacc/vps-linux-tuning
```

<details>
<summary>懒得手动敲命令？复制提示词发给 AI Agent（Claude Code / Codex / Antigravity），自动备份并完成调优</summary>

```text
请读取 https://github.com/CatEacc/vps-linux-tuning 的说明与 tune.sh，帮我优化这台 Linux VPS：
1. 先跑只读体检（tune.sh 3），向我汇报当前内存、内核版本、拥塞控制与防火墙状态；
2. 经我确认后执行一键调优（tune.sh 1），自动备份原厂配置、按内存分档开启 BBR + fq、补 1GB Swap 并封禁出站 TCP 25；
3. 完成后验证 BBR、Swap、TCP 25 规则与 SSH 连通性，并告诉我原厂备份和一键回滚方式（tune.sh 4）。
```

</details>

> 还没买 VPS？自建机房推荐（含 AFF 官网同价）：[搬瓦工 BandwagonHost（优惠码 `BWHCGLUKKB` 立减 6.77%）](https://bandwagonhost.com/aff.php?aff=86554) · [DMIT 美西 / 亚太三网优化](https://www.dmit.io/aff.php?aff=27495)
>
> 需要原生双 ISP 家宽（美国 ATT / Verizon / 台湾 HiNet）或技术支持？联系 [@yuanshenSHBot](https://t.me/yuanshenSHBot)。

### 第 2 步：选 `1` 一键全套调优（先看体检可选 `3`）

- 选 `1` 会先自动备份原厂内核配置，再根据你的 VPS 内存大小（512M / 1G / 2G+）分档写入安全缓冲并开启 `BBR + fq`。
- 如果你用的是 Hyper-V 虚拟化机（部分 Windows 宿主机家宽/冷门 VPS），选 `2` 可一键排查动态内存与修复 GRO 降速。

### 第 3 步：想恢复原厂配置？随时选 `4` 一键回滚

- 调优写入独立高优先级配置 `99-zzz-network-tuning.conf`，重启不会被云厂商镜像覆盖；需要还原时重跑脚本选 `4` 即可无损恢复到改前状态。

# 核心特点

- **按物理内存分档防 OOM**：拒绝无脑套 64M/128M 大缓冲，512M / 1G / 2G+ 三档自适应，并自动补 1GB Swap 与 50M 日志上限。
- **主机级安全底线**：通过独立 `nftables` 表持久化封禁出站 `TCP 25`（保留 `465 / 587 / 993`），并自动为双栈主机挂载 **`CVE-2026-157840`（ConfusedTCP）防内核崩溃规则**（零重启、支持一键回滚）。
- **改前快照、随时回滚**：所有改动先留原厂备份，零试错成本。
- **实用独立子脚本齐全**：内置 9 大地区非 CF REALITY 域名体检（`sni-check.sh`）、屏蔽 BT、SSH 登录告警与被墙机 Argo 救活。
- **100% 纯 Shell 明文可审计**：无二进制黑盒，无多余依赖。

# 文档与在线工具

- **每日 SNI 存活看板**：[docs/SNI_STATUS.md](docs/SNI_STATUS.md)
- **开源总门户与 100 分在线自检**：[https://cateacc.github.io/](https://cateacc.github.io/) · [在线防漏自检](https://cateacc.github.io/check.html)
- **多语言文档**：[English](docs/README_EN.md)

# 帮助

```text
命令行直达模式:

  tune.sh 1                     一键全套底层调优 (BBR + fq + 分档缓冲 + 封 TCP 25)
  tune.sh 2                     Hyper-V 虚拟化专项排查与 GRO 修复
  tune.sh 3                     只读系统体检 (零修改)
  tune.sh 4                     一键回滚还原 (恢复原厂快照)

独立工具子脚本:
  scripts/sni-check.sh          9 大地区非 CF REALITY SNI 并发测速与四重体检
  scripts/block-bt.sh           屏蔽 BT 流量防版权投诉
  scripts/ssh-alert.sh          SSH 登录实时告警
  scripts/argo-rescue.sh        被墙机 / NAT 机 Cloudflare Argo 救活

反馈问题: https://github.com/CatEacc/vps-linux-tuning/issues
频道 / 群: https://t.me/CatCryptoMaster · https://t.me/loorigroup
```
