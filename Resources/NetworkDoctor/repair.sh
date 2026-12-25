#!/bin/bash
# ==============================================================================
# Mac网络修复助手 v@APP_VERSION@ - 内置一键修复引擎 (兼容 OS X 10.11 ~ 最新 macOS)
# 用法:
#   repair.sh [--dry-run] [--backup-dir /path/dir] [--backup-file /path/file]
#             [--owner-uid UID] [--owner-gid GID]
# ==============================================================================

set +e

SCRIPT_RES_DIR="$(cd "$(dirname "$0")" && pwd)"
LOG_OK_LABEL="成功"
LOG_FAIL_LABEL="失败"
# shellcheck source=lib/common.sh
. "${SCRIPT_RES_DIR}/lib/common.sh"

DRY_RUN=0
BACKUP_DIR=""
BACKUP_FILE_COMPAT=""
OWNER_UID=""
OWNER_GID=""

while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run)
            DRY_RUN=1
            ;;
        --backup-dir)
            shift
            BACKUP_DIR="$1"
            ;;
        --backup-file)
            shift
            BACKUP_FILE_COMPAT="$1"
            ;;
        --owner-uid)
            shift
            OWNER_UID="$1"
            ;;
        --owner-gid)
            shift
            OWNER_GID="$1"
            ;;
    esac
    shift
done

if [ -z "$BACKUP_DIR" ] && [ -n "$BACKUP_FILE_COMPAT" ]; then
    BACKUP_DIR="$(dirname "$BACKUP_FILE_COMPAT")"
fi

ORIGINAL_BACKUP=""
LAST_BACKUP=""
if [ -n "$BACKUP_DIR" ]; then
    ORIGINAL_BACKUP="${BACKUP_DIR}/original_backup.env"
    LAST_BACKUP="${BACKUP_DIR}/last_backup.env"
fi

ISRG_X1_SHA256="96BCEC06264976F37460779ACF28C5A7CFE8A3C0AAE11A8FFCEE05C0BDDF08C6"

mnd_init_temp_dir "mnd_repair"
mnd_setup_traps

OS_NAME=$(sw_vers -productName 2>/dev/null)
OS_VER=$(sw_vers -productVersion 2>/dev/null)
OS_BUILD=$(sw_vers -buildVersion 2>/dev/null)
OS_MAJOR=$(get_os_major)
OS_MINOR=$(get_os_minor)

printf "Mac网络修复助手 v%s - 一键修复报告\n" "$MND_VERSION"
printf "执行时间: %s\n" "$(date '+%Y-%m-%d %H:%M:%S %z')"
printf "系统版本: %s %s (Build: %s)\n" "${OS_NAME:-Unknown}" "${OS_VER:-Unknown}" "${OS_BUILD:-Unknown}"
[ "$DRY_RUN" -eq 1 ] && printf "运行模式: DRY-RUN (演练模式，不改动系统)\n"

