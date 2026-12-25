#!/bin/bash
# ==============================================================================
# Mac网络修复助手 v@APP_VERSION@ - 内置只读检测引擎 (兼容 OS X 10.11 ~ 最新 macOS)
# 协议输出:
#   @@PROGRESS|<0-100>|<提示文案>
#   @@STATUS|<wifi|net|dns|proxy|time|https>|<ok|warn|fail>|<简短标签>
#   @@SUMMARY|<ok|warn|fail>|<总结文案>
# ==============================================================================

set +e

SCRIPT_RES_DIR="$(cd "$(dirname "$0")" && pwd)"
LOG_OK_LABEL="正常"
LOG_FAIL_LABEL="异常"
# shellcheck source=lib/common.sh
. "${SCRIPT_RES_DIR}/lib/common.sh"

mnd_init_temp_dir "mnd_diag"
mnd_setup_traps

ISSUES=()
WARNINGS=()
SUGGESTIONS=()

add_issue()      { ISSUES+=("$1"); }
add_warn()       { WARNINGS+=("$1"); }
add_suggestion() { SUGGESTIONS+=("$1"); }

OS_VER=""
OS_MAJOR=""
OS_MINOR=""
WIFI_PORT_NAME=""
WIFI_DEV=""
WIFI_SERVICE=""
ACTIVE_SERVICE=""
ACTIVE_DEV=""
WIFI_IP=""
GATEWAY_IP=""
PING_GW_OK=0
PING_EXT_OK=0
TCP_EXT_OK=0
SYS_DNS_OK=0
PUB_DNS_OK=0
PROXY_ENABLED=0
PROXY_BROKEN=0
HTTP_OK=0
HTTPS_OK=0
HTTPS_INSECURE_OK=0
HTTPS_CERT_ERR=0
HTTPS_TLS_ERR=0
NSCURL_OK=0
NSCURL_TESTED=0
TIME_OK=1
ISRG_FOUND=1

printf "Mac网络修复助手 v%s - 网络全面诊断报告\n" "$MND_VERSION"
printf "检测时间: %s\n" "$(date '+%Y-%m-%d %H:%M:%S %z')"

# ==============================================================================
# [1/8] 系统版本与时间初步检查
# ==============================================================================
emit_progress 8 "正在检查系统版本与本机时间..."
section "[1/8] 系统版本与时间检查"

OS_NAME=$(sw_vers -productName 2>/dev/null)
OS_VER=$(sw_vers -productVersion 2>/dev/null)
OS_BUILD=$(sw_vers -buildVersion 2>/dev/null)
ARCH=$(uname -m 2>/dev/null)

info "系统: ${OS_NAME:-Unknown} ${OS_VER:-Unknown} (Build: ${OS_BUILD:-Unknown}, Arch: ${ARCH:-Unknown})"

OS_MAJOR=$(get_os_major)
OS_MINOR=$(get_os_minor)

if [ "$OS_MAJOR" = "10" ] && [ -n "$OS_MINOR" ] && [ "$OS_MINOR" -le 15 ] 2>/dev/null; then
    warn "检测到较老的 macOS/OS X (${OS_VER})：老系统常因根证书过期、TLS 过旧导致浏览器打不开现代网页。"
    add_warn "系统版本较老 (${OS_VER})，内置根证书和 Safari TLS 支持可能已过时。"
fi

CURL_VER=$(curl --version 2>/dev/null | head -n 1)
OPENSSL_VER=$(openssl version 2>/dev/null)
info "curl: ${CURL_VER:-未找到}"
info "openssl: ${OPENSSL_VER:-未找到}"

CUR_YEAR=$(date '+%Y' 2>/dev/null)
CUR_EPOCH=$(date '+%s' 2>/dev/null)
info "本机时间: $(date)"

if [ -n "$CUR_YEAR" ] && [ "$CUR_YEAR" -lt 2024 ] 2>/dev/null; then
    fail "本机年份异常 (${CUR_YEAR})！系统时间错误会导致所有 HTTPS 网站证书校验失败。"
    add_issue "系统日期/时间明显错误 (当前年份: ${CUR_YEAR})。"
    add_suggestion "点击「一键修复」自动同步时间，或到「系统偏好设置 -> 日期与时间」勾选自动设置。"
    TIME_OK=0
    emit_status "time" "fail" "年份异常"
else
    ok "本机年份在合理范围内 (${CUR_YEAR})。"
fi

# ==============================================================================
# [2/8] 网卡、Wi-Fi 关联状态、默认路由（IPv4/IPv6）与活跃服务检查
# ==============================================================================
emit_progress 20 "正在检查网络接口、IP 地址与默认路由..."
section "[2/8] 网络接口、IP 与默认路由检查"

HW_PORTS=$(networksetup -listallhardwareports 2>/dev/null)
SVC_ORDER=$(networksetup -listnetworkserviceorder 2>/dev/null)
WIFI_INFO=$(detect_wifi_hardware "$HW_PORTS")

if [ -n "$WIFI_INFO" ]; then
    WIFI_PORT_NAME=$(echo "$WIFI_INFO" | awk -F'|' '{print $1}')
    WIFI_DEV=$(echo "$WIFI_INFO" | awk -F'|' '{print $2}')
    ok "检测到无线网卡: ${WIFI_PORT_NAME} (${WIFI_DEV})"
