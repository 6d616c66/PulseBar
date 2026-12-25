#!/bin/bash
# ==============================================================================
# Mac网络修复助手 v@APP_VERSION@ - 一键还原修复前网络配置引擎
# 特性:
#   - 默认还原 original_backup.env（用户首次修复前的真实初始配置）(T01)
#   - 支持多服务 v2 格式及兼容旧版 v1 单服务格式 (T02)
#   - 关闭通配符展开 (set -f) + 严格字段校验，绝不 source 备份文件 (T07)
#   - 还原成功后将 original_backup.env 归档为 original_backup.restored.<时间戳>.env
# ==============================================================================

set +e
set -f

SCRIPT_RES_DIR="$(cd "$(dirname "$0")" && pwd)"
LOG_OK_LABEL="成功"
LOG_FAIL_LABEL="失败"
# shellcheck source=lib/common.sh
. "${SCRIPT_RES_DIR}/lib/common.sh"

mnd_setup_traps

DRY_RUN=0
BACKUP_DIR=""
BACKUP_FILE=""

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
            BACKUP_FILE="$1"
            ;;
    esac
    shift
done

# 优先读取 original_backup.env；兼容直接传 --backup-file
if [ -z "$BACKUP_FILE" ] && [ -n "$BACKUP_DIR" ]; then
    if [ -s "${BACKUP_DIR}/original_backup.env" ]; then
        BACKUP_FILE="${BACKUP_DIR}/original_backup.env"
    elif [ -s "${BACKUP_DIR}/last_backup.env" ]; then
        BACKUP_FILE="${BACKUP_DIR}/last_backup.env"
    fi
fi

printf "Mac网络修复助手 v%s - 还原备份报告\n" "$MND_VERSION"
printf "执行时间: %s\n" "$(date '+%Y-%m-%d %H:%M:%S %z')"
[ "$DRY_RUN" -eq 1 ] && printf "运行模式: DRY-RUN (演练模式，不改动系统)\n"

if [ -z "$BACKUP_FILE" ] || [ ! -s "$BACKUP_FILE" ]; then
    fail "未找到可还原的备份文件（请先执行过一次「一键修复」）。"
    emit_progress 100 "未找到备份"
    emit_summary "fail" "未找到备份文件，无法还原"
    exit 1
fi

info "读取备份文件: ${BACKUP_FILE}"

# 安全读取任意键值（不 source，不 eval）
kv_get() {
    local KEY="$1"
    awk -v k="${KEY}=" 'index($0, k) == 1 { print substr($0, length(k)+1); exit }' "$BACKUP_FILE"
}

BACKUP_TIME=$(kv_get "BACKUP_TIME")
BACKUP_VERSION=$(kv_get "BACKUP_VERSION")
SVC_COUNT=$(kv_get "SVC_COUNT")

ERRS=0
VALIDATED_COUNT=0

