#!/usr/bin/env bash
# ==============================================================================
# CatEacc REALITY 优选 SNI 测速与域名四重体检独立脚本（纯只读 · 零配置修改）
# 仓库: https://github.com/CatEacc/vps-linux-tuning
# 用法:
#   1) 交互测速与体检: bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/scripts/sni-check.sh)
#   2) 检测指定域名:   bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/scripts/sni-check.sh) www.example.com
#   3) 输出最优域名:   bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/scripts/sni-check.sh) --best
# ==============================================================================
set -euo pipefail
export PYTHONUTF8=1
export PYTHONIOENCODING=utf-8

if [ -t 1 ]; then
    R=$'\033[0m'; WHITE=$'\033[1;37m'; DIM=$'\033[2;37m'
    GREEN=$'\033[1;32m'; YELLOW=$'\033[1;33m'; CYAN=$'\033[1;36m'
    SKY=$'\033[0;96m'; RED=$'\033[1;31m'; ORANGE=$'\033[0;33m'
else
    R=""; WHITE=""; DIM=""; GREEN=""; YELLOW=""; CYAN=""; SKY=""; RED=""; ORANGE=""
fi

clean_domain() {
    local d="$1"
    d="${d#https://}"
    d="${d#http://}"
    d="${d%%/*}"
    d="${d%%:*}"
    printf '%s' "$d" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]'
}

require_python3() {
    if ! command -v python3 >/dev/null 2>&1; then
        printf "  ${RED}[错误]${R} 当前系统缺少 python3，请先执行: apt-get update && apt-get install -y python3\n" >&2
        exit 1
    fi
}

