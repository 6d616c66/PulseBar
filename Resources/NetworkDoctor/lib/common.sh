#!/bin/bash
# ==============================================================================
# Mac网络修复助手 - 公共函数库 (严格兼容 Bash 3.2 / OS X 10.11 ~ 最新 macOS)
# ==============================================================================

# 版本号：构建时由 build.sh 替换 @APP_VERSION@；直接从源码目录运行时自动读 VERSION 文件
MND_VERSION="@APP_VERSION@"
if [ "$MND_VERSION" = "@APP_VERSION@" ]; then
    _MND_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    if [ -f "${_MND_LIB_DIR}/../../VERSION" ]; then
        MND_VERSION="$(tr -d ' \t\r\n' < "${_MND_LIB_DIR}/../../VERSION")"
    else
        MND_VERSION="1.3.0"
    fi
fi

# 日志标签（diagnose.sh 与 repair.sh/restore.sh 可覆盖）
: "${LOG_OK_LABEL:=正常}"
: "${LOG_FAIL_LABEL:=异常}"

# 记录当前正在运行的超时子进程 PID，确保收到 SIGTERM/SIGINT 时一并清理 (T05)
MND_ACTIVE_CHILD_PID=""

cleanup_children() {
    if [ -n "$MND_ACTIVE_CHILD_PID" ]; then
        kill -TERM "$MND_ACTIVE_CHILD_PID" 2>/dev/null
        pkill -TERM -P "$MND_ACTIVE_CHILD_PID" 2>/dev/null
    fi
    pkill -TERM -P $$ 2>/dev/null
    if [ -n "${SAFE_TMP_DIR:-}" ] && [ -d "${SAFE_TMP_DIR:-}" ]; then
        rm -rf "$SAFE_TMP_DIR" 2>/dev/null
    fi
    exit 143
}

mnd_setup_traps() {
    trap cleanup_children TERM INT
}

# 安全清洗协议字段：将换行变为空格、半角竖线变为全角｜ (T12)
sanitize_proto_field() {
    printf "%s" "$1" | tr '\r\n' '  ' | sed 's/|/｜/g'
}

emit_progress() {
    local PCT="$1"
    local MSG
    MSG=$(sanitize_proto_field "$2")
    printf "@@PROGRESS|%s|%s\n" "$PCT" "$MSG"
}

emit_status() {
    local KEY="$1"
    local STATE="$2"
    local LABEL
    LABEL=$(sanitize_proto_field "$3")
    printf "@@STATUS|%s|%s|%s\n" "$KEY" "$STATE" "$LABEL"
}

emit_summary() {
    local STATE="$1"
    local MSG
    MSG=$(sanitize_proto_field "$2")
    printf "@@SUMMARY|%s|%s\n" "$STATE" "$MSG"
}

section() {
    printf "\n============================================================\n"
    printf "%s\n" "$1"
    printf "============================================================\n"
}

ok()   { printf "[%s] %s\n" "$LOG_OK_LABEL" "$1"; }
warn() { printf "[警告] %s\n" "$1"; }
fail() { printf "[%s] %s\n" "$LOG_FAIL_LABEL" "$1"; }
info() { printf "[信息] %s\n" "$1"; }

run_priv() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    else
        sudo "$@"
    fi
}

run_priv_log() {
    local DESC="$1"
    shift
    local ERR_MSG
    ERR_MSG=$(run_priv "$@" 2>&1)
    local RC=$?
    if [ "$RC" -ne 0 ]; then
        local SHORT_ERR
        SHORT_ERR=$(printf "%s" "$ERR_MSG" | tr '\r\n' '  ' | cut -c 1-200)
        fail "${DESC} 失败 (退出码: ${RC})${SHORT_ERR:+ -> $SHORT_ERR}"
    fi
    return "$RC"
}

# 创建私有安全临时目录 (0700)
mnd_init_temp_dir() {
    local PREFIX="${1:-mnd_tmp}"
    SAFE_TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/${PREFIX}.XXXXXX" 2>/dev/null)
    if [ -n "$SAFE_TMP_DIR" ]; then
        chmod 700 "$SAFE_TMP_DIR" 2>/dev/null
    fi
}