restore_one_service() {
    local IDX="$1"
    local SVC="$2"
    local DNS_VAL="$3"
    local WP_EN="$4"; local WP_HOST="$5"; local WP_PORT="$6"
    local SWP_EN="$7"; local SWP_HOST="$8"; local SWP_PORT="$9"
    local SOP_EN="${10}"; local SOP_HOST="${11}"; local SOP_PORT="${12}"
    local PAC_EN="${13}"; local PAC_URL="${14}"
    local AD_EN="${15}"

    if [ -z "$SVC" ] || ! service_exists "$SVC"; then
        fail "服务 #${IDX}「${SVC:-空}」不存在于当前系统中，出于安全已跳过还原。"
        ERRS=$((ERRS + 1))
        return 1
    fi

    VALIDATED_COUNT=$((VALIDATED_COUNT + 1))
    info "----- 还原服务 #${IDX}: ${SVC} -----"
    info "  原 DNS: ${DNS_VAL:-empty}"
    info "  原代理: HTTP=${WP_EN}, HTTPS=${SWP_EN}, SOCKS=${SOP_EN}, PAC=${PAC_EN}, AutoDiscovery=${AD_EN}"

    # 1. DNS 严格校验 (T07)
    if [ -z "$DNS_VAL" ] || [ "$DNS_VAL" = "empty" ]; then
        if [ "$DRY_RUN" -eq 0 ]; then
            run_priv_log "还原「${SVC}」自动 DNS" networksetup -setdnsservers "$SVC" empty || ERRS=$((ERRS + 1))
            ok "  已将「${SVC}」DNS 还原为自动分配 (DHCP)。"
        else
            info "  [演练] 将还原「${SVC}」DNS 为自动分配 (DHCP)。"
        fi
    else
        local VALID_DNS=()
        local DNS_INVALID=0
        local TOKEN
        for TOKEN in $DNS_VAL; do
            if is_valid_ip "$TOKEN"; then
                VALID_DNS+=("$TOKEN")
            else
                fail "  DNS 字段包含非法地址「${TOKEN}」，已拒绝设置！"
                DNS_INVALID=1
                ERRS=$((ERRS + 1))
            fi
        done
        if [ "$DNS_INVALID" -eq 0 ] && [ "${#VALID_DNS[@]}" -gt 0 ]; then
            if [ "$DRY_RUN" -eq 0 ]; then
                run_priv_log "还原「${SVC}」自定义 DNS" networksetup -setdnsservers "$SVC" "${VALID_DNS[@]}" || ERRS=$((ERRS + 1))
                ok "  已将「${SVC}」DNS 还原为: ${VALID_DNS[*]}"
            else
                info "  [演练] 将还原「${SVC}」DNS 为: ${VALID_DNS[*]}"
            fi
        fi
    fi

    # 2. HTTP / HTTPS / SOCKS 代理严格校验
    restore_simple_proxy() {
        local LABEL="$1"
        local SET_CMD="$2"
        local STATE_CMD="$3"
        local EN="$4"
        local HOST="$5"
        local PORT="$6"
        if [ "$EN" = "Yes" ]; then
            if ! is_valid_host "$HOST" || ! is_valid_port "$PORT"; then
                fail "  ${LABEL} 代理字段非法 (host='${HOST}', port='${PORT}')，已拒绝设置！"
                ERRS=$((ERRS + 1))
                return
            fi
            if [ "$DRY_RUN" -eq 0 ]; then
                run_priv_log "还原「${SVC}」${LABEL} 代理" networksetup "$SET_CMD" "$SVC" "$HOST" "$PORT" || ERRS=$((ERRS + 1))
                run_priv_log "启用「${SVC}」${LABEL} 代理" networksetup "$STATE_CMD" "$SVC" on || ERRS=$((ERRS + 1))
            else
                info "  [演练] 将还原「${SVC}」${LABEL} 代理为 ${HOST}:${PORT} 并启用。"
            fi
        elif [ "$EN" = "No" ] || [ -z "$EN" ]; then
            if [ "$DRY_RUN" -eq 0 ]; then
                run_priv_log "关闭「${SVC}」${LABEL} 代理" networksetup "$STATE_CMD" "$SVC" off || ERRS=$((ERRS + 1))
            else
                info "  [演练] 将保持「${SVC}」${LABEL} 代理为关闭。"
            fi
        else
            fail "  ${LABEL} 启用标志非法 ('${EN}')，已跳过。"
            ERRS=$((ERRS + 1))
        fi
    }

    restore_simple_proxy "HTTP" "-setwebproxy" "-setwebproxystate" "$WP_EN" "$WP_HOST" "$WP_PORT"
    restore_simple_proxy "HTTPS" "-setsecurewebproxy" "-setsecurewebproxystate" "$SWP_EN" "$SWP_HOST" "$SWP_PORT"
    restore_simple_proxy "SOCKS" "-setsocksfirewallproxy" "-setsocksfirewallproxystate" "$SOP_EN" "$SOP_HOST" "$SOP_PORT"

    # 3. PAC 代理严格校验
    if [ "$PAC_EN" = "Yes" ]; then
        if ! is_valid_pac_url "$PAC_URL"; then
            fail "  PAC 地址非法 ('${PAC_URL}')，已拒绝设置！"
            ERRS=$((ERRS + 1))
        elif [ "$DRY_RUN" -eq 0 ]; then
            run_priv_log "还原「${SVC}」PAC 代理" networksetup -setautoproxyurl "$SVC" "$PAC_URL" || ERRS=$((ERRS + 1))
            run_priv_log "启用「${SVC}」PAC 代理" networksetup -setautoproxystate "$SVC" on || ERRS=$((ERRS + 1))
        else
            info "  [演练] 将还原「${SVC}」PAC 为 ${PAC_URL} 并启用。"
        fi
    elif [ "$PAC_EN" = "No" ] || [ -z "$PAC_EN" ]; then
        if [ "$DRY_RUN" -eq 0 ]; then
            run_priv_log "关闭「${SVC}」PAC 代理" networksetup -setautoproxystate "$SVC" off || ERRS=$((ERRS + 1))
        else
            info "  [演练] 将保持「${SVC}」PAC 为关闭。"
        fi
    else
        fail "  PAC 启用标志非法 ('${PAC_EN}')，已跳过。"
        ERRS=$((ERRS + 1))
    fi

    # 4. AutoDiscovery 严格校验
    if [ "$AD_EN" = "On" ]; then
        if [ "$DRY_RUN" -eq 0 ]; then
            run_priv_log "开启「${SVC}」自动发现代理" networksetup -setproxyautodiscovery "$SVC" on || ERRS=$((ERRS + 1))
        else
            info "  [演练] 将开启「${SVC}」自动发现代理。"
        fi
    elif [ "$AD_EN" = "Off" ] || [ -z "$AD_EN" ]; then
        if [ "$DRY_RUN" -eq 0 ]; then
            run_priv_log "关闭「${SVC}」自动发现代理" networksetup -setproxyautodiscovery "$SVC" off || ERRS=$((ERRS + 1))
        else
            info "  [演练] 将保持「${SVC}」自动发现代理为关闭。"
        fi
    else
        fail "  自动发现标志非法 ('${AD_EN}')，已跳过。"
        ERRS=$((ERRS + 1))
    fi
}