else
    fail "未在 networksetup 中找到 Wi-Fi / AirPort 硬件端口。"
    add_issue "未检测到 Wi-Fi/AirPort 硬件端口。"
    WIFI_DEV="en0"
fi

WIFI_SERVICE=$(find_service_by_dev "$SVC_ORDER" "$WIFI_DEV")
[ -z "$WIFI_SERVICE" ] && WIFI_SERVICE="${WIFI_PORT_NAME:-Wi-Fi}"
info "Wi-Fi 网络服务名: ${WIFI_SERVICE}"

WIFI_STATE="ok"
WIFI_LABEL="已获取IP"

if [ -n "$WIFI_DEV" ]; then
    WIFI_PWR=$(networksetup -getairportpower "$WIFI_DEV" 2>/dev/null)
    info "Wi-Fi 开关: ${WIFI_PWR:-无法获取}"

    CUR_SSID=$(networksetup -getairportnetwork "$WIFI_DEV" 2>/dev/null)
    info "当前网络: ${CUR_SSID:-无法获取}"

    AIRPORT_BIN="/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport"
    if [ -x "$AIRPORT_BIN" ]; then
        AIRPORT_OUT=$("$AIRPORT_BIN" -I 2>/dev/null)
        if echo "$AIRPORT_OUT" | grep -q "SSID:"; then
            RSSI=$(echo "$AIRPORT_OUT" | awk -F': ' '/agrCtlRSSI/{print $2}')
            STATE=$(echo "$AIRPORT_OUT" | awk -F': ' '/ state:/{print $2}')
            AUTH=$(echo "$AIRPORT_OUT" | awk -F': ' '/link auth:/{print $2}')
            info "无线详情: state=${STATE:-?}, RSSI=${RSSI:-?} dBm, auth=${AUTH:-?}"
        fi
    fi

    IF_OUT=$(ifconfig "$WIFI_DEV" 2>/dev/null)
    IF_STATUS=$(echo "$IF_OUT" | awk '/status:/{print $2}')
    WIFI_IP=$(echo "$IF_OUT" | awk '/inet /{print $2; exit}')
    WIFI_MASK=$(echo "$IF_OUT" | awk '/inet /{print $4; exit}')

    info "接口 ${WIFI_DEV} 状态: ${IF_STATUS:-未知}, IPv4: ${WIFI_IP:-无}, 掩码: ${WIFI_MASK:-无}"

    if [ "$IF_STATUS" != "active" ]; then
        fail "Wi-Fi 接口 ${WIFI_DEV} 当前未处于 active 状态！"
        add_issue "Wi-Fi 接口 (${WIFI_DEV}) 未激活。"
        add_suggestion "请确认 Wi-Fi 已真正连接成功，或尝试关闭再重新开启 Wi-Fi。"
        WIFI_STATE="fail"
        WIFI_LABEL="未连接"
    elif [ -z "$WIFI_IP" ]; then
        fail "Wi-Fi 已关联但未获取到 IPv4 地址 (DHCP 分配失败)！"
        add_issue "Wi-Fi 未获取到 IPv4 地址。"
        add_suggestion "点击「一键修复」尝试自动续租 DHCP，或重启路由器。"
        WIFI_STATE="fail"
        WIFI_LABEL="无IP地址"
    elif echo "$WIFI_IP" | grep -q "^169\.254\."; then
        fail "获取到自定链路本地 IP (${WIFI_IP})，路由器 DHCP 未分配有效地址！"
        add_issue "Wi-Fi 仅获得自定 IP (${WIFI_IP})，无法访问外网。"
        add_suggestion "点击「一键修复」续租 DHCP，或重启路由器检查 IP 池/MAC 过滤。"
        WIFI_STATE="fail"
        WIFI_LABEL="自定IP"
    else
        ok "Wi-Fi 已获取到有效 IPv4 地址: ${WIFI_IP}"
        WIFI_LABEL="$WIFI_IP"
    fi
fi

DEF_ROUTE=$(route -n get default 2>/dev/null)
GATEWAY_IP=$(echo "$DEF_ROUTE" | awk '/gateway:/{print $2; exit}')
DEF_IF=$(echo "$DEF_ROUTE" | awk '/interface:/{print $2; exit}')
WIFI_ROUTER=$(ipconfig getoption "$WIFI_DEV" router 2>/dev/null)

ACTIVE_DEV="$DEF_IF"
[ -n "$ACTIVE_DEV" ] && ACTIVE_SERVICE=$(find_service_by_dev "$SVC_ORDER" "$ACTIVE_DEV")

if [ -n "$GATEWAY_IP" ]; then
    info "默认网关: ${GATEWAY_IP} (出口网卡: ${DEF_IF:-未知}${ACTIVE_SERVICE:+，服务: $ACTIVE_SERVICE})"
    if [ -n "$WIFI_DEV" ] && [ -n "$DEF_IF" ] && [ "$DEF_IF" != "$WIFI_DEV" ]; then
        if [ -n "$ACTIVE_SERVICE" ]; then
            info "当前主上网服务为「${ACTIVE_SERVICE}」(${DEF_IF})，非 Wi-Fi。一键修复将同步检查该服务。"
        else
            warn "默认出口网卡是 ${DEF_IF}，不是 Wi-Fi (${WIFI_DEV})！可能存在 VPN 虚拟网卡或有线网卡抢占路由。"
            add_warn "默认路由走的是 ${DEF_IF} 而非 Wi-Fi (${WIFI_DEV})。"
            [ "$WIFI_STATE" = "ok" ] && WIFI_STATE="warn" && WIFI_LABEL="路由被接管"
        fi
    else
        ok "默认路由正确指向 Wi-Fi 网卡 (${DEF_IF})。"
    fi