# 兼容 OS X 10.11+（无 GNU timeout）的通用超时包装，清理子进程不留孤儿
run_with_timeout() {
    local TO_SEC="$1"
    shift
    local TMP_OUT
    TMP_OUT=$(mktemp "${SAFE_TMP_DIR:-${TMPDIR:-/tmp}}/cmd.XXXXXX" 2>/dev/null) || {
        "$@"
        return $?
    }
    "$@" >"$TMP_OUT" 2>&1 &
    local PID=$!
    MND_ACTIVE_CHILD_PID="$PID"
    local TICKS=0
    local MAX_TICKS=$((TO_SEC * 2))
    while kill -0 "$PID" 2>/dev/null; do
        if [ "$TICKS" -ge "$MAX_TICKS" ]; then
            kill -TERM "$PID" 2>/dev/null
            pkill -TERM -P "$PID" 2>/dev/null
            sleep 0.2
            kill -9 "$PID" 2>/dev/null
            wait "$PID" 2>/dev/null
            MND_ACTIVE_CHILD_PID=""
            echo "命令执行超时 (${TO_SEC}s)"
            rm -f "$TMP_OUT" 2>/dev/null
            return 124
        fi
        sleep 0.5
        TICKS=$((TICKS + 1))
    done
    wait "$PID"
    local RC=$?
    MND_ACTIVE_CHILD_PID=""
    cat "$TMP_OUT"
    rm -f "$TMP_OUT" 2>/dev/null
    return "$RC"
}

# 网络接口与服务名映射
find_service_by_dev() {
    local SVC_ORDER_TEXT="$1"
    local TARGET_DEV="$2"
    printf "%s\n" "$SVC_ORDER_TEXT" | awk -v dev="$TARGET_DEV" '
        /^\([0-9]+\)/ {
            svc=$0
            sub(/^\([0-9]+\) /, "", svc)
        }
        index($0, "Device: " dev ")") > 0 {
            print svc
            exit
        }
    '
}

detect_wifi_hardware() {
    local HW_PORTS_TEXT="$1"
    printf "%s\n" "$HW_PORTS_TEXT" | awk '
        /^Hardware Port: (Wi-Fi|AirPort)/ {
            port=$0
            sub(/^Hardware Port: /, "", port)
            getline
            dev=$0
            sub(/^Device: /, "", dev)
            print port "|" dev
            exit
        }
    '
}

service_exists() {
    local SVC="$1"
    [ -z "$SVC" ] && return 1
    networksetup -listallnetworkservices 2>/dev/null | sed '1d; s/^\*//' | grep -Fxq -- "$SVC"
}

# DNS 工具
flush_dns_cache() {
    run_priv dscacheutil -flushcache 2>/dev/null
    run_priv killall -HUP mDNSResponder 2>/dev/null
    if command -v discoveryutil >/dev/null 2>&1; then
        run_priv discoveryutil mdnsflushcache 2>/dev/null
        run_priv discoveryutil udnsflushcaches 2>/dev/null
    fi
}

check_dns_works() {
    if [ "${MND_TEST_FORCE_DNS_FAIL:-0}" = "1" ]; then
        return 1
    fi
    local R1 R2
    R1=$(dscacheutil -q host -a name www.baidu.com 2>/dev/null | awk '/ip_address:/{print $2; exit}')
    [ -n "$R1" ] && echo "$R1" && return 0
    R2=$(dscacheutil -q host -a name www.qq.com 2>/dev/null | awk '/ip_address:/{print $2; exit}')
    [ -n "$R2" ] && echo "$R2" && return 0
    return 1
}

wait_dns_works() {
    local MAX_WAIT="$1"
    local I=0
    local RES=""
    while [ "$I" -lt "$MAX_WAIT" ]; do
        RES=$(check_dns_works)
        if [ -n "$RES" ]; then
            echo "$RES"
            return 0
        fi
        sleep 1
        I=$((I + 1))
    done
    return 1
}

# 代理端到端可用性探测：返回 0 表示代理正常可用，非 0 表示失效
test_proxy_works() {
    local P_TYPE="$1"
    local P_HOST="$2"
    local P_PORT="$3"
    if [ "${MND_TEST_FORCE_PROXY_FAIL:-0}" = "1" ]; then
        return 2
    fi
    [ -z "$P_HOST" ] || [ -z "$P_PORT" ] && return 1
    nc -z -G 2 "$P_HOST" "$P_PORT" >/dev/null 2>&1 || return 1

    local TEST_URL="http://captive.apple.com/hotspot-detect.html"
    local P_CODE P_RC
    if [ "$P_TYPE" = "SOCKS" ]; then
        P_CODE=$(curl --socks5-hostname "${P_HOST}:${P_PORT}" -s -o /dev/null -w "%{http_code}" -m 6 "$TEST_URL" 2>/dev/null)
        P_RC=$?
    elif [ "$P_TYPE" = "HTTPS" ]; then
        TEST_URL="https://www.baidu.com"
        P_CODE=$(curl -x "http://${P_HOST}:${P_PORT}" -s -o /dev/null -w "%{http_code}" -m 6 "$TEST_URL" 2>/dev/null)
        P_RC=$?
    else
        P_CODE=$(curl -x "http://${P_HOST}:${P_PORT}" -s -o /dev/null -w "%{http_code}" -m 6 "$TEST_URL" 2>/dev/null)
        P_RC=$?
    fi
    if [ "$P_RC" -eq 0 ] && [ "$P_CODE" != "000" ]; then
        echo "$P_CODE"
        return 0
    fi
    return 2
}

