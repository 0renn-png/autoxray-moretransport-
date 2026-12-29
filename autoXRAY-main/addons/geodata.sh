#!/bin/bash
# Аддон: обновление geoip.dat / geosite.dat и еженедельный systemd timer

[[ -n "${_AUTOXRAY_ADDON_GEODATA_LOADED:-}" ]] && return 0
_AUTOXRAY_ADDON_GEODATA_LOADED=1

_AUTOXRAY_GEODATA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_AUTOXRAY_GEODATA_ROOT="$(cd "${_AUTOXRAY_GEODATA_DIR}/.." && pwd)"
# shellcheck source=lib/common.sh
source "${_AUTOXRAY_GEODATA_ROOT}/lib/common.sh"
# shellcheck source=lib/validate.sh
source "${_AUTOXRAY_GEODATA_ROOT}/lib/validate.sh"
# shellcheck source=lib/state.sh
source "${_AUTOXRAY_GEODATA_ROOT}/lib/state.sh"

_GEODATA_SHARE_DIR="/usr/local/share/xray"
_GEODATA_MIN_BYTES=102400
_GEODATA_WRAPPER="/usr/local/bin/autoxray-update-geodata"
_GEODATA_SERVICE="/etc/systemd/system/autoxray-geodata.service"
_GEODATA_TIMER="/etc/systemd/system/autoxray-geodata.timer"

_geodata_resolve_source() {
    local requested="${1:-}"
    if [[ -n "$requested" ]]; then
        printf '%s\n' "$requested"
        return 0
    fi
    if state_exists; then
        local src
        src="$(state_get_raw '.addons.geodata_auto_update.source // empty' 2>/dev/null || true)"
        if [[ "$src" == "loyalsoldier" || "$src" == "runetfreedom" ]]; then
            printf '%s\n' "$src"
            return 0
        fi
    fi
    printf '%s\n' "loyalsoldier"
}

_geodata_restore_pair() {
    local geoip_bak="$1"
    local geosite_bak="$2"
    if [[ -n "$geoip_bak" && -f "$geoip_bak" ]]; then
        cp -p "$geoip_bak" "${_GEODATA_SHARE_DIR}/geoip.dat" 2>/dev/null || true
    fi
    if [[ -n "$geosite_bak" && -f "$geosite_bak" ]]; then
        cp -p "$geosite_bak" "${_GEODATA_SHARE_DIR}/geosite.dat" 2>/dev/null || true
    fi
}

_geodata_file_size() {
    local f="$1"
    stat -c '%s' "$f" 2>/dev/null || wc -c < "$f" 2>/dev/null || echo 0
}

geodata_update_now() {
    local explicit_source="${1:-}"
    local source
    source="$(_geodata_resolve_source "$explicit_source")"

    local geoip_url="" geosite_url=""
    case "$source" in
        loyalsoldier)
            geoip_url="https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geoip.dat"
            geosite_url="https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geosite.dat"
            ;;
        runetfreedom)
            geoip_url="https://github.com/runetfreedom/russia-v2ray-rules-dat/releases/latest/download/geoip.dat"
            geosite_url="https://github.com/runetfreedom/russia-v2ray-rules-dat/releases/latest/download/geosite.dat"
            ;;
        *)
            log_err "Неизвестный источник geodata: '${source}' (допустимо: loyalsoldier, runetfreedom)."
            return 1
            ;;
    esac

    ensure_dir "$_GEODATA_SHARE_DIR" "755" || return 1

    local geoip_tmp="${_GEODATA_SHARE_DIR}/.geoip.dat.tmp.$$"
    local geosite_tmp="${_GEODATA_SHARE_DIR}/.geosite.dat.tmp.$$"

    log_info "Загрузка geoip.dat и geosite.dat (источник: ${source})..."
    if ! curl -fsSL --connect-timeout 15 --max-time 180 -o "$geoip_tmp" "$geoip_url" >> "$AUTOXRAY_INSTALL_LOG" 2>&1; then
        rm -f "$geoip_tmp" "$geosite_tmp"
        log_err "Не удалось скачать geoip.dat (${geoip_url})."
        return 1
    fi
    if ! curl -fsSL --connect-timeout 15 --max-time 180 -o "$geosite_tmp" "$geosite_url" >> "$AUTOXRAY_INSTALL_LOG" 2>&1; then
        rm -f "$geoip_tmp" "$geosite_tmp"
        log_err "Не удалось скачать geosite.dat (${geosite_url})."
        return 1
    fi

    local geoip_sz geosite_sz
    geoip_sz="$(_geodata_file_size "$geoip_tmp")"
    geosite_sz="$(_geodata_file_size "$geosite_tmp")"
    if [[ "${geoip_sz:-0}" -le "$_GEODATA_MIN_BYTES" || "${geosite_sz:-0}" -le "$_GEODATA_MIN_BYTES" ]]; then
        rm -f "$geoip_tmp" "$geosite_tmp"
        log_err "Загруженные базы слишком малы (geoip=${geoip_sz} Б, geosite=${geosite_sz} Б, минимум ${_GEODATA_MIN_BYTES} Б). Обновление отменено."
        return 1
    fi

    local geoip_bak="" geosite_bak=""
    [[ -f "${_GEODATA_SHARE_DIR}/geoip.dat" ]] && geoip_bak="$(backup_file "${_GEODATA_SHARE_DIR}/geoip.dat" || true)"
    [[ -f "${_GEODATA_SHARE_DIR}/geosite.dat" ]] && geosite_bak="$(backup_file "${_GEODATA_SHARE_DIR}/geosite.dat" || true)"

    if ! atomic_write "${_GEODATA_SHARE_DIR}/geoip.dat" "$geoip_tmp" "644" "root:root" \
       || ! atomic_write "${_GEODATA_SHARE_DIR}/geosite.dat" "$geosite_tmp" "644" "root:root"; then
        rm -f "$geoip_tmp" "$geosite_tmp"
        _geodata_restore_pair "$geoip_bak" "$geosite_bak"
        log_err "Ошибка атомарной записи geoip.dat / geosite.dat — выполнен откат."
        return 1
    fi

    # Проверяем конфиг Xray с новыми базами перед перезапуском
    if [[ -s "$XRAY_CONFIG_FILE" ]] && command -v xray >/dev/null 2>&1; then
        if ! validate_xray_config "$XRAY_CONFIG_FILE"; then
            _geodata_restore_pair "$geoip_bak" "$geosite_bak"
            log_err "Проверка Xray не прошла с новыми geodata — выполнен откат."
            return 1
        fi
    fi

    if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet xray 2>/dev/null; then
        if ! systemctl restart xray >> "$AUTOXRAY_INSTALL_LOG" 2>&1 || ! systemctl is-active --quiet xray; then
            log_err "Xray не запустился после обновления geodata — выполняется откат."
            if command -v journalctl >/dev/null 2>&1; then
                journalctl -u xray --no-pager -n 15 >&2 || true
            fi
            _geodata_restore_pair "$geoip_bak" "$geosite_bak"
            systemctl restart xray >/dev/null 2>&1 || true
            return 1
        fi
    fi

    if [[ -n "$explicit_source" ]] && state_exists; then
        state_set '.addons.geodata_auto_update.source = $s' --arg s "$source" || true
    fi

    log_ok "Базы geodata обновлены (${source}): geoip=$((geoip_sz / 1024)) КБ, geosite=$((geosite_sz / 1024)) КБ."
    return 0
}

