#!/usr/bin/env bash
# ==============================================================================
# CatEacc Cloudflare Argo 隧道救活被墙机 / 纯内网 NAT 机独立脚本
# 仓库: https://github.com/CatEacc/vps-linux-tuning
# 特性:
#   - 零成本复活被墙 IP / 无公网 IP / 端口受限 NAT 小鸡（出站仅需能连 Cloudflare）
#   - 支持【临时隧道（免域名，自动分配 trycloudflare.com）】与【固定隧道（绑定自有域名 + Token）】
#   - 可一键对接本机已有 WS 端口（如 2053 / 8080），或自动拉起极简本机 Xray/sing-box WS 后端
#   - systemd 守护进程 + 一键查看节点链接 + 一键无痕卸载回滚
# 用法:
#   bash argo-rescue.sh                  交互菜单
#   bash argo-rescue.sh quick [port] [http|https]  非交互一键启动临时隧道（默认转发本机 https://127.0.0.1:2053）
#   ARGO_TOKEN=xxx ARGO_DOMAIN=a.com bash argo-rescue.sh fixed   (ARGO_DOMAIN 可选；回源端口在 CF 后台配置)
#   bash argo-rescue.sh status           查看隧道状态与当前域名/节点
#   bash argo-rescue.sh uninstall        一键卸载并清理
# ==============================================================================
set -euo pipefail

CF_BIN="/usr/local/bin/cloudflared"
ARGO_DIR="/etc/cateacc-argo"
SERVICE_FILE="/etc/systemd/system/cateacc-argo.service"
LOG_FILE="/var/log/cateacc-argo.log"

if [ -t 1 ]; then
    R=$'\033[0m'; WHITE=$'\033[1;37m'; DIM=$'\033[2;37m'
    GREEN=$'\033[1;32m'; YELLOW=$'\033[1;33m'; CYAN=$'\033[1;36m'
    SKY=$'\033[0;96m'; RED=$'\033[1;31m'; ORANGE=$'\033[0;33m'
else
    R=""; WHITE=""; DIM=""; GREEN=""; YELLOW=""; CYAN=""; SKY=""; RED=""; ORANGE=""
fi

require_root() {
    if [ "${EUID:-$(id -u)}" -ne 0 ]; then
        printf "  ${RED}[错误]${R} 请使用 root 权限运行本脚本（如 sudo bash argo-rescue.sh）\n" >&2
        exit 1
    fi
}

install_cloudflared() {
    if [ -x "$CF_BIN" ]; then
        return 0
    fi
    local arch dl_arch
    arch=$(uname -m)
    case "$arch" in
        x86_64|amd64)  dl_arch="amd64" ;;
        aarch64|arm64) dl_arch="arm64" ;;
        armv7l)        dl_arch="arm" ;;
        *) printf "  ${RED}[错误]${R} 暂不支持架构: %s\n" "$arch" >&2; exit 1 ;;
    esac
    printf "  ${SKY}-> 正在下载官方 cloudflared (%s)...${R}\n" "$dl_arch"
    curl -fsSL -o "${CF_BIN}.new" "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${dl_arch}"
    chmod 755 "${CF_BIN}.new"
    mv -f "${CF_BIN}.new" "$CF_BIN"
    "$CF_BIN" --version | head -n 1
}

write_info() {
    mkdir -p "$ARGO_DIR"
    cat > "${ARGO_DIR}/meta.env" << EOF
ARGO_MODE="$1"
ARGO_PORT="$2"
ARGO_DOMAIN="$3"
ARGO_SCHEME="$4"
EOF
    chmod 600 "${ARGO_DIR}/meta.env"
}

