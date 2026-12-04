#!/usr/bin/env python3
"""
CatEacc REALITY 9-Region + Global Non-CF SNI Pool Daily Health Monitor.
Checks TLS 1.3, ALPN h2, HTTP status (non-redirect), non-Cloudflare headers, and handshake RTT.
Generates SNI_STATUS.md at the repository root.
"""
import datetime
import http.client
import socket
import ssl
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

GLOBAL_POOL = [
    ("www.gentoo.org",     "Gentoo Linux 官网"),
    ("www.openssl.org",    "OpenSSL 加密库官网"),
    ("www.debian.org",     "Debian Linux 官网"),
    ("www.kernel.org",     "Linux 内核官网"),
    ("addons.mozilla.org", "Firefox 扩展商店"),
]

REGIONAL = [
    ("US", "美国 (US)", [
        ("www.ebay.com",     "eBay 国际电商"),
        ("www.airbnb.com",   "Airbnb 国际民宿"),
        ("www.ups.com",      "UPS 国际物流"),
        ("www.stanford.edu", "斯坦福大学官网"),
        ("www.harvard.edu",  "哈佛大学官网"),
    ]),
    ("CA", "加拿大 (CA)", [
        ("www.utoronto.ca", "多伦多大学官网"),
        ("www.ubc.ca",      "英属哥伦比亚大学"),
    ]),
    ("JP", "日本 (JP)", [
        ("www.sony.jp",           "索尼日本官网"),
        ("www.yahoo.co.jp",       "日本雅虎门户"),
        ("www.honda.co.jp",       "本田日本官网"),
        ("www.yamaha.com",        "雅马哈国际官网"),
        ("www.lovelive-anime.jp", "日本动漫官网"),
    ]),
    ("HK", "香港 (HK)", [
        ("www.mandarinoriental.com", "香港文华东方酒店"),
        ("www.k11musea.com",         "香港 K11 MUSEA"),
        ("www.pacificplace.com.hk",  "香港太古广场"),
        ("www.cityu.edu.hk",         "香港城市大学"),
        ("www.hku.hk",               "香港大学官网"),
    ]),
    ("SG", "新加坡 (SG)", [
        ("www.grab.com",          "Grab 东南亚出行"),
        ("www.changiairport.com", "新加坡樟宜机场"),
        ("www.nus.edu.sg",        "新加坡国立大学"),
        ("www.smu.edu.sg",        "新加坡管理大学"),
        ("www.sutd.edu.sg",       "新加坡科技设计大学"),
    ]),
    ("TW", "台湾 (TW)", [
        ("www.asus.com",     "华硕国际官网"),
        ("www.msi.com",      "微星国际官网"),
        ("www.gigabyte.com", "技嘉国际官网"),
        ("www.evaair.com",   "台湾长荣航空"),
        ("www.gskill.com",   "台湾芝奇内存"),
    ]),
    ("KR", "韩国 (KR)", [
        ("www.naver.com",     "韩国 Naver 门户"),
        ("www.samsung.com",   "三星国际官网"),
        ("www.koreanair.com", "大韩航空官网"),
        ("www.coupang.com",   "韩国 Coupang 电商"),
        ("www.cj.net",        "韩国 CJ 集团官网"),
    ]),
    ("EU", "欧洲 (EU)", [
        ("www.adidas.com",        "德国阿迪达斯官网"),
        ("www.nokia.com",         "芬兰诺基亚官网"),
        ("www.mercedes-benz.com", "梅赛德斯-奔驰官网"),
        ("www.tudelft.nl",        "荷兰代尔夫特理工"),
        ("www.postgresql.org",    "PostgreSQL (奥地利)"),
    ]),
    ("GB", "英国 (GB)", [
        ("www.virginatlantic.com",  "英国维珍航空"),
        ("www.marksandspencer.com", "英国玛莎百货"),
        ("www.unilever.com",        "英国联合利华"),
        ("www.arm.com",             "英国 Arm 架构官网"),
        ("www.cam.ac.uk",           "剑桥大学官网"),
    ]),
]