geodata_enable_timer() {
    local source
    source="$(_geodata_resolve_source "${1:-}")"

    if [[ "$source" != "loyalsoldier" && "$source" != "runetfreedom" ]]; then
        log_err "Неизвестный источник geodata: '${source}' (допустимо: loyalsoldier, runetfreedom)."
        return 1
    fi

    cat <<EOF > "$_GEODATA_WRAPPER"
#!/bin/bash
set -o pipefail
export AUTOXRAY_DIR="${AUTOXRAY_DIR}"
if [[ ! -r "\${AUTOXRAY_DIR}/addons/geodata.sh" ]]; then
    echo "Не найден \${AUTOXRAY_DIR}/addons/geodata.sh" >&2
    exit 1
fi
# shellcheck source=/dev/null
source "\${AUTOXRAY_DIR}/addons/geodata.sh"
geodata_update_now "\${1:-}"
EOF
    chmod 755 "$_GEODATA_WRAPPER" || return 1

    cat <<EOF > "$_GEODATA_SERVICE"
[Unit]
Description=AutoXray Geodata Updater (geoip.dat / geosite.dat)
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=${_GEODATA_WRAPPER}
EOF

    cat <<'EOF' > "$_GEODATA_TIMER"
[Unit]
Description=Weekly AutoXray Geodata Update

[Timer]
OnCalendar=Sun *-*-* 04:00:00
RandomizedDelaySec=1h
Persistent=true

[Install]
WantedBy=timers.target
EOF

    chmod 644 "$_GEODATA_SERVICE" "$_GEODATA_TIMER"
    run_logged "Перезагрузка systemd daemon" systemctl daemon-reload || return 1
    run_logged "Включение таймера autoxray-geodata.timer" systemctl enable --now autoxray-geodata.timer || return 1

    if state_exists; then
        state_set '.addons.geodata_auto_update.enabled = true | .addons.geodata_auto_update.source = $s' \
            --arg s "$source" || true
    fi

    log_ok "Еженедельное автообновление geodata включено (источник: ${source}, Вс 04:00 + jitter 1ч)."
    return 0
}

geodata_disable_timer() {
    if command -v systemctl >/dev/null 2>&1; then
        systemctl disable --now autoxray-geodata.timer >/dev/null 2>&1 || true
        systemctl stop autoxray-geodata.service >/dev/null 2>&1 || true
    fi
    rm -f "$_GEODATA_TIMER" "$_GEODATA_SERVICE" "$_GEODATA_WRAPPER"
    if command -v systemctl >/dev/null 2>&1; then
        systemctl daemon-reload >/dev/null 2>&1 || true
    fi

    if state_exists; then
        state_set '.addons.geodata_auto_update.enabled = false' || true
    fi

    log_ok "Автообновление geodata отключено."
    return 0
}

geodata_status() {
    local timer_state="inactive"
    if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet autoxray-geodata.timer 2>/dev/null; then
        timer_state="active"
    fi

    local source
    source="$(_geodata_resolve_source "")"

    echo "Таймер autoxray-geodata.timer: ${timer_state}"
    echo "Источник баз: ${source}"

    local f path sz mtime
    for f in geoip.dat geosite.dat; do
        path="${_GEODATA_SHARE_DIR}/${f}"
        if [[ -f "$path" ]]; then
            sz="$(_geodata_file_size "$path")"
            mtime="$(date -r "$path" '+%Y-%m-%d %H:%M' 2>/dev/null || echo 'unknown')"
            echo "  ${f}: $((sz / 1024)) КБ (обновлён: ${mtime})"
        else
            echo "  ${f}: отсутствует"
        fi
    done
    return 0
}