elif [ -n "$DEF_IF" ]; then
    warn "默认路由当前由接口 ${DEF_IF} 接管（常见于 TUN/VPN 虚拟网卡，无直接网关 IP）。"
    add_warn "默认路由被接口 ${DEF_IF} 接管（如未主动开启 VPN/TUN 代理，请退出相关软件）。"
    [ "$WIFI_STATE" = "ok" ] && WIFI_STATE="warn" && WIFI_LABEL="虚拟网卡接管"
    if [ -n "$WIFI_ROUTER" ]; then
        GATEWAY_IP="$WIFI_ROUTER"
        info "Wi-Fi DHCP 分配的路由器地址: ${WIFI_ROUTER}"
    fi
else
    fail "系统没有默认路由 (default gateway 缺失)！"
    add_issue "缺少默认网关/默认路由。"
    add_suggestion "检查「TCP/IP」配置是否为「使用 DHCP」；若是手动配置，请确认填写了正确的网关地址。"
    WIFI_STATE="fail"
    WIFI_LABEL="无默认网关"
fi

emit_status "wifi" "$WIFI_STATE" "$WIFI_LABEL"

# IPv6 默认路由与 AAAA 简要检测 (T20.5)
IPV6_DEF=$(route -n get -inet6 default 2>/dev/null | awk '/interface:/{print $2; exit}')
if [ -n "$IPV6_DEF" ]; then
    info "检测到 IPv6 默认路由出口: ${IPV6_DEF}"
    if ! ping6 -c 1 -t 2 2400:3200::1 >/dev/null 2>&1; then
        info "提示: IPv6 存在默认路由但公网 IPv6 测试包未通（少数路由器半通状态可能导致部分网页首屏变慢）。"
    fi
else
    info "IPv6 默认路由: 未配置（纯 IPv4 环境属正常）"
fi

TUN_ROUTES=$(netstat -rn -f inet 2>/dev/null | grep -E 'utun|ppp|tun|tap|ipsec' | head -n 6)
if [ -n "$TUN_ROUTES" ]; then
    warn "检测到 VPN/隧道相关路由条目:"
    printf "%s\n" "$TUN_ROUTES" | sed 's/^/    /'
fi

# ==============================================================================
# [3/8] 网关与外网 IP 连通性检查
# ==============================================================================
emit_progress 36 "正在测试路由器网关与外网连通性..."
section "[3/8] 局域网网关与外网 IP 连通性检查"

if [ -n "$GATEWAY_IP" ]; then
    if ping -c 2 -t 4 "$GATEWAY_IP" >/dev/null 2>&1; then
        ok "可以 ping 通默认网关 (${GATEWAY_IP})。"
        PING_GW_OK=1
    else
        fail "无法 ping 通默认网关 (${GATEWAY_IP})！"
        add_issue "无法连通默认网关 (${GATEWAY_IP})，本机到路由器链路异常。"
        add_suggestion "尝试忘记该 Wi-Fi 后重连，或重启路由器。"
    fi
fi

for TEST_IP in 223.5.5.5 114.114.114.114 8.8.8.8; do
    if ping -c 2 -t 4 "$TEST_IP" >/dev/null 2>&1; then
        ok "可以 ping 通外网 IP: ${TEST_IP}"
        PING_EXT_OK=1
        break
    else
        info "ping ${TEST_IP} 失败"
    fi
done

for TARGET in "223.5.5.5 53" "114.114.114.114 53" "1.1.1.1 53"; do
    H=$(echo "$TARGET" | awk '{print $1}')
    P=$(echo "$TARGET" | awk '{print $2}')
    if nc -z -G 3 "$H" "$P" >/dev/null 2>&1; then
        ok "外网 TCP 连通正常 (${H}:${P})。"
        TCP_EXT_OK=1
        break
    fi
done

if [ "$PING_EXT_OK" -eq 1 ] || [ "$TCP_EXT_OK" -eq 1 ]; then
    emit_status "net" "ok" "外网可达"
else
    fail "本机无法连接任何外网 IP（ICMP 与 TCP 均不通）。"
    add_issue "外网 IP 完全不可达（可能是路由器断网、Wi-Fi 未登录认证或防火墙阻断）。"
    emit_status "net" "fail" "外网不通"
fi

# ==============================================================================
# [4/8] DNS 配置与解析对比检查
# ==============================================================================
emit_progress 52 "正在对比系统 DNS 与公共 DNS 解析..."
section "[4/8] DNS 配置与域名解析检查"

PRIMARY_SVC="${ACTIVE_SERVICE:-$WIFI_SERVICE}"
if [ -n "$PRIMARY_SVC" ]; then
    DNS_SERVERS=$(networksetup -getdnsservers "$PRIMARY_SVC" 2>/dev/null)
    info "主服务「${PRIMARY_SVC}」DNS 配置:"
    printf "%s\n" "$DNS_SERVERS" | sed 's/^/    /'