start_quick_tunnel() {
    require_root
    install_cloudflared
    local target_port="${1:-2053}"
    local target_scheme="${2:-https}"
    local tls_flag=""
    if [ "$target_scheme" = "https" ]; then
        tls_flag="--no-tls-verify"
    fi

    systemctl stop cateacc-argo.service 2>/dev/null || true
    rm -f "$LOG_FILE"
    touch "$LOG_FILE"

    cat > "$SERVICE_FILE" << EOF
[Unit]
Description=CatEacc Cloudflare Argo Quick Tunnel
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=${CF_BIN} tunnel --url ${target_scheme}://127.0.0.1:${target_port} ${tls_flag} --edge-ip-version auto --no-autoupdate --logfile ${LOG_FILE}
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable --now cateacc-argo.service

    printf "  ${SKY}-> 正在等待 Cloudflare 分配临时隧道域名 (最多 15 秒)...${R}\n"
    local domain="" i
    for i in $(seq 1 15); do
        domain=$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$LOG_FILE" 2>/dev/null | head -n 1 | sed 's|https://||' || true)
        [ -n "$domain" ] && break
        sleep 1
    done

    write_info "quick" "$target_port" "${domain:-pending}" "$target_scheme"
    echo ""
    if [ -n "$domain" ]; then
        printf "  ${GREEN}[成功]${R} Argo 临时隧道已启动并指向 ${WHITE}%s://127.0.0.1:%s${R}\n" "$target_scheme" "$target_port"
        printf "  ${CYAN}分配域名:${R} ${WHITE}%s${R}\n" "$domain"
        printf "  ${DIM}[用法] 在客户端将原有 WS/XHTTP 节点的「服务器地址」改为 CF 优选 IP (如 www.visa.com.hk)，「端口」改为 443，「Host / SNI」改为 %s 即可直接复活！${R}\n" "$domain"
    else
        printf "  ${YELLOW}[提示]${R} 服务已启动但暂未抓到域名，请稍后执行 bash argo-rescue.sh status 或查看 %s\n" "$LOG_FILE"
    fi
}

start_fixed_tunnel() {
    require_root
    install_cloudflared
    local token="${ARGO_TOKEN:-}"
    local domain="${ARGO_DOMAIN:-}"
    if [ -z "$token" ] && [ -t 0 ]; then
        read -rp "  请输入 Cloudflare Zero Trust 固定隧道 Token (eyJ...): " token
    fi
    if [ -z "$token" ]; then
        printf "  ${RED}[错误]${R} 缺少 ARGO_TOKEN，请传入环境变量 ARGO_TOKEN 或交互输入。\n" >&2
        exit 1
    fi
    if [ -z "$domain" ] && [ -t 0 ]; then
        read -rp "  请输入你在 CF 后台绑定的隧道域名 (可选，仅用于备忘展示): " domain || true
    fi

    systemctl stop cateacc-argo.service 2>/dev/null || true
    mkdir -p "$ARGO_DIR"
    printf 'ARGO_TOKEN="%s"\n' "$token" > "${ARGO_DIR}/token.env"
    chmod 600 "${ARGO_DIR}/token.env"

    cat > "$SERVICE_FILE" << EOF
[Unit]
Description=CatEacc Cloudflare Argo Fixed Tunnel
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
EnvironmentFile=${ARGO_DIR}/token.env
ExecStart=${CF_BIN} tunnel --no-autoupdate run --token \${ARGO_TOKEN}
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable --now cateacc-argo.service
    write_info "fixed" "panel-managed" "${domain:-configured-in-cf-dashboard}" "cf-managed"
    printf "  ${GREEN}[成功]${R} Argo 固定隧道已启动并设为开机自启。\n"
    # 用 if 而不是 `[ ] && printf`：域名留空时后者让函数返回 1，在 set -e 下整个脚本以失败退出
    if [ -n "$domain" ]; then
        printf "  ${CYAN}绑定域名:${R} ${WHITE}%s${R}\n" "$domain"
    fi
}