# ==============================================================================
# [0/6] Captive Portal 预检（T03：若处于网页认证状态，不修改 DNS/代理直接提示）
# ==============================================================================
emit_progress 6 "正在进行修复前安全预检..."
if [ "${MND_TEST_SKIP_CAPTIVE:-0}" != "1" ]; then
    CAPTIVE_OUT=$(curl --noproxy '*' -sS -m 5 -D - http://captive.apple.com/hotspot-detect.html 2>&1)
    CAPTIVE_RC=$?
    if [ "$CAPTIVE_RC" -eq 0 ] && ! printf "%s\n" "$CAPTIVE_OUT" | grep -q "<BODY>Success</BODY>"; then
        warn "检测到当前 Wi-Fi 处于「网页登录认证 (Captive Portal)」状态！"
        warn "此时修改 DNS 或代理可能让认证页更难打开，本次已安全跳过所有配置改动。"
        emit_progress 100 "需要网页认证登录"
        emit_summary "warn" "当前 Wi-Fi 需要网页登录认证，请先在浏览器完成登录再试"
        exit 0
    fi
fi

# ==============================================================================
# [1/6] 识别所有目标活跃网络服务 + 两级多服务结构化备份 (T01 / T02)
# ==============================================================================
emit_progress 14 "正在识别活跃网络服务并备份原配置..."
section "[1/6] 识别活跃网络服务并备份原配置"

HW_PORTS=$(networksetup -listallhardwareports 2>/dev/null)
SVC_ORDER=$(networksetup -listnetworkserviceorder 2>/dev/null)
WIFI_INFO=$(detect_wifi_hardware "$HW_PORTS")

WIFI_PORT_NAME=$(echo "$WIFI_INFO" | awk -F'|' '{print $1}')
WIFI_DEV=$(echo "$WIFI_INFO" | awk -F'|' '{print $2}')
[ -z "$WIFI_DEV" ] && WIFI_DEV="en0"
WIFI_SERVICE=$(find_service_by_dev "$SVC_ORDER" "$WIFI_DEV")
[ -z "$WIFI_SERVICE" ] && WIFI_SERVICE="${WIFI_PORT_NAME:-Wi-Fi}"

DEF_IF=$(route -n get default 2>/dev/null | awk '/interface:/{print $2; exit}')
ACTIVE_SERVICE=""
[ -n "$DEF_IF" ] && ACTIVE_SERVICE=$(find_service_by_dev "$SVC_ORDER" "$DEF_IF")

TARGET_SERVICES=("$WIFI_SERVICE")
if [ -n "$ACTIVE_SERVICE" ] && [ "$ACTIVE_SERVICE" != "$WIFI_SERVICE" ]; then
    TARGET_SERVICES+=("$ACTIVE_SERVICE")
    info "检测到当前默认出口服务为「${ACTIVE_SERVICE}」(${DEF_IF})，将与 Wi-Fi「${WIFI_SERVICE}」一并检查。"
else
    info "无线网卡: ${WIFI_DEV}，目标网络服务: ${WIFI_SERVICE}"
fi

# 写入多服务备份文件（供 restore.sh 按 SVC1_ / SVC2_ 完整还原）
write_multi_service_backup() {
    local BFILE="$1"
    local BDIR
    BDIR="$(dirname "$BFILE")"
    mkdir -p "$BDIR" 2>/dev/null

    get_state_field() {
        printf "%s\n" "$1" | awk -F': ' -v k="$2" '$1==k{print $2; exit}'
    }

    {
        printf "BACKUP_VERSION=2\n"
        printf "BACKUP_TIME=%s\n" "$(date '+%Y-%m-%d %H:%M:%S')"
        printf "SVC_COUNT=%d\n" "${#TARGET_SERVICES[@]}"

        local IDX=1
        local SVC
        for SVC in "${TARGET_SERVICES[@]}"; do
            local DNS_VAL="empty"
            local DNS_OUT
            DNS_OUT=$(networksetup -getdnsservers "$SVC" 2>/dev/null)
            if ! printf "%s\n" "$DNS_OUT" | grep -q "There aren't any DNS Servers"; then
                local JOINED
                JOINED=$(printf "%s\n" "$DNS_OUT" | grep -E '^[0-9a-fA-F.:]+$' | tr '\n' ' ' | sed 's/ *$//')
                [ -n "$JOINED" ] && DNS_VAL="$JOINED"
            fi

            local WP SWP SOP PAC AD
            WP=$(networksetup -getwebproxy "$SVC" 2>/dev/null)
            SWP=$(networksetup -getsecurewebproxy "$SVC" 2>/dev/null)
            SOP=$(networksetup -getsocksfirewallproxy "$SVC" 2>/dev/null)
            PAC=$(networksetup -getautoproxyurl "$SVC" 2>/dev/null)
            AD=$(networksetup -getproxyautodiscovery "$SVC" 2>/dev/null)

            printf "SVC%d_NAME=%s\n" "$IDX" "$SVC"
            printf "SVC%d_DNS=%s\n" "$IDX" "$DNS_VAL"
            printf "SVC%d_WP_EN=%s\n" "$IDX" "$(get_state_field "$WP" "Enabled")"
            printf "SVC%d_WP_HOST=%s\n" "$IDX" "$(get_state_field "$WP" "Server")"
            printf "SVC%d_WP_PORT=%s\n" "$IDX" "$(get_state_field "$WP" "Port")"
            printf "SVC%d_SWP_EN=%s\n" "$IDX" "$(get_state_field "$SWP" "Enabled")"
            printf "SVC%d_SWP_HOST=%s\n" "$IDX" "$(get_state_field "$SWP" "Server")"
            printf "SVC%d_SWP_PORT=%s\n" "$IDX" "$(get_state_field "$SWP" "Port")"
            printf "SVC%d_SOP_EN=%s\n" "$IDX" "$(get_state_field "$SOP" "Enabled")"
            printf "SVC%d_SOP_HOST=%s\n" "$IDX" "$(get_state_field "$SOP" "Server")"
            printf "SVC%d_SOP_PORT=%s\n" "$IDX" "$(get_state_field "$SOP" "Port")"
            printf "SVC%d_PAC_EN=%s\n" "$IDX" "$(get_state_field "$PAC" "Enabled")"
            printf "SVC%d_PAC_URL=%s\n" "$IDX" "$(get_state_field "$PAC" "URL")"
            printf "SVC%d_AD_EN=%s\n" "$IDX" "$(printf "%s\n" "$AD" | awk -F': ' '{print $2; exit}')"
            IDX=$((IDX + 1))
        done
    } > "$BFILE"

    chmod 600 "$BFILE" 2>/dev/null
    if [ -n "$OWNER_UID" ] && [ -n "$OWNER_GID" ] && [ "$(id -u)" -eq 0 ]; then
        chown "${OWNER_UID}:${OWNER_GID}" "$BDIR" "$BFILE" 2>/dev/null
    fi
}

WIFI_IP=$(ifconfig "$WIFI_DEV" 2>/dev/null | awk '/inet /{print $2; exit}')
info "修复前 Wi-Fi IPv4: ${WIFI_IP:-无}"
for SVC in "${TARGET_SERVICES[@]}"; do
    info "修复前 DNS (${SVC}):"
    networksetup -getdnsservers "$SVC" 2>/dev/null | sed 's/^/    /'
done
info "修复前代理配置摘要:"
scutil --proxy 2>/dev/null | grep -E 'Enable|Proxy|Port|AutoConfigURL' | sed 's/^/    /'

SHOULD_WRITE_BACKUP=0
if [ -n "$BACKUP_DIR" ] && [ "$DRY_RUN" -eq 0 ]; then
    SHOULD_WRITE_BACKUP=1
elif [ -n "$BACKUP_DIR" ] && [ "${MND_TEST_WRITE_BACKUP:-0}" = "1" ]; then
    SHOULD_WRITE_BACKUP=1
fi

if [ "$SHOULD_WRITE_BACKUP" -eq 1 ]; then
    if [ ! -s "$ORIGINAL_BACKUP" ]; then
        write_multi_service_backup "$ORIGINAL_BACKUP"
        ok "已创建首次原始备份 (${ORIGINAL_BACKUP})，包含 ${#TARGET_SERVICES[@]} 个网络服务。"
    else
        info "已存在首次原始备份 (original_backup.env)，予以保留以免重复修复覆盖初始状态。"
    fi
    write_multi_service_backup "$LAST_BACKUP"
    info "已更新最近一次修复前快照 (last_backup.env)。"
elif [ -n "$BACKUP_DIR" ]; then
    info "[演练] 将维护两级多服务备份：original_backup.env（仅首次写入）+ last_backup.env（涵盖: ${TARGET_SERVICES[*]}）。"
fi

if [ -z "$WIFI_IP" ] || echo "$WIFI_IP" | grep -q "^169\.254\."; then
    warn "当前 Wi-Fi IP 异常 (${WIFI_IP:-无})，尝试自动续租 DHCP..."
    if [ "$DRY_RUN" -eq 0 ]; then
        run_priv_log "续租 DHCP (${WIFI_DEV})" ipconfig set "$WIFI_DEV" DHCP
        sleep 3
        WIFI_IP=$(ifconfig "$WIFI_DEV" 2>/dev/null | awk '/inet /{print $2; exit}')
        info "续租后 Wi-Fi IPv4: ${WIFI_IP:-仍无}"
    else
        info "[演练] 将执行 ipconfig set ${WIFI_DEV} DHCP"
    fi
fi

if [ -n "$WIFI_IP" ] && ! echo "$WIFI_IP" | grep -q "^169\.254\."; then
    emit_status "wifi" "ok" "$WIFI_IP"
elif [ -n "$ACTIVE_SERVICE" ] && [ "$ACTIVE_SERVICE" != "$WIFI_SERVICE" ]; then
    emit_status "wifi" "ok" "主用${ACTIVE_SERVICE}"
else
    emit_status "wifi" "fail" "IP异常"
fi

# ==============================================================================
# [2/6] 按需关闭失效系统代理（T03：保留实测可用代理，避免误伤公司内网）
# ==============================================================================
emit_progress 30 "正在检查并清理失效的系统代理与 PAC..."
section "[2/6] 按需清理失效系统代理（保留可用代理）"

PROXY_DISABLED_COUNT=0
PROXY_KEPT_COUNT=0
PROXY_ERR_COUNT=0

get_pfield() {
    printf "%s\n" "$1" | awk -F': ' -v k="$2" '$1==k{print $2; exit}'
}

handle_service_proxies() {
    local SVC="$1"
    local WP SWP SOP PAC AD
    WP=$(networksetup -getwebproxy "$SVC" 2>/dev/null)
    SWP=$(networksetup -getsecurewebproxy "$SVC" 2>/dev/null)
    SOP=$(networksetup -getsocksfirewallproxy "$SVC" 2>/dev/null)
    PAC=$(networksetup -getautoproxyurl "$SVC" 2>/dev/null)
    AD=$(networksetup -getproxyautodiscovery "$SVC" 2>/dev/null)

    local EN HOST PORT URL

    # HTTP Proxy
    EN=$(get_pfield "$WP" "Enabled")
    if [ "$EN" = "Yes" ] || [ "${MND_TEST_FORCE_PROXY_FAIL:-0}" = "1" ]; then
        HOST=$(get_pfield "$WP" "Server")
        PORT=$(get_pfield "$WP" "Port")
        if [ "$EN" = "Yes" ] && test_proxy_works "HTTP" "$HOST" "$PORT" >/dev/null; then
            info "「${SVC}」HTTP 代理 (${HOST}:${PORT}) 实测可用，予以保留。"
            PROXY_KEPT_COUNT=$((PROXY_KEPT_COUNT + 1))
        elif [ "$EN" = "Yes" ] || [ "${MND_TEST_FORCE_PROXY_FAIL:-0}" = "1" ]; then
            if [ "$DRY_RUN" -eq 0 ]; then
                run_priv_log "关闭「${SVC}」失效 HTTP 代理" networksetup -setwebproxystate "$SVC" off || PROXY_ERR_COUNT=$((PROXY_ERR_COUNT + 1))
            else
                info "[演练] 检测到「${SVC}」HTTP 代理失效，将关闭。"
            fi
            PROXY_DISABLED_COUNT=$((PROXY_DISABLED_COUNT + 1))
        fi
    fi

    # HTTPS Proxy
    EN=$(get_pfield "$SWP" "Enabled")
    if [ "$EN" = "Yes" ]; then
        HOST=$(get_pfield "$SWP" "Server")
        PORT=$(get_pfield "$SWP" "Port")
        if test_proxy_works "HTTPS" "$HOST" "$PORT" >/dev/null; then
            info "「${SVC}」HTTPS 代理 (${HOST}:${PORT}) 实测可用，予以保留。"
            PROXY_KEPT_COUNT=$((PROXY_KEPT_COUNT + 1))
        else
            if [ "$DRY_RUN" -eq 0 ]; then
                run_priv_log "关闭「${SVC}」失效 HTTPS 代理" networksetup -setsecurewebproxystate "$SVC" off || PROXY_ERR_COUNT=$((PROXY_ERR_COUNT + 1))
            else
                info "[演练] 检测到「${SVC}」HTTPS 代理失效，将关闭。"
            fi
            PROXY_DISABLED_COUNT=$((PROXY_DISABLED_COUNT + 1))
        fi
    fi

    # SOCKS Proxy
    EN=$(get_pfield "$SOP" "Enabled")
    if [ "$EN" = "Yes" ]; then
        HOST=$(get_pfield "$SOP" "Server")
        PORT=$(get_pfield "$SOP" "Port")
        if test_proxy_works "SOCKS" "$HOST" "$PORT" >/dev/null; then
            info "「${SVC}」SOCKS 代理 (${HOST}:${PORT}) 实测可用，予以保留。"
            PROXY_KEPT_COUNT=$((PROXY_KEPT_COUNT + 1))
        else
            if [ "$DRY_RUN" -eq 0 ]; then
                run_priv_log "关闭「${SVC}」失效 SOCKS 代理" networksetup -setsocksfirewallproxystate "$SVC" off || PROXY_ERR_COUNT=$((PROXY_ERR_COUNT + 1))
            else
                info "[演练] 检测到「${SVC}」SOCKS 代理失效，将关闭。"
            fi
            PROXY_DISABLED_COUNT=$((PROXY_DISABLED_COUNT + 1))
        fi
    fi

    # PAC Auto Proxy
    EN=$(get_pfield "$PAC" "Enabled")
    if [ "$EN" = "Yes" ]; then
        URL=$(get_pfield "$PAC" "URL")
        if test_pac_url_works "$URL" >/dev/null; then
            info "「${SVC}」PAC 自动代理 (${URL}) 实测可达，予以保留。"
            PROXY_KEPT_COUNT=$((PROXY_KEPT_COUNT + 1))
        else
            if [ "$DRY_RUN" -eq 0 ]; then
                run_priv_log "关闭「${SVC}」失效 PAC 代理" networksetup -setautoproxystate "$SVC" off || PROXY_ERR_COUNT=$((PROXY_ERR_COUNT + 1))
            else
                info "[演练] 检测到「${SVC}」PAC 代理不可达，将关闭。"
            fi
            PROXY_DISABLED_COUNT=$((PROXY_DISABLED_COUNT + 1))
        fi
    fi

    # 仅在确实关闭了失效代理时顺手关闭 AutoDiscovery
    local AD_EN
    AD_EN=$(printf "%s\n" "$AD" | awk -F': ' '{print $2; exit}')
    if [ "$AD_EN" = "On" ] && [ "$PROXY_DISABLED_COUNT" -gt 0 ]; then
        if [ "$DRY_RUN" -eq 0 ]; then
            run_priv_log "关闭「${SVC}」自动发现代理" networksetup -setproxyautodiscovery "$SVC" off || PROXY_ERR_COUNT=$((PROXY_ERR_COUNT + 1))
        else
            info "[演练] 将同步关闭「${SVC}」自动发现代理 (WPAD)。"
        fi
    fi
}

for SVC in "${TARGET_SERVICES[@]}"; do
    handle_service_proxies "$SVC"
done

if [ "$PROXY_ERR_COUNT" -gt 0 ]; then
    emit_status "proxy" "warn" "部分代理异常"
elif [ "$PROXY_DISABLED_COUNT" -gt 0 ]; then
    ok "已关闭 ${PROXY_DISABLED_COUNT} 项失效系统代理。"
    emit_status "proxy" "ok" "已清失效代理"
elif [ "$PROXY_KEPT_COUNT" -gt 0 ]; then
    ok "现有 ${PROXY_KEPT_COUNT} 项系统代理均实测可用，已安全保留。"
    emit_status "proxy" "ok" "保留可用代理"
else
    info "当前未启用任何系统代理，跳过代理修改。"
    emit_status "proxy" "ok" "无需修改"
fi

# ==============================================================================
# [3/6] 智能 DNS 修复（T03：正常时跳过不破坏内网；异常时公共 DNS → DHCP 回退）
# ==============================================================================
emit_progress 48 "正在检查并按需智能优化 DNS..."
section "[3/6] 按需智能优化 DNS（保护内网 + 自动回退）"

PRE_DNS_IP=$(check_dns_works)
if [ -n "$PRE_DNS_IP" ]; then
    info "当前 DNS 正常（实测解析 -> ${PRE_DNS_IP}），未做修改（避免影响公司/校园内网域名）。"
    emit_status "dns" "ok" "DNS正常(跳过)"
elif [ "$DRY_RUN" -eq 0 ]; then
    for SVC in "${TARGET_SERVICES[@]}"; do
        if run_priv_log "设置「${SVC}」公共 DNS" networksetup -setdnsservers "$SVC" 223.5.5.5 119.29.29.29 114.114.114.114; then
            info "已为「${SVC}」配置公共 DNS: 223.5.5.5, 119.29.29.29, 114.114.114.114"
        fi
    done
    flush_dns_cache

    TEST_IP_PUB=$(wait_dns_works 4)
    if [ -n "$TEST_IP_PUB" ]; then
        ok "公共 DNS 解析生效 (解析成功 -> ${TEST_IP_PUB})，已刷新系统 DNS 缓存。"
        info "（若需撤销，直接点击界面上的「还原备份」按钮即可）"
        emit_status "dns" "ok" "公共DNS生效"
    else
        warn "公共 DNS 在 4 秒内未响应（可能是公司/校园内网拦截了外网 53 端口），正在自动回退为路由器默认 DNS (DHCP)..."
        for SVC in "${TARGET_SERVICES[@]}"; do
            run_priv_log "回退「${SVC}」默认 DNS" networksetup -setdnsservers "$SVC" empty
        done
        flush_dns_cache
        TEST_IP_DHCP=$(wait_dns_works 4)
        if [ -n "$TEST_IP_DHCP" ]; then
            ok "自动回退路由器默认 DNS 成功！域名解析已恢复正常 (-> ${TEST_IP_DHCP})。"
            emit_status "dns" "ok" "默认DNS生效"
        else
            fail "公共 DNS 与路由器默认 DNS 均未能解析域名（请确认 Wi-Fi 是否需要网页登录认证或重启路由器）。"
            emit_status "dns" "fail" "解析失败"
        fi
    fi
else
    info "[演练] 检测到 DNS 异常，将对 [${TARGET_SERVICES[*]}] 执行智能 DNS 修复：先设置公共 DNS 并轮询验证 4s；不通则自动回退 DHCP 默认 DNS。"
fi

# ==============================================================================
# [4/6] 时间校准（T11：sntp -sS -> sntp -s -> ntpdate -u -> HTTP Date + 开启自动对时）
# ==============================================================================
emit_progress 64 "正在校对系统日期与网络实时时间..."
section "[4/6] 检查并校准系统时间（含自动网络对时）"

CUR_YEAR=$(date '+%Y' 2>/dev/null)
CUR_EPOCH=$(date '+%s' 2>/dev/null)
NEED_TIME_SYNC=0

info "当前本机时间: $(date)"
if [ "${MND_TEST_FORCE_TIME_SYNC:-0}" = "1" ]; then
    warn "[测试桩] 强制触发时间校准演练分支。"
    NEED_TIME_SYNC=1
elif [ -n "$CUR_YEAR" ] && [ "$CUR_YEAR" -lt 2024 ] 2>/dev/null; then
    warn "本机年份异常 (${CUR_YEAR})，准备自动校准..."
    NEED_TIME_SYNC=1
fi

NET_DATE=$(curl --noproxy '*' -sI -m 5 -H "Cache-Control: no-cache" "http://www.baidu.com/" 2>/dev/null | grep -i '^Date:' | head -n 1 | sed 's/^[Dd][Aa][Tt][Ee]:[[:space:]]*//' | tr -d '\r')
[ -z "$NET_DATE" ] && NET_DATE=$(curl --noproxy '*' -sI -m 5 -H "Cache-Control: no-cache" "http://www.qq.com/" 2>/dev/null | grep -i '^Date:' | head -n 1 | sed 's/^[Dd][Aa][Tt][Ee]:[[:space:]]*//' | tr -d '\r')

NET_EPOCH=""
if [ -n "$NET_DATE" ]; then
    NET_EPOCH=$(LC_ALL=C date -j -u -f "%a, %d %b %Y %H:%M:%S %Z" "$NET_DATE" "+%s" 2>/dev/null)
    if [ -n "$NET_EPOCH" ] && [ -n "$CUR_EPOCH" ]; then
        DIFF=$((CUR_EPOCH - NET_EPOCH))
        [ "$DIFF" -lt 0 ] && DIFF=$((-DIFF))
        if [ "$DIFF" -gt 300 ]; then
            warn "本机时间与网络时间偏差 ${DIFF} 秒，准备自动校准..."
            NEED_TIME_SYNC=1
        else
            ok "本机时间准确（偏差 ${DIFF} 秒），无需调整。"
            emit_status "time" "ok" "时间准确"
        fi
    fi
fi

if [ "$NEED_TIME_SYNC" -eq 1 ]; then
    if [ "$DRY_RUN" -eq 0 ]; then
        TIME_FIXED=0
        try_time_cmd() {
            local LABEL="$1"
            shift
            local ERR
            ERR=$(run_with_timeout 6 "$@")
            local RC=$?
            if [ "$RC" -eq 0 ]; then
                info "时间同步成功（方式: ${LABEL}）"
                return 0
            fi
            info "时间同步尝试「${LABEL}」失败 (退出码: ${RC}): $(printf "%s" "$ERR" | tr '\r\n' '  ' | cut -c 1-140)"
            return "$RC"
        }

        if command -v sntp >/dev/null 2>&1; then
            if try_time_cmd "sntp -sS ntp.aliyun.com" run_priv sntp -sS ntp.aliyun.com || \
               try_time_cmd "sntp -sS time.apple.com" run_priv sntp -sS time.apple.com || \
               try_time_cmd "sntp -s ntp.aliyun.com" run_priv sntp -s ntp.aliyun.com || \
               try_time_cmd "sntp -s time.apple.com" run_priv sntp -s time.apple.com; then
                TIME_FIXED=1
            fi
        fi
        if [ "$TIME_FIXED" -eq 0 ] && command -v ntpdate >/dev/null 2>&1; then
            if try_time_cmd "ntpdate -u ntp.aliyun.com" run_priv ntpdate -u ntp.aliyun.com || \
               try_time_cmd "ntpdate -u time.apple.com" run_priv ntpdate -u time.apple.com; then
                TIME_FIXED=1
            fi
        fi
        if [ "$TIME_FIXED" -eq 0 ] && [ -n "$NET_EPOCH" ]; then
            UTC_FMT=$(date -u -r "$NET_EPOCH" "+%m%d%H%M%Y.%S" 2>/dev/null)
            if [ -n "$UTC_FMT" ] && try_time_cmd "HTTP Date 兜底" run_priv date -u "$UTC_FMT"; then
                TIME_FIXED=1
            fi
        fi

        if [ "$TIME_FIXED" -eq 1 ]; then
            ok "系统时间已校准为: $(date)"
            if command -v systemsetup >/dev/null 2>&1; then
                run_priv_log "设置 NTP 服务器" systemsetup -setnetworktimeserver time.apple.com
                run_priv_log "开启自动网络对时" systemsetup -setusingnetworktime on
            fi
            emit_status "time" "ok" "已校准"
        else
            fail "所有自动校准方式均未成功，请手动到「系统偏好设置 -> 日期与时间」校正。"
            emit_status "time" "fail" "校准失败"
        fi
    else
        info "[演练] 将按顺序尝试 sntp -sS -> sntp -s -> ntpdate -u -> HTTP Date 校准时间，并开启自动网络对时 (systemsetup -setusingnetworktime on)。"
        emit_status "time" "warn" "待校准"
    fi
elif [ -z "$NET_DATE" ]; then
    emit_status "time" "warn" "未校对"
fi

# ==============================================================================
# [5/6] 老系统离线根证书批量补齐（T08：SHA-256 精确匹配 + macOS 11+ 提示）
# ==============================================================================
emit_progress 78 "正在巡检并补齐/信任老系统主流根证书..."
section "[5/6] 巡检并补齐老系统主流根证书（离线内置 + SHA-256 强校验）"

CERTS_DIR="${SCRIPT_RES_DIR}/certs"
MANIFEST_FILE="${CERTS_DIR}/manifest.txt"

ISRG_FOUND=0
CERT_TOTAL=0
CERT_EXISTED=0
CERT_INSTALLED=0
CERT_FAILED=0
CERT_MANUAL_NEEDED=0

if [ -f "$MANIFEST_FILE" ]; then
    while IFS='|' read -r CFNAME CCN CSHA; do
        [ -z "$CCN" ] && continue
        CERT_TOTAL=$((CERT_TOTAL + 1))

        CFILE="${CERTS_DIR}/${CFNAME}"
        cert_is_trusted "$CCN" "$CSHA" "$CFILE"
        C_RC=$?
        if [ "$C_RC" -eq 0 ]; then
            CERT_EXISTED=$((CERT_EXISTED + 1))
            [ "$CCN" = "ISRG Root X1" ] && ISRG_FOUND=1
            continue
        fi

        if [ "$C_RC" -eq 2 ]; then
            warn "检测到「${CCN}」已存在于钥匙串但未设为信任/指纹不符/已过期，准备重新导入并信任..."
        fi

        if [ ! -s "$CFILE" ]; then
            warn "内置证书文件缺失：${CFNAME} (${CCN})"
            CERT_FAILED=$((CERT_FAILED + 1))
            continue
        fi

        ACTUAL_SHA=$(shasum -a 256 "$CFILE" 2>/dev/null | awk '{print $1}' | tr 'a-f' 'A-F')
        if [ "$ACTUAL_SHA" != "$CSHA" ]; then
            fail "内置证书「${CCN}」SHA-256 校验不匹配，出于安全已跳过导入！"
            CERT_FAILED=$((CERT_FAILED + 1))
            continue
        fi

        if [ "$DRY_RUN" -eq 0 ]; then
            local_cert_err=$(run_priv security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain "$CFILE" 2>&1)
            local_cert_rc=$?
            if [ "$local_cert_rc" -eq 0 ]; then
                ok "已离线导入并信任根证书：${CCN}"
                CERT_INSTALLED=$((CERT_INSTALLED + 1))
                [ "$CCN" = "ISRG Root X1" ] && ISRG_FOUND=1
            elif [ -n "$OS_MAJOR" ] && [ "$OS_MAJOR" -ge 11 ] 2>/dev/null; then
                # macOS 11+ 非交互式 root 修改系统信任可能被系统拒绝
                warn "新系统 (macOS ${OS_VER}) 限制非交互式自动信任根证书「${CCN}」，请打开「钥匙串访问」手动导入并设为「始终信任」。"
                info "  系统返回: $(printf "%s" "$local_cert_err" | tr '\r\n' '  ' | cut -c 1-160)"
                CERT_MANUAL_NEEDED=$((CERT_MANUAL_NEEDED + 1))
            else
                fail "导入并信任根证书「${CCN}」失败 (退出码: ${local_cert_rc}) -> $(printf "%s" "$local_cert_err" | tr '\r\n' '  ' | cut -c 1-180)"
                CERT_FAILED=$((CERT_FAILED + 1))
            fi
        else
            info "[演练] 缺失或未信任「${CCN}」，已核验 SHA-256，真实运行将导入系统钥匙串并信任。"
        fi
    done < "$MANIFEST_FILE"

    if [ "$CERT_INSTALLED" -eq 0 ] && [ "$CERT_FAILED" -eq 0 ] && [ "$CERT_MANUAL_NEEDED" -eq 0 ]; then
        ok "全部 ${CERT_TOTAL} 张主流核心根证书均已齐全且受信任（无需重复安装）。"
    else
        info "根证书统计：共 ${CERT_TOTAL} 张，原有受信任 ${CERT_EXISTED} 张，新补齐 ${CERT_INSTALLED} 张，需手动信任 ${CERT_MANUAL_NEEDED} 张，失败 ${CERT_FAILED} 张。"
    fi
else
    cert_is_trusted "ISRG Root X1" "$ISRG_X1_SHA256"
    if [ $? -eq 0 ]; then
        ISRG_FOUND=1
        ok "系统钥匙串中「ISRG Root X1」根证书已存在且受信任。"
    else
        warn "系统缺少「ISRG Root X1」根证书，正在在线下载并校验指纹..."
        if [ "$DRY_RUN" -eq 0 ] && [ -n "$SAFE_TMP_DIR" ]; then
            TMP_CERT="${SAFE_TMP_DIR}/isrgrootx1.der"
            curl --noproxy '*' -sSL -m 10 -o "$TMP_CERT" "http://x1.i.lencr.org/" 2>/dev/null
            [ ! -s "$TMP_CERT" ] && curl --noproxy '*' -sSL -m 10 -o "$TMP_CERT" "http://letsencrypt.org/certs/isrgrootx1.der" 2>/dev/null
            if [ -s "$TMP_CERT" ]; then
                DL_SHA256=$(shasum -a 256 "$TMP_CERT" 2>/dev/null | awk '{print $1}' | tr 'a-f' 'A-F')
                if [ "$DL_SHA256" = "$ISRG_X1_SHA256" ]; then
                    if run_priv_log "导入并信任「ISRG Root X1」" security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain "$TMP_CERT"; then
                        ok "已成功导入「ISRG Root X1」至系统钥匙串并设为「始终信任」！"
                        ISRG_FOUND=1
                    else
                        CERT_FAILED=$((CERT_FAILED + 1))
                    fi
                else
                    fail "下载文件 SHA-256 指纹不匹配，出于安全已中止导入！"
                    CERT_FAILED=$((CERT_FAILED + 1))
                fi
            else
                fail "下载 ISRG Root X1 根证书失败。"
                CERT_FAILED=$((CERT_FAILED + 1))
            fi
        fi
    fi
fi

# ==============================================================================
# [6/6] 修复后自动复测
# ==============================================================================
emit_progress 90 "修复操作完成，正在复测网络与网页访问..."
section "[6/6] 修复后自动复测网页连通性"

DNS_OK=0
HTTP_OK=0
HTTPS_OK=0
NSCURL_OK=0
HTTPS_TLS_ERR=0
HTTPS_CERT_ERR=0

if ping -c 1 -t 3 223.5.5.5 >/dev/null 2>&1 || nc -z -G 3 223.5.5.5 53 >/dev/null 2>&1; then
    ok "外网 IP 连通正常。"
    emit_status "net" "ok" "外网可达"
else
    fail "外网 IP 仍然不可达。"
    emit_status "net" "fail" "外网不通"
fi

if [ "${MND_TEST_FORCE_DNS_FAIL:-0}" = "1" ]; then
    RES_IP=""
else
    RES_IP=$(check_dns_works)
fi
if [ -n "$RES_IP" ]; then
    ok "DNS 域名解析正常 (-> ${RES_IP})"
    DNS_OK=1
    if [ -n "$PRE_DNS_IP" ]; then
        emit_status "dns" "ok" "DNS正常(跳过)"
    else
        emit_status "dns" "ok" "解析正常"
    fi
else
    fail "DNS 仍无法解析 www.baidu.com / www.qq.com！"
    emit_status "dns" "fail" "解析失败"
fi

HTTP_CODE=$(curl --noproxy '*' -s -o /dev/null -w "%{http_code}" -m 6 http://captive.apple.com/hotspot-detect.html 2>/dev/null)
if [ "$HTTP_CODE" = "200" ]; then
    ok "纯 HTTP 访问正常 (HTTP 200)"
    HTTP_OK=1
else
    warn "纯 HTTP 测试页返回状态码: ${HTTP_CODE:-失败}"
fi

HTTPS_ERR=$(curl --noproxy '*' -sS -o /dev/null -w "%{http_code}" -m 8 https://www.baidu.com 2>&1)
HTTPS_RC=$?
if [ "$HTTPS_RC" -eq 0 ]; then
    ok "HTTPS 访问 https://www.baidu.com 成功 (HTTP ${HTTPS_ERR})"
    HTTPS_OK=1
else
    fail "HTTPS 访问 https://www.baidu.com 仍失败 (curl 退出码: ${HTTPS_RC})"
    info "错误信息: $(echo "$HTTPS_ERR" | tr '\n' ' ' | cut -c 1-160)"
    case "$HTTPS_RC" in
        60|51|58|77) HTTPS_CERT_ERR=1 ;;
        35|56)       HTTPS_TLS_ERR=1 ;;
    esac
fi

if command -v nscurl >/dev/null 2>&1; then
    if nscurl --help 2>&1 | grep -q -- '--max-time'; then
        NS_ERR=$(run_with_timeout 10 nscurl --max-time 8 -o /dev/null https://www.baidu.com)
        NS_RC=$?
    else
        NS_ERR=$(run_with_timeout 8 nscurl -o /dev/null https://www.baidu.com)
        NS_RC=$?
    fi
    if [ "$NS_RC" -eq 0 ]; then
        ok "macOS 原生网络栈 (同 Safari 底层) 访问 https://www.baidu.com 成功！"
        NSCURL_OK=1
    else
        fail "macOS 原生网络栈 (同 Safari 底层) 访问失败 (退出码: ${NS_RC})"
        info "原生栈错误: $(echo "$NS_ERR" | tr '\n' ' ' | cut -c 1-160)"
    fi
else
    NSCURL_OK="$HTTPS_OK"
fi

if [ "$HTTPS_TLS_ERR" -eq 1 ]; then
    emit_status "https" "fail" "TLS过旧"
elif [ "$HTTPS_CERT_ERR" -eq 1 ] || [ "$ISRG_FOUND" -eq 0 ]; then
    emit_status "https" "fail" "证书异常"
elif [ "$CERT_FAILED" -gt 0 ]; then
    emit_status "https" "warn" "部分证书失败"
elif [ "$CERT_MANUAL_NEEDED" -gt 0 ]; then
    emit_status "https" "warn" "需手动信任"
elif [ "$HTTPS_OK" -eq 1 ] && [ "$NSCURL_OK" -eq 1 ]; then
    emit_status "https" "ok" "HTTPS正常"
else
    emit_status "https" "warn" "需浏览器复核"
fi

TUN_ROUTE=$(route -n get default 2>/dev/null | awk '/interface:/{print $2; exit}')
if [ -n "$TUN_ROUTE" ] && [ "$TUN_ROUTE" != "$WIFI_DEV" ]; then
    warn "注意：默认路由目前仍被接口「${TUN_ROUTE}」接管（如为 VPN/TUN 虚拟网卡，请彻底退出 VPN/代理软件后再试）。"
fi

emit_progress 100 "一键修复执行完毕"
echo ""
if [ "$DNS_OK" -eq 1 ] && [ "$HTTPS_OK" -eq 1 ] && [ "$NSCURL_OK" -eq 1 ] && [ "$CERT_FAILED" -eq 0 ] && [ "$CERT_MANUAL_NEEDED" -eq 0 ]; then
    ok "修复完成！底层网络、DNS、代理与 HTTPS 均已正常，现在可以点击「测试打开网页」或刷新浏览器。"
    if [ "$OS_MAJOR" = "10" ] && [ -n "$OS_MINOR" ] && [ "$OS_MINOR" -le 15 ] 2>/dev/null; then
        warn "老系统提示 (${OS_VER})：若个别现代网站在老版 Safari 中依旧打不开，属于老 Safari 内核过旧限制，建议换用 Firefox ESR / Firefox Dynasty 或 Chromium Legacy。"
    fi
    emit_summary "ok" "修复成功！现在可以刷新浏览器打开网页了"
elif [ "$DNS_OK" -eq 1 ] && [ "$HTTPS_OK" -eq 1 ] && [ "$NSCURL_OK" -eq 1 ]; then
    warn "网络与主要网站已恢复，但有部分证书需要留意或手动信任，详情见上方日志。"
    emit_summary "warn" "网络已通，部分根证书需留意或手动信任"
elif [ "$HTTP_OK" -eq 1 ] && { [ "$HTTPS_TLS_ERR" -eq 1 ] || [ "$HTTPS_CERT_ERR" -eq 1 ] || [ "$NSCURL_OK" -eq 0 ]; }; then
    warn "网络与 DNS 已通，但老系统 (${OS_VER}) 原生 TLS/证书协议过旧，导致 Safari 无法与现代网站建立安全连接。建议安装 Firefox ESR / Firefox Dynasty 或 Chromium Legacy 浏览器。"
    emit_summary "warn" "底层已修好，但老系统 TLS 过旧，建议更换现代兼容浏览器"
else
    fail "一键修复后仍有网络异常，可点击「导出」或「日志」获取诊断报告排查。"
    emit_summary "fail" "修复后仍存在异常，请查看日志或导出报告排查"
fi