fi
if [ -n "$WIFI_SERVICE" ] && [ "$WIFI_SERVICE" != "$PRIMARY_SVC" ]; then
    DNS_WIFI=$(networksetup -getdnsservers "$WIFI_SERVICE" 2>/dev/null)
    info "Wi-Fi「${WIFI_SERVICE}」DNS 配置:"
    printf "%s\n" "$DNS_WIFI" | sed 's/^/    /'
fi

SC_DNS=$(scutil --dns 2>/dev/null | grep -E "nameserver\[|domain[[:space:]]*:" | head -n 10)
if [ -n "$SC_DNS" ]; then
    info "系统生效 DNS (scutil --dns 摘要):"
    printf "%s\n" "$SC_DNS" | sed 's/^/    /'
else
    fail "scutil --dns 未发现任何生效的 nameserver！"
    add_issue "系统没有生效的 DNS 服务器（微信有内置 IP/HttpDNS 兜底可登录，但浏览器必然打不开网页）。"
    add_suggestion "点击「一键修复」自动配置稳定公共 DNS 并刷新 DNS 缓存。"
fi

HOSTS_COUNT=$(grep -vE '^[[:space:]]*#|^[[:space:]]*$|localhost|broadcasthost' /etc/hosts 2>/dev/null | wc -l | tr -d ' ')
info "/etc/hosts 自定义有效条目数: ${HOSTS_COUNT:-0}"
if [ -n "$HOSTS_COUNT" ] && [ "$HOSTS_COUNT" -gt 10 ] 2>/dev/null; then
    warn "/etc/hosts 中包含 ${HOSTS_COUNT} 条自定义规则，请留意是否屏蔽了目标网站。"
    add_warn "/etc/hosts 包含较多自定义条目 (${HOSTS_COUNT} 条)。"
fi

SYS_RESOLVE=$(check_dns_works)
if [ -n "$SYS_RESOLVE" ]; then
    ok "系统默认 DNS 解析成功 -> ${SYS_RESOLVE}"
    SYS_DNS_OK=1
else
    fail "系统默认 DNS 无法解析 www.baidu.com / www.qq.com！"
fi

PUB_RESOLVE=""
if command -v dig >/dev/null 2>&1; then
    PUB_RESOLVE=$(dig +short +time=3 +tries=1 @223.5.5.5 www.baidu.com A 2>/dev/null | grep -E '^[0-9]+\.' | head -n 1)
    [ -z "$PUB_RESOLVE" ] && PUB_RESOLVE=$(dig +short +time=3 +tries=1 @8.8.8.8 www.baidu.com A 2>/dev/null | grep -E '^[0-9]+\.' | head -n 1)
elif command -v nslookup >/dev/null 2>&1; then
    PUB_RESOLVE=$(run_with_timeout 4 nslookup www.baidu.com 223.5.5.5 | awk '/^Address:/{addr=$2} END{print addr}')
fi

if [ -n "$PUB_RESOLVE" ]; then
    ok "直连公共 DNS 解析 www.baidu.com 成功 -> ${PUB_RESOLVE}"
    PUB_DNS_OK=1
else
    warn "直连公共 DNS (223.5.5.5 / 8.8.8.8) 也无法解析 www.baidu.com。"
fi

# 检查 IPv6 AAAA 解析情况（辅助定位双栈慢/半通）
if command -v dig >/dev/null 2>&1 && [ -n "$IPV6_DEF" ]; then
    AAAA_RES=$(dig +short +time=2 +tries=1 www.baidu.com AAAA 2>/dev/null | head -n 1)
    [ -n "$AAAA_RES" ] && info "IPv6 AAAA 解析结果 (www.baidu.com): ${AAAA_RES}"
fi

if [ "$SYS_DNS_OK" -eq 1 ]; then
    emit_status "dns" "ok" "解析正常"
elif [ "$PUB_DNS_OK" -eq 1 ]; then
    fail "关键定位：外网和公共 DNS 正常，但系统默认 DNS 失效！（典型「能登微信、打不开网页」原因）"
    add_issue "系统默认 DNS 配置错误或缓存故障（公共 DNS 可正常解析）。"
    add_suggestion "点击「一键修复」自动更换公共 DNS 并刷新 DNS 缓存。"
    emit_status "dns" "fail" "系统DNS失效"
else
    fail "所有 DNS 查询均失败。"
    add_issue "DNS 查询全部失败。"
    emit_status "dns" "fail" "解析失败"
fi

# ==============================================================================
# [5/8] 系统代理、PAC 实测与异常定位
# ==============================================================================
emit_progress 66 "正在检查系统代理与 PAC 是否残留失效..."
section "[5/8] 系统代理与 PAC 可用性实测"

SC_PROXY=$(scutil --proxy 2>/dev/null)
HTTP_EN=$(echo "$SC_PROXY" | awk '/HTTPEnable :/{print $3}')
HTTP_HOST=$(echo "$SC_PROXY" | awk '/HTTPProxy :/{print $3}')
HTTP_PORT=$(echo "$SC_PROXY" | awk '/HTTPPort :/{print $3}')

HTTPS_EN=$(echo "$SC_PROXY" | awk '/HTTPSEnable :/{print $3}')
HTTPS_HOST=$(echo "$SC_PROXY" | awk '/HTTPSProxy :/{print $3}')
HTTPS_PORT=$(echo "$SC_PROXY" | awk '/HTTPSPort :/{print $3}')

