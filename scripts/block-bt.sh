#!/usr/bin/env bash
# ==============================================================================
# CatEacc VPS 一键禁用 BT / 磁力 / PT (P2P 下载) 宿主机防火墙独立脚本
# 仓库: https://github.com/CatEacc/vps-linux-tuning
# 特性:
#   - 独立 iptables 链 (CATEACC_BT_BLOCK)，绝不清空现有防火墙规则或影响代理服务
#   - 拦截常见 BT/PT/DHT 端口 + 内核级载荷关键词 (BitTorrent / announce / info_hash / magnet: 等)
#   - 支持 systemd 开机持久化与一键无痕卸载回滚
# 用法:
#   bash block-bt.sh           交互菜单
#   bash block-bt.sh enable    非交互一键开启 BT/PT/磁力 封禁并持久化
#   bash block-bt.sh status    查看当前规则状态与拦截计数
#   bash block-bt.sh disable   一键卸载封禁规则与开机服务
# ==============================================================================
set -euo pipefail

CHAIN_NAME="CATEACC_BT_BLOCK"
HELPER_BIN="/usr/local/sbin/cateacc-bt-block.sh"
SERVICE_FILE="/etc/systemd/system/cateacc-bt-block.service"

if [ -t 1 ]; then
    R=$'\033[0m'; WHITE=$'\033[1;37m'; DIM=$'\033[2;37m'
    GREEN=$'\033[1;32m'; YELLOW=$'\033[1;33m'; CYAN=$'\033[1;36m'
    SKY=$'\033[0;96m'; RED=$'\033[1;31m'; ORANGE=$'\033[0;33m'
else
    R=""; WHITE=""; DIM=""; GREEN=""; YELLOW=""; CYAN=""; SKY=""; RED=""; ORANGE=""
fi

require_root() {
    if [ "${EUID:-$(id -u)}" -ne 0 ]; then
        printf "  ${RED}[错误]${R} 请使用 root 权限运行本脚本（如 sudo bash block-bt.sh）\n" >&2
        exit 1
    fi
}

ensure_iptables() {
    if ! command -v iptables >/dev/null 2>&1; then
        if command -v apt-get >/dev/null 2>&1; then
            DEBIAN_FRONTEND=noninteractive apt-get update -y >/dev/null 2>&1 || true
            DEBIAN_FRONTEND=noninteractive apt-get install -y iptables >/dev/null 2>&1 || true
        elif command -v dnf >/dev/null 2>&1; then
            dnf install -y iptables >/dev/null 2>&1 || true
        elif command -v yum >/dev/null 2>&1; then
            yum install -y iptables >/dev/null 2>&1 || true
        elif command -v apk >/dev/null 2>&1; then
            apk add --no-cache iptables >/dev/null 2>&1 || true
        fi
    fi
    if ! command -v iptables >/dev/null 2>&1; then
        printf "  ${RED}[错误]${R} 未检测到 iptables，无法配置防火墙规则。\n" >&2
        exit 1
    fi
}

