# 介绍

超省心的 Linux 服务器内核调优与防封一键脚本；自动开启 BBR + fq、小内存防 OOM、封禁 TCP 25 与 SNI 测速

# 特点

- 改前自动原厂快照，支持一键无损回滚
- 自动开启 BBR + fq 队列调度
- 512M / 1G / 2G+ 物理内存三档自适应缓冲
- 自动创建 1GB Swap 防止小鸡 OOM 强杀
- 99-zzz-network-tuning.conf 防止重启被云镜像覆盖
- Journald 日志限容 50M 防止写爆小硬盘
- 主机级 nftables 持久化封禁出站 TCP 25
- 保留 465 / 587 / 993 正常加密发信不受影响
- Hyper-V hv_balloon 动态内存排查与 GRO 修复
- 内置独立 sni-check.sh 四重 REALITY 域名体检
- 100% 纯 Shell 明文可审计

# 设计理念

设计理念为：**按内存分档、防重启覆盖、改坏能秒还原**

网上很多调优脚本不管机器多大内存，一律无脑写入 64M/128M 大缓冲，512M 小鸡高并发直接 OOM 失联。

本脚本严格按物理内存分档、改前自动备份原厂配置，并把出站 TCP 25 防拖黑与 Hyper-V 常见坑做成一键项，随时可零风险回滚。

# 文档

门户与在线防漏自检：https://cateacc.github.io/

每日 SNI 存活看板：[SNI_STATUS.md](SNI_STATUS.md) · [English](README_EN.md)

原生双 ISP 家宽（美国 ATT / Verizon / 台湾 HiNet，合租/独享按需定制，私信看实测与报价）：https://t.me/yuanshenSHBot

# 安装

交互菜单版（4 种模式，改前自动快照）：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/tune.sh)
```

# 帮助

```text
命令行直达模式:

  tune.sh 1                     一键全套底层调优 (BBR + fq + 分档缓冲 + 封 TCP 25)
  tune.sh 2                     Hyper-V 虚拟化专项排查与 GRO 修复
  tune.sh 3                     只读系统体检 (零修改)
  tune.sh 4                     一键回滚还原 (恢复原厂快照)

独立工具子脚本:
  sni-check.sh                  9 大地区非 CF REALITY SNI 并发测速与四重体检
  sni-check.sh <domain>         直接体检指定域名 (通过退出码 0，告警退出码 1)

反馈问题: https://github.com/CatEacc/vps-linux-tuning/issues
频道 / 群: https://t.me/CatCryptoMaster · https://t.me/loorigroup
```