SOCKS_EN=$(echo "$SC_PROXY" | awk '/SOCKSEnable :/{print $3}')
SOCKS_HOST=$(echo "$SC_PROXY" | awk '/SOCKSProxy :/{print $3}')
SOCKS_PORT=$(echo "$SC_PROXY" | awk '/SOCKSPort :/{print $3}')

PAC_EN=$(echo "$SC_PROXY" | awk '/ProxyAutoConfigEnable :/{print $3}')
PAC_URL=$(echo "$SC_PROXY" | awk '/ProxyAutoConfigURLString :/{print $3}')

diag_proxy_endpoint() {
    local P_TYPE="$1"
    local P_HOST="$2"
    local P_PORT="$3"
    PROXY_ENABLED=1
    warn "已启用系统 ${P_TYPE} 代理: ${P_HOST}:${P_PORT}"
    local P_OUT P_RC
    P_OUT=$(test_proxy_works "$P_TYPE" "$P_HOST" "$P_PORT")
    P_RC=$?
    if [ "$P_RC" -eq 0 ]; then
        ok "  -> 通过 ${P_TYPE} 代理访问测试页成功 (HTTP ${P_OUT})。"
        add_warn "系统开启了 ${P_TYPE} 代理 (${P_HOST}:${P_PORT})，实测当前可用，一键修复会保留它。"
    elif [ "$P_RC" -eq 1 ]; then
        fail "  -> 关键定位：代理端口 ${P_HOST}:${P_PORT} 无法连接！典型的「死代理残留」！"
        PROXY_BROKEN=1
        add_issue "系统残留了失效的 ${P_TYPE} 代理 (${P_HOST}:${P_PORT})，直接导致浏览器无法打开网页。"
    else
        fail "  -> 关键定位：代理端口开着，但代理上游不通！"
        PROXY_BROKEN=1
        add_issue "系统 ${P_TYPE} 代理 (${P_HOST}:${P_PORT}) 失效，导致浏览器无法打开网页（而微信直连可登）。"
    fi
}

[ "$HTTP_EN" = "1" ] && diag_proxy_endpoint "HTTP" "$HTTP_HOST" "$HTTP_PORT"
[ "$HTTPS_EN" = "1" ] && diag_proxy_endpoint "HTTPS" "$HTTPS_HOST" "$HTTPS_PORT"
[ "$SOCKS_EN" = "1" ] && diag_proxy_endpoint "SOCKS" "$SOCKS_HOST" "$SOCKS_PORT"

if [ "$PAC_EN" = "1" ]; then
    PROXY_ENABLED=1
    warn "已启用自动代理配置 (PAC): ${PAC_URL:-空}"
    local_pac_code=$(test_pac_url_works "$PAC_URL")
    local_pac_rc=$?
    if [ "$local_pac_rc" -eq 0 ]; then
        ok "  -> PAC 脚本地址可达 (HTTP ${local_pac_code})。"
        add_warn "系统开启了 PAC 自动代理 (${PAC_URL})，实测可达，一键修复会保留它。"
    elif [ "$local_pac_rc" -eq 1 ]; then
        fail "  -> PAC 自动代理已启用但地址为空！"
        PROXY_BROKEN=1
        add_issue "PAC 自动代理地址为空，导致浏览器请求异常。"
    else
        fail "  -> 关键定位：PAC 脚本地址无法访问 (HTTP ${local_pac_code})！"
        PROXY_BROKEN=1
        add_issue "系统残留了不可访问的 PAC 自动代理 (${PAC_URL})，可能导致浏览器打不开网页。"
    fi
fi

if [ "$PROXY_BROKEN" -eq 1 ]; then
    emit_status "proxy" "fail" "死代理阻塞"
    add_suggestion "点击「一键修复」自动关闭失效系统代理（可用代理会保留）。"
elif [ "$PROXY_ENABLED" -eq 1 ]; then
    emit_status "proxy" "warn" "已开代理"
else
    ok "未启用系统级 HTTP/HTTPS/SOCKS/PAC 代理。"
    emit_status "proxy" "ok" "无代理干扰"
fi

# ==============================================================================
# [6/8] Captive Portal 认证页、HTTP 测试与网络时间校对
# ==============================================================================
emit_progress 78 "正在检测 Wi-Fi 登录认证与网络实时时间..."
section "[6/8] Wi-Fi 认证页 (Captive Portal) 与实时时间校对"

