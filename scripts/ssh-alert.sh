#!/usr/bin/env bash
# ==============================================================================
# CatEacc SSH 登录 Telegram 实时推送告警脚本（PAM 异步非阻塞，绝不卡死登录）
# 仓库: https://github.com/CatEacc/vps-linux-tuning
# 用法:
#   安装: bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/scripts/ssh-alert.sh)
#   卸载: bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/scripts/ssh-alert.sh) --uninstall
# ==============================================================================
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "[错误] 请使用 root 权限运行本脚本。" >&2
    exit 1
fi

HOOK_DIR="/opt/cateacc"
HOOK_SCRIPT="${HOOK_DIR}/ssh-login-alert.sh"
ENV_FILE="/etc/cateacc-ssh-alert.env"
PAM_FILE="/etc/pam.d/sshd"
PAM_LINE="session optional pam_exec.so seteuid ${HOOK_SCRIPT}"

uninstall_alert() {
    if [ -f "$PAM_FILE" ] && grep -Fq "$HOOK_SCRIPT" "$PAM_FILE"; then
        cp -a "$PAM_FILE" "${PAM_FILE}.bak_$(date +%Y%m%d%H%M%S)"
        grep -Fv "$HOOK_SCRIPT" "$PAM_FILE" > "${PAM_FILE}.tmp" && mv "${PAM_FILE}.tmp" "$PAM_FILE"
        echo "[完成] 已从 ${PAM_FILE} 移除 PAM 告警钩子。"
    fi
    rm -f "$HOOK_SCRIPT" "$ENV_FILE"
    echo "[完成] 已清理 ${HOOK_SCRIPT} 与凭据配置。"
    exit 0
}

if [ "${1:-}" = "--uninstall" ] || [ "${1:-}" = "uninstall" ]; then
    uninstall_alert
fi

if ! command -v curl >/dev/null 2>&1; then
    echo "[错误] 缺少 curl，请先安装 curl。" >&2
    exit 1
fi

if [ ! -f "$PAM_FILE" ]; then
    echo "[错误] 未找到 ${PAM_FILE}，当前系统可能未启用 PAM sshd。" >&2
    exit 1
fi

echo "=================================================================="
echo "  CatEacc · SSH 登录 Telegram 实时告警安装器（异步非阻塞）"
echo "=================================================================="
TG_TOKEN="${TG_TOKEN:-}"
TG_CHAT_ID="${TG_CHAT_ID:-}"
SERVER_ALIAS="${SERVER_ALIAS:-}"

if [ -z "$TG_TOKEN" ]; then
    read -rp "请输入 Telegram Bot Token (从 @BotFather 获取): " TG_TOKEN
fi
if [ -z "$TG_CHAT_ID" ]; then
    read -rp "请输入接收告警的 Chat ID (个人或群组数字 ID): " TG_CHAT_ID
fi
if [ -z "$SERVER_ALIAS" ]; then
    DEF_HOST=$(hostname 2>/dev/null || echo "vps")
    read -rp "请输入本机备注名 (回车默认 ${DEF_HOST}): " SERVER_ALIAS
    SERVER_ALIAS="${SERVER_ALIAS:-$DEF_HOST}"
fi

TG_TOKEN=$(printf '%s' "$TG_TOKEN" | tr -d '[:space:]')
TG_CHAT_ID=$(printf '%s' "$TG_CHAT_ID" | tr -d '[:space:]')
if [ -z "$TG_TOKEN" ] || [ -z "$TG_CHAT_ID" ]; then
    echo "[错误] Bot Token 或 Chat ID 不能为空。" >&2
    exit 1
fi

mkdir -p "$HOOK_DIR"
cat << EOF > "$ENV_FILE"
TG_TOKEN='${TG_TOKEN}'
TG_CHAT_ID='${TG_CHAT_ID}'
SERVER_ALIAS='${SERVER_ALIAS}'
EOF
chmod 600 "$ENV_FILE"

cat << 'HOOK' > "$HOOK_SCRIPT"
#!/usr/bin/env bash
# Strictly non-blocking PAM SSH login notifier (never blocks or fails SSH login)
[ "${PAM_TYPE:-}" = "open_session" ] || exit 0
[ -r /etc/cateacc-ssh-alert.env ] || exit 0
# shellcheck disable=SC1091
. /etc/cateacc-ssh-alert.env

CURL_BIN="/usr/bin/curl"
[ -x "$CURL_BIN" ] || CURL_BIN="$(command -v curl 2>/dev/null || true)"
[ -n "$CURL_BIN" ] || exit 0

NOW_STR="$(/bin/date '+%Y-%m-%d %H:%M:%S %Z' 2>/dev/null || date '+%Y-%m-%d %H:%M:%S')"
HOST_LABEL="${SERVER_ALIAS:-$(hostname 2>/dev/null || echo vps)}"
LOGIN_USER="${PAM_USER:-unknown}"
SRC_IP="${PAM_RHOST:-local}"

MSG="[SSH 登录告警]
主机: ${HOST_LABEL}
用户: ${LOGIN_USER}
来源 IP: ${SRC_IP}
时间: ${NOW_STR}"

(
    "$CURL_BIN" -fsS --max-time 3 --connect-timeout 2 \
        -X POST "https://api.telegram.org/bot${TG_TOKEN}/sendMessage" \
        --data-urlencode "chat_id=${TG_CHAT_ID}" \
        --data-urlencode "text=${MSG}" \
        --data-urlencode "disable_web_page_preview=true" \
        >/dev/null 2>&1 || true
) >/dev/null 2>&1 &

exit 0
HOOK
chmod 700 "$HOOK_SCRIPT"

if ! grep -Fq "$HOOK_SCRIPT" "$PAM_FILE"; then
    cp -a "$PAM_FILE" "${PAM_FILE}.bak_$(date +%Y%m%d%H%M%S)"
    printf '\n# CatEacc SSH Login Telegram Alert (non-blocking)\n%s\n' "$PAM_LINE" >> "$PAM_FILE"
fi

echo "-> 正在发送一条测试消息到 Telegram..."
if curl -fsS --max-time 6 -X POST "https://api.telegram.org/bot${TG_TOKEN}/sendMessage" \
    --data-urlencode "chat_id=${TG_CHAT_ID}" \
    --data-urlencode "text=[CatEacc SSH 告警测试] 主机 ${SERVER_ALIAS} 已启用 SSH 登录实时通知（异步非阻塞）。" \
    >/dev/null 2>&1; then
    echo "[成功] 测试消息发送成功！以后任何 SSH 登录都会实时推送到你的 Telegram。"
else
    echo "[警告] 测试消息发送失败（请检查 Bot Token / Chat ID 或网络），但已按非阻塞模式挂载，绝不会影响 SSH 正常登录。" >&2
fi
echo "-> 卸载命令: bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/scripts/ssh-alert.sh) --uninstall"