# PAC URL 可达性探测：返回 0 可达，1 为空，2 不可达
test_pac_url_works() {
    local PAC_URL="$1"
    if [ "${MND_TEST_FORCE_PROXY_FAIL:-0}" = "1" ]; then
        return 2
    fi
    [ -z "$PAC_URL" ] && return 1
    local PAC_CODE PAC_RC
    PAC_CODE=$(curl --noproxy '*' -s -o /dev/null -w "%{http_code}" -m 5 "$PAC_URL" 2>/dev/null)
    PAC_RC=$?
    if [ "$PAC_RC" -eq 0 ] && [ "$PAC_CODE" != "000" ] && [ "$PAC_CODE" -lt 400 ] 2>/dev/null; then
        echo "$PAC_CODE"
        return 0
    fi
    echo "${PAC_CODE:-000}"
    return 2
}

# 严格输入校验函数（T07：防止恶意备份文件注入或通配符展开）
is_valid_ipv4() {
    local IP="$1"
    printf "%s" "$IP" | awk -F. '
        NF==4 && $0 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ {
            for (i=1; i<=4; i++) {
                if ($i < 0 || $i > 255) exit 1
            }
            exit 0
        }
        { exit 1 }
    '
}

is_valid_ipv6() {
    local IP="$1"
    case "$IP" in
        *:*)
            printf "%s" "$IP" | grep -Eq '^[0-9a-fA-F:]+$' && return 0
            ;;
    esac
    return 1
}

is_valid_ip() {
    is_valid_ipv4 "$1" || is_valid_ipv6 "$1"
}

is_valid_host() {
    local H="$1"
    [ -z "$H" ] && return 1
    printf "%s" "$H" | grep -Eq '^[A-Za-z0-9._-]+$' && return 0
    is_valid_ipv6 "$H"
}

is_valid_port() {
    local P="$1"
    printf "%s" "$P" | grep -Eq '^[0-9]+$' || return 1
    [ "$P" -ge 1 ] && [ "$P" -le 65535 ]
}

is_valid_pac_url() {
    local U="$1"
    case "$U" in
        http://*|https://*)
            printf "%s" "$U" | grep -Eq "[[:space:]'\"\`\$;]" && return 1
            return 0
            ;;
    esac
    return 1
}

# 检查本机 macOS 主版本号（如 10, 11, 14, 26）
get_os_major() {
    sw_vers -productVersion 2>/dev/null | awk -F. '{print $1}'
}

get_os_minor() {
    sw_vers -productVersion 2>/dev/null | awk -F. '{print $2}'
}

# 缓存 security verify-cert 是否支持 -l 与 -L 参数
_MND_VERIFY_CERT_LL=""
verify_cert_supports_ll() {
    if [ -z "$_MND_VERIFY_CERT_LL" ]; then
        local HELP
        HELP=$(security verify-cert -h 2>&1)
        if printf "%s\n" "$HELP" | grep -q -- " -l " && printf "%s\n" "$HELP" | grep -q -- " -L "; then
            _MND_VERIFY_CERT_LL="yes"
        else
            _MND_VERIFY_CERT_LL="no"
        fi
    fi
    [ "$_MND_VERIFY_CERT_LL" = "yes" ]
}