CAPTIVE_OUT=$(curl --noproxy '*' -sS -m 6 -D - http://captive.apple.com/hotspot-detect.html 2>&1)
CAPTIVE_RC=$?

if [ "$CAPTIVE_RC" -eq 0 ]; then
    CAPTIVE_CODE=$(printf "%s\n" "$CAPTIVE_OUT" | awk 'toupper($1) ~ /^HTTP\// {code=$2} END{print code}')
    if echo "$CAPTIVE_OUT" | grep -q "<BODY>Success</BODY>"; then
        ok "Apple Captive Portal 检测通过 (HTTP ${CAPTIVE_CODE}, 返回 Success)，无需网页登录认证。"
        HTTP_OK=1
    else
        warn "Captive Portal 未返回 Success (HTTP ${CAPTIVE_CODE})！当前 Wi-Fi 可能需要网页认证登录！"
        add_issue "Wi-Fi 可能需要门户页面认证 (Captive Portal 拦截了 HTTP 请求)。"
        add_suggestion "在浏览器访问 http://captive.apple.com 或路由器地址 (${GATEWAY_IP:-192.168.1.1}) 完成认证。"
    fi
else
    fail "纯 HTTP 请求 captive.apple.com 失败 (curl 退出码: ${CAPTIVE_RC})。"
    BAIDU_HTTP_CODE=$(curl --noproxy '*' -s -o /dev/null -w "%{http_code}" -m 6 http://www.baidu.com 2>/dev/null)
    if [ -n "$BAIDU_HTTP_CODE" ] && [ "$BAIDU_HTTP_CODE" != "000" ]; then
        ok "纯 HTTP 请求 http://www.baidu.com 成功 (HTTP ${BAIDU_HTTP_CODE})。"
        HTTP_OK=1
    else
        fail "纯 HTTP 请求 http://www.baidu.com 也失败。"
    fi
fi

NET_DATE=$(curl --noproxy '*' -sI -m 5 -H "Cache-Control: no-cache" "http://www.baidu.com/" 2>/dev/null | grep -i '^Date:' | head -n 1 | sed 's/^[Dd][Aa][Tt][Ee]:[[:space:]]*//' | tr -d '\r')
[ -z "$NET_DATE" ] && NET_DATE=$(curl --noproxy '*' -sI -m 5 -H "Cache-Control: no-cache" "http://www.qq.com/" 2>/dev/null | grep -i '^Date:' | head -n 1 | sed 's/^[Dd][Aa][Tt][Ee]:[[:space:]]*//' | tr -d '\r')

if [ -n "$NET_DATE" ]; then
    info "网络服务器实时 HTTP Date: ${NET_DATE}"
    NET_EPOCH=$(LC_ALL=C date -j -u -f "%a, %d %b %Y %H:%M:%S %Z" "$NET_DATE" "+%s" 2>/dev/null)
    if [ -n "$NET_EPOCH" ] && [ -n "$CUR_EPOCH" ]; then
        DIFF=$((CUR_EPOCH - NET_EPOCH))
        [ "$DIFF" -lt 0 ] && DIFF=$((-DIFF))
        if [ "$DIFF" -gt 600 ]; then
            fail "本机时间与网络时间偏差达 ${DIFF} 秒！这会直接导致 HTTPS 证书校验失败！"
            add_issue "本机时间与真实网络时间相差约 ${DIFF} 秒。"
            add_suggestion "点击「一键修复」自动校准系统时间并开启自动对时。"
            TIME_OK=0
            emit_status "time" "fail" "偏差过大"
        else
            ok "本机时间与网络时间一致（偏差 ${DIFF} 秒）。"
            [ "$TIME_OK" -eq 1 ] && emit_status "time" "ok" "时间准确"
        fi
    fi
else
    [ "$TIME_OK" -eq 1 ] && emit_status "time" "warn" "未能校时"
fi

# ==============================================================================
# [7/8] HTTPS / TLS / 根证书信任校验 & 原生 nscurl 检查（带超时保护）
# ==============================================================================
emit_progress 90 "正在测试 HTTPS、根证书信任状态与 Safari 原生栈..."
section "[7/8] HTTPS / TLS 握手、根证书信任校验与 Safari 原生栈检查"

test_https_url() {
    local URL="$1"
    local LABEL="$2"
    local IS_CORE="$3"
    local ERR_TMP RC
    ERR_TMP=$(curl --noproxy '*' -sS -o /dev/null -w "%{http_code}" -m 8 "$URL" 2>&1)
    RC=$?
    if [ "$RC" -eq 0 ]; then
        ok "curl 直连 HTTPS ${LABEL} (${URL}) 成功 (HTTP ${ERR_TMP})"
        [ "$IS_CORE" = "core" ] && HTTPS_OK=1
        return 0
    else
        if [ "$IS_CORE" = "core" ]; then
            fail "curl 直连 HTTPS ${LABEL} (${URL}) 失败 (curl 退出码: ${RC})"
            info "  错误信息: $(echo "$ERR_TMP" | tr '\n' ' ' | cut -c 1-160)"
            case "$RC" in
                60|51|58|77) HTTPS_CERT_ERR=1 ;;
                35|56)       HTTPS_TLS_ERR=1 ;;
            esac
        else
            case "$RC" in
                60|51|58|77)
                    fail "ISRG Root X1 专项测试 (${URL}) 证书校验失败 (退出码: ${RC})！"
                    info "  错误信息: $(echo "$ERR_TMP" | tr '\n' ' ' | cut -c 1-160)"
                    HTTPS_CERT_ERR=1
                    ;;
                *)
                    info "海外 Let's Encrypt 专项站连接未成功 (退出码: ${RC}，国内直连偶发超时/重置属正常)。"
                    ;;
            esac
        fi
        return "$RC"
    fi
}

test_https_url "https://www.baidu.com" "百度" "core"
test_https_url "https://www.apple.com" "Apple" "core"
test_https_url "https://valid-isrgrootx1.letsencrypt.org/" "Let's Encrypt (ISRG Root X1)" "extra"