verify_reality_sni() {
    local target_sni="$1"
    printf "  ${SKY}-> 正在对 ${WHITE}%s${SKY} 执行实时四重复检 (TLS 1.3+H2 / HTTP 200 / 非 CF / 无国内 CDN / 大陆可达)...${R}\n" "$target_sni"
    local chk_out
    chk_out=$(SNI_TEST="$target_sni" python3 - << 'CHKPY'
import os, ssl, socket, time, json, http.client, urllib.request
h = os.environ["SNI_TEST"].strip()
ctx = ssl.create_default_context()
ctx.set_alpn_protocols(["h2", "http/1.1"])
t0 = time.monotonic()
try:
    with socket.create_connection((h, 443), timeout=3.5) as sock:
        with ctx.wrap_socket(sock, server_hostname=h) as ss:
            rtt = (time.monotonic() - t0) * 1000
            ver, alpn = ss.version(), ss.selected_alpn_protocol()
    http_code = 0
    location = ""
    cdn = "Direct"
    try:
        conn = http.client.HTTPSConnection(h, timeout=3.0)
        conn.request("HEAD", "/", headers={"User-Agent": "Mozilla/5.0"})
        resp = conn.getresponse()
        http_code = resp.status
        hdrs = {k.lower(): v for k, v in resp.getheaders()}
        location = hdrs.get("location", "")
        conn.close()
        srv = hdrs.get("server", "").lower()
        via = hdrs.get("via", "").lower()
        served = hdrs.get("x-served-by", "").lower()
        if "cf-ray" in hdrs or "cf-cache-status" in hdrs or "cloudflare" in srv:
            cdn = "CF"
        elif "x-akamai-transformed" in hdrs or "akamai-grn" in hdrs or "akamai" in srv:
            cdn = "Akamai"
        elif "x-fastly-request-id" in hdrs or "fastly-restarts" in hdrs or "fastly" in srv or "cache-" in served:
            cdn = "Fastly"
        elif "x-amz-cf-id" in hdrs or "x-amz-cf-pop" in hdrs or "cloudfront" in via or "cloudfront" in srv:
            cdn = "CloudFront"
        elif any(k in hdrs for k in ("x-iinfo", "x-sucuri-id", "x-azure-ref", "x-vercel-id", "x-nf-request-id", "x-pantheon-styx-hostname")):
            cdn = "EntCDN"
        if cdn == "Direct":
            try:
                dreq = urllib.request.Request(f"https://dns.google/resolve?name={h}&type=A", headers={"User-Agent": "CatEacc-SNI-Check/2.0"})
                doh = json.loads(urllib.request.urlopen(dreq, timeout=2.5).read().decode("utf-8", errors="ignore"))
                cnames = " ".join(a.get("data", "").lower() for a in doh.get("Answer", []) if a.get("type") == 5)
                if "cloudflare" in cnames:
                    cdn = "CF"
                elif any(k in cnames for k in ("akamai", "edgekey", "edgesuite", "akamaiedge", "akadns")):
                    cdn = "Akamai"
                elif "fastly" in cnames:
                    cdn = "Fastly"
                elif "cloudfront" in cnames:
                    cdn = "CloudFront"
                elif any(k in cnames for k in ("incapdns", "imperva", "edgecast", "azureedge", "azurefd", "pantheonsite", "stackpath", "cdn77", "bunnycdn", "sucuri", "adobeaemcloud")):
                    cdn = "EntCDN"
            except Exception:
                pass
    except Exception:
        pass

    cn_note = "国内探针暂跳过"
    cn_warn = ""
    try:
        payload = json.dumps({
            "type": "http", "target": h, "locations": [{"country": "CN"}], "limit": 2,
            "measurementOptions": {"protocol": "HTTPS", "port": 443, "request": {"method": "HEAD", "path": "/"}}
        }).encode()
        req = urllib.request.Request(
            "https://api.globalping.io/v1/measurements",
            data=payload,
            headers={"Content-Type": "application/json", "User-Agent": "CatEacc-SNI-Check/1.0"}
        )
        mid = json.loads(urllib.request.urlopen(req, timeout=5).read().decode()).get("id")
        if mid:
            finished = None
            for _ in range(12):
                time.sleep(1.0)
                r = json.loads(urllib.request.urlopen(f"https://api.globalping.io/v1/measurements/{mid}", timeout=5).read().decode())
                if r.get("status") == "finished":
                    finished = r.get("results", [])
                    break
            if finished is None:
                cn_warn = "中国大陆探针超时未响应，疑似已被 GFW 阻断或国内无法访问"
            elif finished:
                ok_cnt, cn_cdn_ip = 0, ""
                for item in finished:
                    rr = item.get("result", {})
                    if rr.get("status") == "finished" and rr.get("statusCode"):
                        ok_cnt += 1
                    rip = rr.get("resolvedAddress", "")
                    if rip and not cn_cdn_ip:
                        try:
                            cc = urllib.request.urlopen(f"https://ipinfo.io/{rip}/country", timeout=2.5).read().decode().strip()
                            if cc == "CN":
                                cn_cdn_ip = rip
                        except Exception:
                            pass
                if cn_cdn_ip:
                    cn_warn = f"中国大陆解析到境内 IP ({cn_cdn_ip})，存在国内 CDN，严禁用于 REALITY"
                elif ok_cnt == 0:
                    cn_warn = f"中国大陆探针 0/{len(finished)} 可达，疑似已被 GFW 阻断或 SNI 封锁"
                else:
                    cn_note = f"国内直连可达 {ok_cnt}/{len(finished)} | 无境内 CDN"
    except Exception:
        pass

    warns = []
    if ver != "TLSv1.3":
        warns.append(f"TLS={ver}(非TLSv1.3)")
    if alpn != "h2":
        warns.append(f"ALPN={alpn}(非h2)")
    if http_code in (301, 302, 307, 308):
        loc = (location or "").strip()
        if loc.startswith("http://") or loc.startswith("https://"):
            loc_host = loc.split("://", 1)[1].split("/", 1)[0].split(":", 1)[0].lower()
            if loc_host and loc_host != h.lower():
                warns.append(f"HTTP {http_code} 跨域跳转({loc_host}，不建议用于 REALITY)")
    if cdn in ("CF", "CloudFront"):
        warns.append(f"背后套了 {cdn} 免费公共 CDN，不建议用于 REALITY")
    if h.endswith(".gov") or ".gov." in h:
        warns.append("含 .gov 政府后缀，不建议用于 REALITY")
    if cn_warn:
        warns.append(cn_warn)

    http_str = f"HTTP {http_code}" if http_code else "HTTP N/A"
    cdn_desc = "纯源站(Direct)" if cdn == "Direct" else f"付费企业CDN({cdn})"
    if warns:
        print(f"WARN|{'; '.join(warns)} ({ver}+{alpn}, {http_str}, {rtt:.1f} ms)")
    else:
        print(f"OK|{ver} + {alpn} | {http_str} | {cdn_desc} | {cn_note} ({rtt:.1f} ms)")
except Exception as e:
    print(f"WARN|{e}")
CHKPY
    ) || true

    if [[ "$chk_out" == OK\|* ]]; then
        printf "  ${GREEN}[通过]${R} ${WHITE}%s${R}: ${GREEN}%s${R}\n" "$target_sni" "${chk_out#OK|}"
        return 0
    else
        printf "  ${RED}[警告]${R} ${WHITE}%s${R}: ${ORANGE}%s${R}\n" "$target_sni" "${chk_out#WARN|}"
        return 1
    fi
}

