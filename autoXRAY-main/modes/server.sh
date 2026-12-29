#!/bin/bash
# Orchestrator for primary EU VPN server mode (server).

[[ -n "${_AUTOXRAY_MODE_SERVER_LOADED:-}" ]] && return 0
_AUTOXRAY_MODE_SERVER_LOADED=1

_mode_server_validate_domain() {
    local domain="$1"
    if [[ -z "$domain" ]]; then
        log_err "Домен не задан."
        return 1
    fi
    if [[ ! "$domain" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]] || [[ "$domain" != *.* ]]; then
        log_err "Некорректное имя домена: ${domain}"
        return 1
    fi
    return 0
}

_mode_server_find_legacy_json() {
    local domain="$1"
    local web_path="/var/www/${domain}"
    local f
    [[ -d "$web_path" ]] || return 1
    for f in "$web_path"/*.json; do
        [[ -f "$f" ]] || continue
        if [[ -f "${f%.json}.html" ]] || grep -q '"outbounds"' "$f" 2>/dev/null; then
            printf '%s\n' "$f"
            return 0
        fi
    done
    return 1
}

mode_server_install() {
    local domain="${1:-}"
    local fp="${2:-firefox}"
    local routing_preset="${3:-ru}"
    local xray_ver="${4:-${AUTOXRAY_XRAY_PIN:-v26.12.22}}"
    local non_interactive="${5:-false}"
    local total_steps=8

    _mode_server_validate_domain "$domain" || return 1
    case "$routing_preset" in
        ru|global) ;;
        *)
            log_warn "Неизвестный пресет маршрутизации '${routing_preset}', используем 'ru'."
            routing_preset="ru"
            ;;
    esac

    ui_banner "Установка основного сервера (server)"
    ui_kv_card "Конфигурация запуска" \
        "Режим|${BOLD}server${NC}" \
        "Домен|${CYAN}${domain}${NC}" \
        "Fingerprint|${fp}" \
        "Роутинг|${routing_preset}" \
        "Xray-core|${xray_ver}"

    # [1/8] Preflight checks: ports 80/443 and DNS A/AAAA
    log_step 1 "$total_steps" "Проверка портов 80/443 и DNS-записей (A/AAAA)"
    if ! check_ports_free 80 443; then
        if state_exists || [[ -f /etc/nginx/conf.d/default.conf ]]; then
            log_warn "Порты 80/443 заняты текущей установкой — продолжим обновление/переустановку."
        elif [[ "$non_interactive" != "true" ]]; then
            ui_confirm "Порты 80/443 заняты. Всё равно продолжить?" "n" || return 1
        else
            log_warn "Неинтерактивный режим: продолжаем несмотря на занятые порты 80/443."
        fi
    fi

    if ! check_dns_records "$domain"; then
        log_warn "Проверьте DNS-записи для ${domain} (для ClouDNS оставьте только A-запись без лишней AAAA при проблемах ACME)."
        if [[ "$non_interactive" != "true" ]]; then
            ui_confirm "Продолжить установку несмотря на предупреждение DNS?" "n" || return 1
        fi
    fi

    # [2/8] OS tuning & base deps
    log_step 2 "$total_steps" "Настройка системы (swap, лимиты, journald, sysctl, пакеты)"
    system_apply_all || return 1

    # [3/8] Install Nginx & Xray
    log_step 3 "$total_steps" "Установка Nginx и Xray (${xray_ver})"
    nginx_install || return 1
    xray_install "$xray_ver" || return 1

    # [4/8] TLS certificate setup via acme.sh
    log_step 4 "$total_steps" "Выпуск TLS-сертификата (${domain})"
    tls_setup_cert_group || return 1
    tls_install_acme "mail@${domain}" || return 1
    nginx_write_acme_bootstrap "$domain" || return 1
    tls_issue_cert "$domain" || return 1

    # [5/8] State initialization / preservation + protocol secrets
    log_step 5 "$total_steps" "Инициализация состояния и ключей протоколов"
    local installed_xray_ver
    installed_xray_ver="$(xray_get_version 2>/dev/null | awk '{print $2}' || true)"
    [[ -z "$installed_xray_ver" ]] && installed_xray_ver="$xray_ver"

    local old_legacy_json=""
    old_legacy_json="$(_mode_server_find_legacy_json "$domain" 2>/dev/null || true)"

    if state_exists; then
        local existing_domain
        existing_domain="$(state_get_raw '.domain' 2>/dev/null || true)"
        if [[ "$existing_domain" == "$domain" ]]; then
            log_info "Найдено существующее состояние для ${domain} — сохраняем пользователей и sub_path."
        else
            log_warn "Смена домена: ${existing_domain:-<пусто>} → ${domain}."
        fi
        state_set '.mode = "server" | .domain = $d | .fingerprint = $fp | .routing_preset = $r | .xray_version = $v' \
            --arg d "$domain" --arg fp "$fp" --arg r "$routing_preset" --arg v "$installed_xray_ver" || return 1
    elif [[ -n "$old_legacy_json" ]]; then
        local do_migrate="yes"
        if [[ "$non_interactive" != "true" ]]; then
            echo -e "\n${YEL}Найдена прошлая установка AutoXray (${old_legacy_json}).${NC}"
            if ! ui_confirm "Мигрировать существующую подписку в AutoXray v2?" "y"; then
                do_migrate="no"
            fi
        fi
        if [[ "$do_migrate" == "yes" ]] && state_migrate_legacy "$domain"; then
            log_ok "Миграция выполнена."
            state_set '.mode = "server" | .domain = $d | .fingerprint = $fp | .routing_preset = $r | .xray_version = $v' \
                --arg d "$domain" --arg fp "$fp" --arg r "$routing_preset" --arg v "$installed_xray_ver" || return 1
        else
            log_warn "Создаём новую конфигурацию AutoXray v2."
            state_init "server" "$domain" "$fp" "$routing_preset" || return 1
            state_set '.xray_version = $v' --arg v "$installed_xray_ver" || return 1
        fi
    else
        state_init "server" "$domain" "$fp" "$routing_preset" || return 1
        state_set '.xray_version = $v' --arg v "$installed_xray_ver" || return 1
    fi

    proto_vless_xhttp_init_secrets || return 1
    proto_vless_vision_init_secrets || return 1
    proto_hysteria2_init_secrets || return 1

    # [6/8] Decoy portal generation
    log_step 6 "$total_steps" "Генерация сайта-маскировки (/var/www/${domain})"
    ensure_dir "/var/www/${domain}" 755 root:root || return 1
    decoy_generate "/var/www/${domain}" "${AUTOXRAY_DECOY_OFFLINE:-false}" || return 1

    # [7/8] Subscriptions + Nginx + Xray
    log_step 7 "$total_steps" "Сборка подписок и применение конфигов Nginx / Xray"
    sub_build_all || return 1
    nginx_generate_and_apply || return 1
    xray_generate_and_apply || return 1

    # [8/8] Summary & user links / QR
    log_step 8 "$total_steps" "Готово! Подписки и QR-код"
    local final_sub geo_tag
    final_sub="$(state_user_get 0 "sub_path" 2>/dev/null || true)"
    geo_tag="$(state_get_server_tag 2>/dev/null || echo '🌐')"

    ui_kv_card "Установка AutoXray v2 завершена" \
        "Локация|${BOLD}${geo_tag}${NC}" \
        "Режим|${BOLD}server${NC}" \
        "Домен|${CYAN}${domain}${NC}" \
        "Base64 (.txt)|${GRN}https://${domain}/${final_sub}.txt${NC}" \
        "JSON (.json)|${YEL}https://${domain}/${final_sub}.json${NC} ${DIM}(только Happ)${NC}" \
        "Web UI (.html)|${BLUE}https://${domain}/${final_sub}.html${NC} ${DIM}(в браузере)${NC}"

    sub_print_user_links 0 || true

    if [[ -t 1 && -n "$final_sub" ]] && command -v qrencode >/dev/null 2>&1; then
        echo -e "  ${BOLD}${GRN}QR-код универсальной подписки (.txt)${NC}"
        echo -e "  ${DIM}Сканируйте в VPN-клиенте: v2RayTun / v2rayNG / Hiddify / Throne / Karing${NC}"
        ui_qr_print "https://${domain}/${final_sub}.txt" || true
    fi

    echo -e "${CYAN}╭──────────────────────────────────────────────────────────────${NC}"
    echo -e "${CYAN}│${NC}  ${BOLD}Что дальше?${NC}"
    echo -e "${CYAN}│${NC}    ${GRN}autoxray${NC}          — панель управления и протоколы (PQ-Enc, REALITY)"
    echo -e "${CYAN}│${NC}    ${GRN}autoxray qr${NC}       — показать QR-коды (подписка или отдельные профили)"
    echo -e "${CYAN}│${NC}    ${GRN}autoxray diag${NC}     — полная самодиагностика сервера"
    echo -e "${CYAN}╰──────────────────────────────────────────────────────────────${NC}"
    echo ""
}

mode_server_rebuild() {
    local rotate_decoy="false"
    while (($# > 0)); do
        case "$1" in
            --rotate-decoy) rotate_decoy="true" ;;
            *) log_warn "Неизвестный флаг rebuild: $1" ;;
        esac
        shift
    done

    if ! state_exists; then
        log_err "Файл состояния ${AUTOXRAY_STATE_FILE} не найден. Сначала выполните установку."
        return 1
    fi

    local domain
    domain="$(state_get_raw '.domain')"
    if [[ -z "$domain" ]]; then
        log_err "Домен не указан в ${AUTOXRAY_STATE_FILE}."
        return 1
    fi

    ensure_dir "/var/www/${domain}" 755 root:root || return 1
    if [[ "$rotate_decoy" == "true" ]] || [[ ! -f "/var/www/${domain}/index.html" ]]; then
        log_info "Генерация сайта-маскировки для ${domain}..."
        decoy_generate "/var/www/${domain}" "${AUTOXRAY_DECOY_OFFLINE:-false}" || return 1
    fi

    log_info "Пересборка подписок, Nginx и Xray..."
    sub_build_all || return 1
    nginx_generate_and_apply || return 1
    xray_generate_and_apply || return 1
    log_ok "Пересборка сервера (${domain}) завершена."
}