if command -v nscurl >/dev/null 2>&1; then
    NSCURL_TESTED=1
    if nscurl --help 2>&1 | grep -q -- '--max-time'; then
        NS_ERR=$(run_with_timeout 10 nscurl --max-time 8 -o /dev/null https://www.baidu.com)
        NS_RC=$?
    else
        NS_ERR=$(run_with_timeout 8 nscurl -o /dev/null https://www.baidu.com)
        NS_RC=$?
    fi
    if [ "$NS_RC" -eq 0 ]; then
        ok "macOS 原生网络栈 (nscurl / 同 Safari 底层) 访问 https://www.baidu.com 成功。"
        NSCURL_OK=1
    else
        fail "macOS 原生网络栈 (nscurl / 同 Safari 底层) 访问 https://www.baidu.com 失败 (退出码: ${NS_RC})！"
        info "  原生栈错误: $(echo "$NS_ERR" | tr '\n' ' ' | cut -c 1-180)"
        if [ "$HTTPS_OK" -eq 1 ]; then
            add_issue "curl 直连正常，但 macOS 原生网络栈 (Safari 同源) 失败！常见于系统代理、系统根证书或老系统 TLS 限制。"
        fi
    fi
fi

if [ "$HTTPS_OK" -eq 0 ] || [ "$HTTPS_CERT_ERR" -eq 1 ]; then
    INSEC_CODE=$(curl --noproxy '*' -k -s -o /dev/null -w "%{http_code}" -m 8 https://www.apple.com 2>/dev/null)
    INSEC_RC=$?
    if [ "$INSEC_RC" -eq 0 ] && [ "$INSEC_CODE" != "000" ]; then
        HTTPS_INSECURE_OK=1
        warn "对照测试：使用 curl -k（跳过证书校验）访问 https://www.apple.com 成功 (HTTP ${INSEC_CODE})！"
    fi
fi

ISRG_FOUND=0
MISSING_CERTS_COUNT=0
UNTRUSTED_CERTS_COUNT=0
MISSING_CERTS_NAMES=""
CERTS_DIR="${SCRIPT_RES_DIR}/certs"
MANIFEST_FILE="${CERTS_DIR}/manifest.txt"

if command -v security >/dev/null 2>&1; then
    if [ -f "$MANIFEST_FILE" ]; then
        TOTAL_CERTS=0
        while IFS='|' read -r CFNAME CCN CSHA; do
            [ -z "$CCN" ] && continue
            TOTAL_CERTS=$((TOTAL_CERTS + 1))
            cert_is_trusted "$CCN" "$CSHA" "${CERTS_DIR}/${CFNAME}"
            C_RC=$?
            if [ "$C_RC" -eq 0 ]; then
                [ "$CCN" = "ISRG Root X1" ] && ISRG_FOUND=1
            elif [ "$C_RC" -eq 2 ]; then
                UNTRUSTED_CERTS_COUNT=$((UNTRUSTED_CERTS_COUNT + 1))
                if [ -z "$MISSING_CERTS_NAMES" ]; then
                    MISSING_CERTS_NAMES="${CCN}(未信任/过期)"
                else
                    MISSING_CERTS_NAMES="${MISSING_CERTS_NAMES}, ${CCN}(未信任/过期)"
                fi
            else
                MISSING_CERTS_COUNT=$((MISSING_CERTS_COUNT + 1))
                if [ -z "$MISSING_CERTS_NAMES" ]; then
                    MISSING_CERTS_NAMES="$CCN"
                else
                    MISSING_CERTS_NAMES="${MISSING_CERTS_NAMES}, ${CCN}"
                fi
            fi
        done < "$MANIFEST_FILE"

        PROBLEM_CERTS=$((MISSING_CERTS_COUNT + UNTRUSTED_CERTS_COUNT))
        if [ "$PROBLEM_CERTS" -eq 0 ]; then
            ok "系统钥匙串核心根证书巡检通过（${TOTAL_CERTS}/${TOTAL_CERTS} 张主流根证书齐全且有效受信任）。"
        else
            warn "系统钥匙串有 ${PROBLEM_CERTS}/${TOTAL_CERTS} 张现代主流根证书缺失或未信任：${MISSING_CERTS_NAMES}"
            if [ "$ISRG_FOUND" -eq 0 ]; then
                fail "核心根证书「ISRG Root X1」缺失或未设为始终信任（老版本 macOS 打不开大量 HTTPS 网页的元凶）。"
                add_issue "ISRG Root X1 等 ${PROBLEM_CERTS} 张现代主流根证书缺失或未信任。"
            else
                add_warn "${PROBLEM_CERTS} 张现代主流根证书缺失或未信任 (${MISSING_CERTS_NAMES})。"
            fi
            add_suggestion "点击「一键修复」即可离线安全补齐并设置「始终信任」。"
        fi
    else
        cert_is_trusted "ISRG Root X1"
        if [ $? -eq 0 ]; then
            ISRG_FOUND=1
            ok "系统钥匙串中「ISRG Root X1」根证书存在且有效受信任。"
        else
            fail "系统钥匙串中缺少或未信任「ISRG Root X1」根证书！"
            add_issue "缺少或未信任 ISRG Root X1 根证书（老 macOS 常见致命问题）。"
            add_suggestion "点击「一键修复」自动校验指纹并导入官方 ISRG Root X1 根证书。"
        fi
    fi
fi

if [ "$HTTPS_CERT_ERR" -eq 1 ] || { [ "$HTTP_OK" -eq 1 ] && [ "$HTTPS_OK" -eq 0 ] && [ "$HTTPS_INSECURE_OK" -eq 1 ]; }; then
    fail "关键定位：HTTP 或跳过证书可通，但正常 HTTPS 证书校验失败！"
    add_issue "HTTPS 证书信任链校验失败（通常是老 macOS 根证书过期/未信任或系统时间不对）。"
    add_suggestion "先点击「一键修复」补齐根证书并校准时间；若老 Safari 仍不兼容，请使用 Firefox ESR / Firefox Dynasty 或 Chromium Legacy。"
fi

if [ "$HTTPS_TLS_ERR" -eq 1 ]; then
    fail "关键定位：HTTPS 在 TLS 握手阶段失败 (curl 退出码 35/56)！"
    add_issue "老系统 TLS 版本或加密套件过旧，被现代网站拒绝握手。"
    add_suggestion "老版 macOS 自带 Safari / 系统 TLS 过旧，建议安装自带新版 TLS 与证书库的 Firefox ESR / Chromium Legacy。"
fi

PROBLEM_CERTS=$((MISSING_CERTS_COUNT + UNTRUSTED_CERTS_COUNT))
if [ "$ISRG_FOUND" -eq 0 ] || [ "$HTTPS_CERT_ERR" -eq 1 ]; then
    emit_status "https" "fail" "证书异常"
elif [ "$HTTPS_TLS_ERR" -eq 1 ]; then
    emit_status "https" "fail" "TLS过旧"
elif [ "$HTTPS_OK" -eq 0 ]; then
    emit_status "https" "fail" "HTTPS不通"
elif [ "$NSCURL_TESTED" -eq 1 ] && [ "$NSCURL_OK" -eq 0 ]; then
    emit_status "https" "fail" "原生栈受阻"
elif [ "$PROBLEM_CERTS" -gt 0 ]; then
    emit_status "https" "warn" "待补${PROBLEM_CERTS}张证书"
else
    emit_status "https" "ok" "证书/TLS正常"
fi

# ==============================================================================
# [8/8] 防火墙、后台网络进程精确匹配 (T20.2) 与汇总
# ==============================================================================
emit_progress 98 "正在整理检测结果与修复建议..."
section "[8/8] 防火墙检查与诊断结论汇总"

FW_BIN="/usr/libexec/ApplicationFirewall/socketfilterfw"
if [ -x "$FW_BIN" ]; then
    FW_STATE=$("$FW_BIN" --getglobalstate 2>/dev/null)
    info "macOS 应用防火墙: ${FW_STATE:-未知}"
fi

KNOWN_PROCS="clash clash-meta clash-verge mihomo Surge ss-local v2ray xray trojan sing-box LittleSnitchAgent LuLu openvpn wireguard-go Charles Proxyman mitmproxy"
FOUND_PROCS=""
if command -v pgrep >/dev/null 2>&1; then
    for PNAME in $KNOWN_PROCS; do
        PIDS=$(pgrep -x "$PNAME" 2>/dev/null | tr '\n' ',' | sed 's/,$//')
        if [ -n "$PIDS" ]; then
            FOUND_PROCS="${FOUND_PROCS}    ${PNAME} (PID: ${PIDS})\n"
        fi
    done
fi
if [ -n "$FOUND_PROCS" ]; then
    warn "检测到以下常见代理/VPN/防火墙进程正在运行:"
    printf "%b" "$FOUND_PROCS"
else
    ok "未发现常见第三方代理/防火墙拦截进程。"
fi

emit_progress 100 "检测完成"
echo ""
if [ "${#ISSUES[@]}" -eq 0 ] && [ "${#WARNINGS[@]}" -eq 0 ]; then
    ok "未发现明显底层网络异常！若仅老版 Safari 打不开网页，请更换 Firefox ESR / Chromium Legacy 或禁用浏览器代理扩展。"
    emit_summary "ok" "检测完成：底层网络、DNS、代理与 HTTPS 均正常"
elif [ "${#ISSUES[@]}" -eq 0 ]; then
    printf "发现以下潜在风险/警告 (%d 项):\n" "${#WARNINGS[@]}"
    i=1
    for item in "${WARNINGS[@]}"; do
        printf "  %d. %s\n" "$i" "$item"
        i=$((i + 1))
    done
    if [ "${#SUGGESTIONS[@]}" -gt 0 ]; then
        echo ""
        printf "建议操作:\n"
        i=1
        for item in "${SUGGESTIONS[@]}"; do
            printf "  %d. %s\n" "$i" "$item"
            i=$((i + 1))
        done
    fi
    emit_summary "warn" "检测完成：发现 ${#WARNINGS[@]} 项潜在风险，可点击「一键修复」处理"
else
    printf "发现以下明确异常 (%d 项):\n" "${#ISSUES[@]}"
    i=1
    for item in "${ISSUES[@]}"; do
        printf "  %d. %s\n" "$i" "$item"
        i=$((i + 1))
    done
    if [ "${#WARNINGS[@]}" -gt 0 ]; then
        echo ""
        printf "潜在风险/警告 (%d 项):\n" "${#WARNINGS[@]}"
        i=1
        for item in "${WARNINGS[@]}"; do
            printf "  %d. %s\n" "$i" "$item"
            i=$((i + 1))
        done
    fi
    if [ "${#SUGGESTIONS[@]}" -gt 0 ]; then
        echo ""
        printf "建议排查/修复步骤:\n"
        i=1
        for item in "${SUGGESTIONS[@]}"; do
            printf "  %d. %s\n" "$i" "$item"
            i=$((i + 1))
        done
    fi
    emit_summary "fail" "检测完成：发现 ${#ISSUES[@]} 项异常，建议立即点击「一键修复」"
fi