# 从指定钥匙串遍历所有同名证书，返回是否找到匹配 SHA-256 的有效证书，并输出匹配证书的 SHA-1
# 输出: <sha1>  返回: 0=找到且未过期, 2=找到但已过期, 1=未找到
_find_cert_in_keychain_by_sha() {
    local KC="$1"
    local CN="$2"
    local EXPECT_SHA="$3"
    local OUT_DIR
    OUT_DIR=$(mktemp -d "${SAFE_TMP_DIR:-${TMPDIR:-/tmp}}/kccheck.XXXXXX" 2>/dev/null) || return 1

    local PEMS
    PEMS=$(security find-certificate -a -c "$CN" -p "$KC" 2>/dev/null)
    if [ -z "$PEMS" ]; then
        rm -rf "$OUT_DIR" 2>/dev/null
        return 1
    fi

    printf "%s\n" "$PEMS" | awk -v dir="$OUT_DIR" '
        /-----BEGIN CERTIFICATE-----/ {
            n++
            file = sprintf("%s/c_%d.pem", dir, n)
        }
        file != "" { print > file }
        /-----END CERTIFICATE-----/ {
            close(file)
            file = ""
        }
    '

    local FOUND_EXPIRED=0
    local MATCHED_SHA1=""
    local CF
    for CF in "$OUT_DIR"/c_*.pem; do
        [ -s "$CF" ] || continue
        if [ -n "$EXPECT_SHA" ]; then
            local ACTUAL_SHA
            ACTUAL_SHA=$(openssl x509 -in "$CF" -outform der 2>/dev/null | shasum -a 256 2>/dev/null | awk '{print $1}' | tr 'a-f' 'A-F')
            [ "$ACTUAL_SHA" != "$EXPECT_SHA" ] && continue
        fi
        if openssl x509 -in "$CF" -checkend 0 -noout >/dev/null 2>&1; then
            MATCHED_SHA1=$(openssl x509 -in "$CF" -noout -fingerprint -sha1 2>/dev/null | awk -F= '{print $2}' | tr -d ':' | tr 'a-f' 'A-F')
            echo "$MATCHED_SHA1"
            rm -rf "$OUT_DIR" 2>/dev/null
            return 0
        else
            FOUND_EXPIRED=1
        fi
    done

    rm -rf "$OUT_DIR" 2>/dev/null
    [ "$FOUND_EXPIRED" -eq 1 ] && return 2
    return 1
}

# T08 精确校验根证书存在性、有效期、SHA-256 指纹及信任状态
# 参数: <CN> [EXPECT_SHA256_UPPER] [CERT_DER_PATH] [OVERRIDE_EXTRA_KC]
# 返回: 0=受信任且未过期, 2=存在但未信任或已过期, 1=缺失
cert_is_trusted() {
    local CN="$1"
    local EXPECT_SHA="${2:-}"
    local CERT_FILE="${3:-}"
    local EXTRA_KC="${4:-/Library/Keychains/System.keychain}"
    local SYS_ROOT_KC="/System/Library/Keychains/SystemRootCertificates.keychain"

    # 若指定了自定义测试钥匙串（OVERRIDE_EXTRA_KC != System.keychain），仅在该钥匙串与 verify-cert 下测试
    if [ "$EXTRA_KC" = "/Library/Keychains/System.keychain" ]; then
        _find_cert_in_keychain_by_sha "$SYS_ROOT_KC" "$CN" "$EXPECT_SHA" >/dev/null
        local SRC_RC=$?
        if [ "$SRC_RC" -eq 0 ]; then
            return 0
        fi
    fi

    # 检查 System.keychain（或测试指定钥匙串）
    local SHA1_MATCH
    SHA1_MATCH=$(_find_cert_in_keychain_by_sha "$EXTRA_KC" "$CN" "$EXPECT_SHA")
    local KC_RC=$?
    if [ "$KC_RC" -eq 0 ]; then
        # 优先使用本地 verify-cert 严格校验信任链（不联网）
        if [ -n "$CERT_FILE" ] && [ -s "$CERT_FILE" ] && verify_cert_supports_ll; then
            if [ "$EXTRA_KC" = "/Library/Keychains/System.keychain" ]; then
                security verify-cert -l -L -p basic -q -c "$CERT_FILE" >/dev/null 2>&1 && return 0
            else
                security verify-cert -l -L -p basic -q -N -k "$EXTRA_KC" -c "$CERT_FILE" >/dev/null 2>&1 && return 0
            fi
            return 2
        fi
        # 兜底（旧版不支持 -l/-L）：严格按 SHA-1 指纹核对 admin 信任列表
        if [ -n "$SHA1_MATCH" ]; then
            local DUMP
            DUMP=$(security dump-trust-settings -d 2>/dev/null | tr -d ' :' | tr 'a-f' 'A-F')
            if printf "%s\n" "$DUMP" | grep -q "$SHA1_MATCH"; then
                return 0
            fi
        fi
        return 2
    elif [ "$KC_RC" -eq 2 ]; then
        return 2
    fi

    # 如果没匹配到预期 SHA-256，但钥匙串里存在同名旧证书，返回 2 提示需重装替换
    if [ -n "$EXPECT_SHA" ] && security find-certificate -c "$CN" "$EXTRA_KC" >/dev/null 2>&1; then
        local EXACT_CN_MATCH
        EXACT_CN_MATCH=$(_find_cert_in_keychain_by_sha "$EXTRA_KC" "$CN" "")
        [ -n "$EXACT_CN_MATCH" ] && return 2
    fi
    return 1
}