def probe_host(item):
    host, desc = item
    ctx = ssl.create_default_context()
    ctx.set_alpn_protocols(["h2", "http/1.1"])
    t0 = time.monotonic()
    try:
        with socket.create_connection((host, 443), timeout=5.0) as sock:
            with ctx.wrap_socket(sock, server_hostname=host) as ss:
                rtt = (time.monotonic() - t0) * 1000
                ver = ss.version() or "N/A"
                alpn = ss.selected_alpn_protocol() or "none"
    except Exception as e:
        return {
            "host": host, "desc": desc, "ok": False, "ver": "ERR",
            "alpn": "-", "http": "-", "cf": "-", "rtt": "-",
            "note": str(e)[:60],
        }

    http_code = "-"
    is_cf = False
    try:
        conn = http.client.HTTPSConnection(host, timeout=4.0)
        conn.request("HEAD", "/", headers={"User-Agent": "Mozilla/5.0"})
        resp = conn.getresponse()
        http_code = str(resp.status)
        hdrs = {k.lower(): v for k, v in resp.getheaders()}
        is_cf = ("cf-ray" in hdrs) or ("cloudflare" in hdrs.get("server", "").lower())
        conn.close()
    except Exception:
        pass

    warns = []
    if ver != "TLSv1.3":
        warns.append(f"非TLS1.3({ver})")
    if alpn != "h2":
        warns.append(f"非h2({alpn})")
    if is_cf:
        warns.append("疑似CF")
    if http_code in ("301", "302", "307", "308"):
        warns.append(f"跳转({http_code})")

    return {
        "host": host,
        "desc": desc,
        "ok": len(warns) == 0,
        "ver": ver,
        "alpn": alpn,
        "http": http_code,
        "cf": "CF" if is_cf else "Non-CF",
        "rtt": f"{rtt:.0f} ms",
        "note": "OK" if not warns else "; ".join(warns),
    }


def main():
    all_groups = [("GLOBAL", "全球通用兜底池 (Global)", GLOBAL_POOL)] + REGIONAL
    flat_items = []
    for _, _, items in all_groups:
        flat_items.extend(items)

    with ThreadPoolExecutor(max_workers=16) as ex:
        results = list(ex.map(probe_host, flat_items))

    res_map = {r["host"]: r for r in results}
    total = len(results)
    passed = sum(1 for r in results if r["ok"])
    warned = total - passed

    tz_cn = datetime.timezone(datetime.timedelta(hours=8))
    now_str = datetime.datetime.now(tz_cn).strftime("%Y-%m-%d %H:%M UTC+8")

    lines = [
        "# REALITY 9 大地区非 CF 优选 SNI 每日健康巡检看板",
        "",
        f"> 最后巡检时间：**{now_str}**（由 GitHub Actions 每日定时自动探测，探针位置为 GitHub Ubuntu Runner）  ",
        f"> 巡检汇总：共 **{total}** 站 ｜ **PASS: {passed}** ｜ **WARN: {warned}**  ",
        "> 关联一键体检脚本：`bash <(curl -fsSL https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/sni-check.sh)`",
        "",
        "---",
        "",
    ]

    for _, title, items in all_groups:
        lines.append(f"## {title}")
        lines.append("")
        lines.append("| 域名 | 说明 | 状态 | TLS | ALPN | HTTP | CDN | 握手延迟 | 备注 |")
        lines.append("| :--- | :--- | :---: | :---: | :---: | :---: | :---: | ---: | :--- |")
        for host, _ in items:
            r = res_map[host]
            badge = "**PASS**" if r["ok"] else "**WARN**"
            lines.append(
                f"| `{r['host']}` | {r['desc']} | {badge} | {r['ver']} | {r['alpn']} | {r['http']} | {r['cf']} | {r['rtt']} | {r['note']} |"
            )
        lines.append("")

    out_path = Path("SNI_STATUS.md")
    out_path.write_text("\n".join(lines), encoding="utf-8")
    print(f"Generated {out_path}: total={total}, pass={passed}, warn={warned}")


if __name__ == "__main__":
    main()