emit_progress 20 "正在读取备份 (${BACKUP_TIME:-未知})..."
info "备份时间: ${BACKUP_TIME:-未知}"

if [ "$BACKUP_VERSION" = "2" ] && printf "%s" "$SVC_COUNT" | grep -Eq '^[0-9]+$' && [ "$SVC_COUNT" -ge 1 ]; then
    I=1
    while [ "$I" -le "$SVC_COUNT" ]; do
        PCT=$((20 + I * 70 / SVC_COUNT))
        emit_progress "$PCT" "正在还原服务 #${I}/${SVC_COUNT}..."
        restore_one_service "$I" \
            "$(kv_get "SVC${I}_NAME")" \
            "$(kv_get "SVC${I}_DNS")" \
            "$(kv_get "SVC${I}_WP_EN")" "$(kv_get "SVC${I}_WP_HOST")" "$(kv_get "SVC${I}_WP_PORT")" \
            "$(kv_get "SVC${I}_SWP_EN")" "$(kv_get "SVC${I}_SWP_HOST")" "$(kv_get "SVC${I}_SWP_PORT")" \
            "$(kv_get "SVC${I}_SOP_EN")" "$(kv_get "SVC${I}_SOP_HOST")" "$(kv_get "SVC${I}_SOP_PORT")" \
            "$(kv_get "SVC${I}_PAC_EN")" "$(kv_get "SVC${I}_PAC_URL")" \
            "$(kv_get "SVC${I}_AD_EN")"
        I=$((I + 1))
    done
else
    # 兼容旧版 v1 单服务格式
    emit_progress 45 "正在读取旧版单服务备份并校验..."
    restore_one_service "1" \
        "$(kv_get "BACKUP_SERVICE")" \
        "$(kv_get "BACKUP_DNS")" \
        "$(kv_get "BACKUP_WP_EN")" "$(kv_get "BACKUP_WP_HOST")" "$(kv_get "BACKUP_WP_PORT")" \
        "$(kv_get "BACKUP_SWP_EN")" "$(kv_get "BACKUP_SWP_HOST")" "$(kv_get "BACKUP_SWP_PORT")" \
        "$(kv_get "BACKUP_SOP_EN")" "$(kv_get "BACKUP_SOP_HOST")" "$(kv_get "BACKUP_SOP_PORT")" \
        "$(kv_get "BACKUP_PAC_EN")" "$(kv_get "BACKUP_PAC_URL")" \
        "$(kv_get "BACKUP_AD_EN")"
fi

if [ "$DRY_RUN" -eq 0 ] && [ "$VALIDATED_COUNT" -gt 0 ]; then
    flush_dns_cache
    ok "已刷新系统 DNS 缓存。"
fi

# 还原成功后归档 original_backup.env，确保下一次修复重新捕获初始配置 (T01)
if [ "$DRY_RUN" -eq 0 ] && [ "$ERRS" -eq 0 ] && [ "$VALIDATED_COUNT" -gt 0 ]; then
    case "$BACKUP_FILE" in
        */original_backup.env)
            ARCHIVE_FILE="$(dirname "$BACKUP_FILE")/original_backup.restored.$(date '+%Y%m%d_%H%M%S').env"
            mv "$BACKUP_FILE" "$ARCHIVE_FILE" 2>/dev/null && info "已将已还原的原始备份归档为: $(basename "$ARCHIVE_FILE")"
            ;;
    esac
fi

emit_progress 100 "还原完成"
if [ "$VALIDATED_COUNT" -eq 0 ]; then
    fail "没有任何有效网络服务完成还原，请检查上方错误信息。"
    emit_summary "fail" "备份校验未通过，未修改任何系统设置"
    exit 1
elif [ "$ERRS" -eq 0 ]; then
    emit_status "dns" "ok" "已还原DNS"
    emit_status "proxy" "ok" "已还原代理"
    ok "已成功还原 ${VALIDATED_COUNT} 个网络服务的修复前 DNS 与代理配置！"
    emit_summary "ok" "已成功还原修复前的网络配置"
else
    fail "还原过程中有 ${ERRS} 项校验/设置失败，请查看上方错误详情。"
    emit_summary "warn" "还原完成，但有 ${ERRS} 项被拒绝或失败"
fi