write_helper_script() {
    mkdir -p /usr/local/sbin
    cat > "$HELPER_BIN" << 'HELPEREOF'
#!/usr/bin/env bash
set -euo pipefail

CHAIN="CATEACC_BT_BLOCK"
ACTION="${1:-apply}"

BT_KEYWORDS=(
    "BitTorrent"
    "BitTorrent protocol"
    "peer_id="
    ".torrent"
    "announce.php?passkey="
    "torrent"
    "announce"
    "info_hash"
    "get_peers"
    "find_node"
    "magnet:"
)

apply_for_cmd() {
    local ipt="$1"
    command -v "$ipt" >/dev/null 2>&1 || return 0

    "$ipt" -N "$CHAIN" 2>/dev/null || "$ipt" -F "$CHAIN"

    # 1. 常见 BT / PT / DHT / Transmission 端口拦截
    "$ipt" -A "$CHAIN" -p tcp --dport 6881:6999 -j DROP
    "$ipt" -A "$CHAIN" -p udp --dport 6881:6999 -j DROP
    "$ipt" -A "$CHAIN" -p tcp --dport 51413 -j DROP
    "$ipt" -A "$CHAIN" -p udp --dport 51413 -j DROP

    # 2. 载荷关键词拦截（需内核支持 xt_string，不支持时自动降级跳过）
    local kw
    for kw in "${BT_KEYWORDS[@]}"; do
        "$ipt" -A "$CHAIN" -m string --algo bm --string "$kw" -j DROP 2>/dev/null || break
    done

    "$ipt" -A "$CHAIN" -j RETURN

    # 挂载到 OUTPUT 与 FORWARD 链首（幂等检查，绝不清空原有规则）
    "$ipt" -C OUTPUT -j "$CHAIN" 2>/dev/null || "$ipt" -I OUTPUT 1 -j "$CHAIN"
    "$ipt" -C FORWARD -j "$CHAIN" 2>/dev/null || "$ipt" -I FORWARD 1 -j "$CHAIN"
}

remove_for_cmd() {
    local ipt="$1"
    command -v "$ipt" >/dev/null 2>&1 || return 0

    while "$ipt" -C OUTPUT -j "$CHAIN" 2>/dev/null; do
        "$ipt" -D OUTPUT -j "$CHAIN" || break
    done
    while "$ipt" -C FORWARD -j "$CHAIN" 2>/dev/null; do
        "$ipt" -D FORWARD -j "$CHAIN" || break
    done
    "$ipt" -F "$CHAIN" 2>/dev/null || true
    "$ipt" -X "$CHAIN" 2>/dev/null || true
}

case "$ACTION" in
    apply)
        apply_for_cmd iptables
        apply_for_cmd ip6tables
        ;;
    remove)
        remove_for_cmd iptables
        remove_for_cmd ip6tables
        ;;
    *)
        echo "Usage: $0 {apply|remove}" >&2
        exit 1
        ;;
esac
HELPEREOF
    chmod 755 "$HELPER_BIN"
}

enable_block() {
    require_root
    ensure_iptables
    printf "  ${SKY}-> 正在写入独立 BT / 磁力 / PT 宿主机拦截链 (${WHITE}%s${SKY})...${R}\n" "$CHAIN_NAME"
    write_helper_script
    "$HELPER_BIN" apply

    if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
        cat > "$SERVICE_FILE" << EOF
[Unit]
Description=CatEacc Host-Level BT/PT/Magnet Blocker
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=${HELPER_BIN} apply
ExecStop=${HELPER_BIN} remove
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
        systemctl daemon-reload
        systemctl enable --now cateacc-bt-block.service >/dev/null 2>&1 || true
    fi

    local rule_cnt
    rule_cnt=$(iptables -S "$CHAIN_NAME" 2>/dev/null | grep -c ' -j DROP' || true)
    printf "  ${GREEN}[完成]${R} 已启用宿主机 BT / 磁力 / PT 封禁（IPv4 有效拦截规则: ${WHITE}%s${R} 条，已配置开机自启）。\n" "$rule_cnt"
    if [ "${rule_cnt:-0}" -le 4 ]; then
        printf "  ${YELLOW}[提示]${R} 当前内核未加载 xt_string 模块，已自动启用端口级拦截；建议同时在 Xray/sing-box 路由层开启 protocol=bittorrent 拦截。\n"
    else
        printf "  ${DIM}[建议] 宿主机防火墙可拦绝大部分明文 BT/DHT/Tracker 流量；配合 Xray/sing-box 路由层 protocol=bittorrent 效果最完整。${R}\n"
    fi
}