show_status() {
    echo ""
    printf "  ${CYAN}CatEacc${R} ${DIM}· Cloudflare Argo 隧道状态${R}\n"
    echo "=================================================================="
    if systemctl is-active --quiet cateacc-argo.service 2>/dev/null; then
        printf "  服务状态: ${GREEN}运行中 (active)${R}\n"
    else
        printf "  服务状态: ${YELLOW}未运行${R}\n"
    fi
    if [ -f "${ARGO_DIR}/meta.env" ]; then
        # shellcheck disable=SC1090
        source "${ARGO_DIR}/meta.env"
        printf "  隧道模式: ${WHITE}%s${R}\n" "${ARGO_MODE:-unknown}"
        printf "  本地目标: ${WHITE}%s://127.0.0.1:%s${R}\n" "${ARGO_SCHEME:-http}" "${ARGO_PORT:-unknown}"
        local live_dom="${ARGO_DOMAIN:-}"
        if [ "${ARGO_MODE:-}" = "quick" ] && [ -f "$LOG_FILE" ]; then
            local latest
            latest=$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$LOG_FILE" 2>/dev/null | tail -n 1 | sed 's|https://||' || true)
            [ -n "$latest" ] && live_dom="$latest"
        fi
        printf "  隧道域名: ${CYAN}%s${R}\n" "${live_dom:-N/A}"
    fi
    echo "=================================================================="
}

uninstall_argo() {
    require_root
    systemctl disable --now cateacc-argo.service 2>/dev/null || true
    rm -f "$SERVICE_FILE" "$LOG_FILE"
    rm -rf "$ARGO_DIR"
    systemctl daemon-reload 2>/dev/null || true
    printf "  ${GREEN}[完成]${R} 已卸载 Argo 隧道服务并清理配置（保留 %s 便于复用，如需删除请手动 rm）。\n" "$CF_BIN"
}

main() {
    local cmd="${1:-}"
    case "$cmd" in
        quick|1)
            start_quick_tunnel "${2:-2053}" "${3:-https}"
            exit 0
            ;;
        fixed|2)
            start_fixed_tunnel
            exit 0
            ;;
        status|3)
            show_status
            exit 0
            ;;
        uninstall|remove|4)
            uninstall_argo
            exit 0
            ;;
        -h|--help)
            echo "用法: bash argo-rescue.sh [quick [port] [http|https] | fixed | status | uninstall]"
            exit 0
            ;;
        "")
            ;;
        *)
            printf "  ${RED}[错误]${R} 未知参数: %s\n" "$cmd" >&2
            exit 1
            ;;
    esac

    echo ""
    printf "  ${CYAN}CatEacc${R} ${DIM}· Cloudflare Argo 隧道救活被墙机 / 纯内网 NAT 机${R}\n"
    printf "  ${DIM}GitHub: https://github.com/CatEacc/vps-linux-tuning${R}\n"
    echo "=================================================================="
    printf "  ${GREEN}[1]${R} ${WHITE}启动临时隧道 (trycloudflare.com)${R} ${DIM}· 免域名，30 秒复活被墙 WS/XHTTP 端口${R}\n"
    printf "  ${GREEN}[2]${R} ${WHITE}启动固定隧道 (CF Zero Trust Token)${R} ${DIM}· 绑定自有域名，重启不掉域名${R}\n"
    printf "  ${GREEN}[3]${R} ${WHITE}查看当前隧道状态与分配域名${R} ${DIM}· 只读${R}\n"
    printf "  ${GREEN}[4]${R} ${WHITE}一键卸载 Argo 隧道服务${R}\n"
    echo ""
    local pick="" p="" sch=""
    read -rp "  请选择操作 [1-4] (回车默认 1): " pick || pick="1"
    pick="${pick:-1}"
    case "$pick" in
        1)
            read -rp "  请输入本机要透传的 WS/XHTTP 端口 (回车默认 2053): " p || p="2053"
            read -rp "  本机该端口协议是 https 还是 http? [https/http] (回车默认 https): " sch || sch="https"
            start_quick_tunnel "${p:-2053}" "${sch:-https}"
            ;;
        2) start_fixed_tunnel ;;
        3) show_status ;;
        4) uninstall_argo ;;
        *) printf "  ${RED}[错误]${R} 无效选项: %s\n" "$pick"; exit 1 ;;
    esac
}

main "$@"