run_pool_speedtest() {
    local best_only="${1:-0}"
    local vps_cc sni_list idx tag f1 f2 f3
    vps_cc=$( (curl -fsSm 2 https://ipinfo.io/country 2>/dev/null || curl -fsSm 2 https://ifconfig.co/country-iso 2>/dev/null || true) | tr -dc 'A-Za-z' | tr '[:lower:]' '[:upper:]' | head -c 2 )
    if [ "$best_only" != "1" ]; then
        printf "  ${YELLOW}[选站铁律]${R} ${DIM}TLS 1.3 + H2 | 非跨域跳转 | 非 CF/CloudFront | 无国内 CDN | 大陆可达 | 避开 .gov${R}\n"
        printf "  ${SKY}-> 正在并发测速当前地区 (${CYAN}%s${SKY}) 9 大地区非 CF 审计池 + 全球通用兜底池...${R}\n" "${vps_cc:-GLOBAL}"
    fi
    sni_list=$(VPS_CC="$vps_cc" python3 - << 'SNIPY'
import os, ssl, socket, time
from concurrent.futures import ThreadPoolExecutor

GLOBAL_POOL = [
    ("www.kernel.org",     "Linux 内核官网"),
    ("addons.mozilla.org", "Firefox 扩展商店"),
    ("www.python.org",     "Python 官网"),
    ("www.openssl.org",    "OpenSSL 加密库官网"),
    ("www.debian.org",     "Debian Linux 官网"),
]
REGIONAL = {
    "US": ("美国", [
        ("www.ebay.com",    "eBay 国际电商"),
        ("www.airbnb.com",  "Airbnb 爱彼迎"),
        ("www.ups.com",     "UPS 国际物流"),
        ("www.amd.com",     "AMD 芯片官网"),
        ("www.harvard.edu", "哈佛大学官网"),
    ]),
    "CA": ("加拿大", [
        ("www.utoronto.ca",   "多伦多大学官网"),
        ("www.aircanada.com", "加拿大航空官网"),
        ("www.uwo.ca",        "加拿大韦仕敦大学"),
        ("www.ebay.com",      "eBay 国际电商"),
        ("www.harvard.edu",   "哈佛大学官网"),
    ]),
    "JP": ("日本", [
        ("www.sony.jp",        "索尼日本官网"),
        ("www.nintendo.co.jp", "任天堂日本官网"),
        ("www.uniqlo.com",     "优衣库官网"),
        ("www.asics.com",      "亚瑟士官网"),
        ("www.rakuten.co.jp",  "日本乐天官网"),
    ]),
    "HK": ("香港", [
        ("www.mandarinoriental.com", "香港文华东方酒店"),
        ("www.k11musea.com",         "香港 K11 MUSEA"),
        ("www.pacificplace.com.hk",  "香港太古广场"),
        ("www.cathaypacific.com",    "国泰航空官网"),
        ("www.cityu.edu.hk",         "香港城市大学"),
    ]),
    "SG": ("新加坡", [
        ("www.singaporeair.com",   "新加坡航空官网"),
        ("www.marinabaysands.com", "新加坡滨海湾金沙"),
        ("www.visitsingapore.com", "新加坡旅游局"),
        ("www.capitaland.com",     "凯德集团官网"),
        ("www.nus.edu.sg",         "新加坡国立大学"),
    ]),
    "TW": ("台湾", [
        ("www.msi.com",      "微星国际官网"),
        ("www.gigabyte.com", "技嘉国际官网"),
        ("www.evaair.com",   "台湾长荣航空"),
        ("www.acer.com",     "宏碁国际官网"),
        ("www.benq.com",     "明基国际官网"),
    ]),
    "KR": ("韩国", [
        ("www.naver.com",     "韩国 Naver 门户"),
        ("www.samsung.com",   "三星国际官网"),
        ("www.koreanair.com", "大韩航空官网"),
        ("www.coupang.com",   "韩国 Coupang 电商"),
        ("www.lg.com",        "LG 国际官网"),
    ]),
    "EU": ("欧洲", [
        ("www.bosch.com",         "德国博世官网"),
        ("www.adidas.com",        "德国阿迪达斯官网"),
        ("www.bmw.com",           "宝马国际官网"),
        ("www.mercedes-benz.com", "梅赛德斯奔驰官网"),
        ("www.sap.com",           "德国 SAP 官网"),
    ]),
    "GB": ("英国", [
        ("www.virginatlantic.com",  "英国维珍航空"),
        ("www.marksandspencer.com", "英国玛莎百货"),
        ("www.unilever.com",        "英国联合利华"),
        ("www.arm.com",             "英国 ARM 官网"),
        ("www.cam.ac.uk",           "剑桥大学官网"),
    ]),
}
cc = os.environ.get("VPS_CC", "")
if cc in ("US", "CA", "JP", "HK", "SG", "TW", "KR", "GB"):
    rk = cc
elif cc in ("DE", "NL", "FR", "CH", "AT", "SE", "FI", "PL", "IT", "ES", "LU", "IE", "NO", "DK", "BE", "CZ"):
    rk = "EU"
else:
    rk = ""

r_name, r_pool = REGIONAL.get(rk, ("", []))
all_items = [("REG", h, d) for h, d in r_pool] + [("GLB", h, d) for h, d in GLOBAL_POOL]

def probe(item):
    grp, host, desc = item
    ctx = ssl.create_default_context()
    ctx.set_alpn_protocols(["h2", "http/1.1"])
    t0 = time.monotonic()
    try:
        with socket.create_connection((host, 443), timeout=2.5) as sock:
            with ctx.wrap_socket(sock, server_hostname=host) as ss:
                if ss.version() == "TLSv1.3" and ss.selected_alpn_protocol() == "h2":
                    return (grp, (time.monotonic() - t0) * 1000, host, desc)
    except Exception:
        pass
    return None

with ThreadPoolExecutor(max_workers=12) as ex:
    res = [r for r in ex.map(probe, all_items) if r]

reg_res = sorted([r for r in res if r[0] == "REG"], key=lambda x: x[1])
glb_res = sorted([r for r in res if r[0] == "GLB"], key=lambda x: x[1])
if r_name and reg_res:
    print(f"HDR|当前地区推荐 ({r_name}) · 按实测延迟排序")
    for _, rtt, host, desc in reg_res[:5]:
        print(f"ITEM|{host}|{rtt:.1f}|{desc}")
if glb_res:
    print("HDR|全球通用兜底池 · 跨区通用 · 按实测延迟排序")
    for _, rtt, host, desc in glb_res[:5]:
        print(f"ITEM|{host}|{rtt:.1f}|{desc}")
SNIPY
    ) || true

    if [ "$best_only" = "1" ]; then
        local best
        best=$(printf '%s\n' "$sni_list" | awk -F'|' '$1=="ITEM"{print $2; exit}')
        if [ -n "$best" ]; then
            printf '%s\n' "$best"
            return 0
        fi
        printf 'addons.mozilla.org\n'
        return 0
    fi

    SNI_ARR=()
    idx=1
    while IFS='|' read -r tag f1 f2 f3; do
        [ -z "$tag" ] && continue
        if [ "$tag" = "HDR" ]; then
            echo ""
            printf "  ${SKY}【%s】${R}\n" "$f1"
        elif [ "$tag" = "ITEM" ]; then
            SNI_ARR+=("$f1")
            printf "    ${GREEN}%2d)${R} ${WHITE}%-23s${R} ${DIM}(${YELLOW}%6s ms${DIM} | ${CYAN}%s${DIM})${R}\n" "$idx" "$f1" "$f2" "$f3"
            idx=$((idx + 1))
        fi
    done <<< "$sni_list"
}

show_usage() {
    cat << 'EOF'
CatEacc REALITY SNI 测速与四重体检独立脚本（纯只读）
仓库: https://github.com/CatEacc/vps-linux-tuning

用法:
  bash sni-check.sh                  交互式并发测速 9 大地区非 CF 池 + 支持自定义域名四重体检
  bash sni-check.sh <domain>         直接对指定域名执行四重体检（通过退出码 0，告警退出码 1）
  bash sni-check.sh --best           仅输出当前地区实测最低延迟的 1 个优选域名（方便脚本变量捕获）
  bash sni-check.sh -h | --help      显示本帮助信息
EOF
}

main() {
    local arg="${1:-}"
    case "$arg" in
        -h|--help)
            show_usage
            exit 0
            ;;
        --best)
            require_python3
            run_pool_speedtest 1
            exit 0
            ;;
        --domain)
            arg="${2:-}"
            [ -n "$arg" ] || { echo "缺少域名参数，示例: bash sni-check.sh --domain www.example.com" >&2; exit 1; }
            ;;
    esac

    require_python3

    if [ -n "$arg" ]; then
        local dom
        dom=$(clean_domain "$arg")
        if [[ ! "$dom" =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$ ]]; then
            printf "  ${RED}[错误]${R} 域名格式非法: %s\n" "$dom" >&2
            exit 1
        fi
        verify_reality_sni "$dom"
        exit $?
    fi

    echo ""
    printf "  ${CYAN}CatEacc${R} ${DIM}· REALITY 优选 SNI 测速与域名四重体检（纯只读）${R}\n"
    printf "  ${DIM}GitHub: https://github.com/CatEacc/vps-linux-tuning${R}\n"
    echo "=================================================================="
    run_pool_speedtest 0
    echo ""
    if [ -t 0 ]; then
        local pick="" check_dom=""
        read -rp "  输入上方编号复检，或直接输入任意自定义域名体检 (直接回车退出): " pick || true
        if [ -n "$pick" ]; then
            if [[ "$pick" =~ ^[0-9]+$ ]] && [ "$pick" -ge 1 ] && [ "$pick" -le "${#SNI_ARR[@]}" ]; then
                check_dom="${SNI_ARR[$((pick - 1))]}"
            else
                check_dom=$(clean_domain "$pick")
            fi
            if [[ "$check_dom" =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$ ]]; then
                echo ""
                verify_reality_sni "$check_dom" || true
            else
                printf "  ${RED}[错误]${R} 域名格式非法: %s\n" "$check_dom"
                exit 1
            fi
        fi
    fi
}

main "$@"