disable_block() {
    require_root
    printf "  ${SKY}-> 正在卸载 BT / 磁力 / PT 拦截规则与开机服务...${R}\n"
    if command -v systemctl >/dev/null 2>&1 && [ -f "$SERVICE_FILE" ]; then
        systemctl disable --now cateacc-bt-block.service >/dev/null 2>&1 || true
        rm -f "$SERVICE_FILE"
        systemctl daemon-reload 2>/dev/null || true
    fi
    if [ -x "$HELPER_BIN" ]; then
        "$HELPER_BIN" remove || true
        rm -f "$HELPER_BIN"
    else
        for ipt in iptables ip6tables; do
            command -v "$ipt" >/dev/null 2>&1 || continue
            while "$ipt" -C OUTPUT -j "$CHAIN_NAME" 2>/dev/null; do "$ipt" -D OUTPUT -j "$CHAIN_NAME" || break; done
            while "$ipt" -C FORWARD -j "$CHAIN_NAME" 2>/dev/null; do "$ipt" -D FORWARD -j "$CHAIN_NAME" || break; done
            "$ipt" -F "$CHAIN_NAME" 2>/dev/null || true
            "$ipt" -X "$CHAIN_NAME" 2>/dev/null || true
        done
    fi
    printf "  ${GREEN}[完成]${R} 已彻底移除 ${WHITE}%s${R} 规则链与 systemd 服务，未影响其他防火墙规则。\n" "$CHAIN_NAME"
}

show_status() {
    echo ""
    printf "  ${CYAN}CatEacc${R} ${DIM}· 宿主机 BT / 磁力 / PT 封禁状态${R}\n"
    echo "=================================================================="
    if command -v iptables >/dev/null 2>&1 && iptables -L "$CHAIN_NAME" -n -v >/dev/null 2>&1; then
        printf "  IPv4 状态: ${GREEN}已启用${R}\n"
        iptables -L "$CHAIN_NAME" -n -v
    else
        printf "  IPv4 状态: ${YELLOW}未启用${R}\n"
    fi
    if command -v systemctl >/dev/null 2>&1 && [ -f "$SERVICE_FILE" ]; then
        printf "  开机自启 : ${GREEN}%s${R}\n" "$(systemctl is-enabled cateacc-bt-block.service 2>/dev/null || echo unknown)"
    else
        printf "  开机自启 : ${YELLOW}未安装${R}\n"
    fi
    echo "=================================================================="
}

show_usage() {
    cat << 'EOF'
CatEacc VPS 一键禁用 BT / 磁力 / PT (P2P 下载) 独立脚本
仓库: https://github.com/CatEacc/vps-linux-tuning

用法:
  bash block-bt.sh           交互菜单
  bash block-bt.sh enable    一键开启 BT/PT/磁力 封禁并配置开机自启（非交互，适合其他脚本调用）
  bash block-bt.sh status    查看当前拦截规则与命中计数
  bash block-bt.sh disable   一键卸载并恢复原状
  bash block-bt.sh -h        显示本帮助信息
EOF
}

main() {
    local arg="${1:-}"
    case "$arg" in
        enable|install|on|1)
            enable_block
            exit 0
            ;;
        disable|uninstall|off|2)
            disable_block
            exit 0
            ;;
        status|check|3)
            show_status
            exit 0
            ;;
        -h|--help)
            show_usage
            exit 0
            ;;
        "")
            ;;
        *)
            printf "  ${RED}[错误]${R} 未知参数: %s\n" "$arg" >&2
            show_usage
            exit 1
            ;;
    esac

    echo ""
    printf "  ${CYAN}CatEacc${R} ${DIM}· VPS 一键禁用 BT / 磁力 / PT (P2P 下载) 宿主机防护${R}\n"
    printf "  ${DIM}GitHub: https://github.com/CatEacc/vps-linux-tuning${R}\n"
    echo "=================================================================="
    printf "  ${GREEN}[1]${R} ${WHITE}开启 BT / 磁力 / PT 封禁${R} ${DIM}· 独立防火墙链 + 开机自启（不破坏现有规则）${R}\n"
    printf "  ${GREEN}[2]${R} ${WHITE}一键卸载并恢复原状${R} ${DIM}· 清除拦截链与 systemd 服务${R}\n"
    printf "  ${GREEN}[3]${R} ${WHITE}查看当前拦截状态与计数${R} ${DIM}· 只读${R}\n"
    echo ""
    local choice=""
    read -rp "  请输入选项 [1-3] (回车默认 1): " choice || choice="1"
    choice="${choice:-1}"
    case "$choice" in
        1) enable_block ;;
        2) disable_block ;;
        3) show_status ;;
        *) printf "  ${RED}[错误]${R} 无效选项: %s\n" "$choice"; exit 1 ;;
    esac
}

main "$@"
