#!/bin/bash
# Orchestrator for RU -> EU Xray bridge mode (bridge-xray).

[[ -n "${_AUTOXRAY_MODE_BRIDGE_XRAY_LOADED:-}" ]] && return 0
_AUTOXRAY_MODE_BRIDGE_XRAY_LOADED=1

_bridge_xray_trim_line() {
    local s="$1"
    s="${s//$'\r'/}"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

_bridge_xray_collect_uris() {
    local non_interactive="$1"
    local vless_file="$2"
    local use_stdin="$3"
    shift 3
    local raw_args=("$@")
    local collected=()
    local line trimmed

    if [[ -n "$vless_file" ]]; then
        if [[ ! -f "$vless_file" ]]; then
            log_err "Файл со ссылками vless:// не найден: ${vless_file}"
            return 1
        fi
        while IFS= read -r line || [[ -n "$line" ]]; do
            trimmed="$(_bridge_xray_trim_line "$line")"
            [[ -z "$trimmed" || "$trimmed" == \#* ]] && continue
            collected+=("$trimmed")
        done < "$vless_file"
    fi

    if [[ "$use_stdin" == "true" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            trimmed="$(_bridge_xray_trim_line "$line")"
            [[ -z "$trimmed" || "$trimmed" == \#* ]] && continue
            collected+=("$trimmed")
        done
    fi

    local arg
    for arg in "${raw_args[@]}"; do
        trimmed="$(_bridge_xray_trim_line "$arg")"
        [[ -z "$trimmed" ]] && continue
        if [[ "$trimmed" == vless://* ]]; then
            collected+=("$trimmed")
        elif [[ -f "$trimmed" ]]; then
            while IFS= read -r line || [[ -n "$line" ]]; do
                line="$(_bridge_xray_trim_line "$line")"
                [[ -z "$line" || "$line" == \#* ]] && continue
                collected+=("$line")
            done < "$trimmed"
        else
            log_warn "Пропущен неизвестный аргумент (ожидалась vless:// ссылка или файл)."
        fi
    done

    if ((${#collected[@]} == 0)) && [[ "$non_interactive" != "true" ]]; then
        echo "" >&2
        echo -e "${YEL}Вставьте EU vless:// ссылки по одной на строку (ввод скрыт для безопасности).${NC}" >&2
        echo -e "${DIM}Нажмите Enter на пустой строке, когда закончите:${NC}" >&2
        local idx=0
        while true; do
            IFS= read -rsp "> " line </dev/tty || break
            echo "" >&2
            trimmed="$(_bridge_xray_trim_line "$line")"
            [[ -z "$trimmed" ]] && break
            if [[ "$trimmed" != vless://* ]]; then
                echo -e "${RED}Строка должна начинаться с vless:// — пропущена.${NC}" >&2
                continue
            fi
            collected+=("$trimmed")
            idx=$((idx + 1))
            echo -e "${GRN}  Добавлена ссылка #${idx}${NC}" >&2
        done
    fi

    if ((${#collected[@]} == 0)); then
        log_err "Не передано ни одной vless:// ссылки для моста."
        return 1
    fi

    printf '%s\n' "${collected[@]}"
}

_bridge_xray_save_nodes() {
    local -a uris=("$@")
    local uri node_json parsed_ok=0

    state_bridge_clear || return 1
    for uri in "${uris[@]}"; do
        if ! node_json="$(parse_vless_uri "$uri")"; then
            log_err "Ошибка парсинга ссылки vless:// (проверьте формат)."
            continue
        fi
        if ! printf '%s' "$node_json" | jq empty >/dev/null 2>&1; then
            log_err "Парсер вернул некорректный JSON для узла моста."
            continue
        fi
        state_bridge_add_node "$node_json" || return 1
        parsed_ok=$((parsed_ok + 1))
    done

    if ((parsed_ok == 0)); then
        log_err "Ни одна из переданных vless:// ссылок не прошла проверку."
        return 1
    fi

    log_ok "Импортировано EU-узлов для моста: ${parsed_ok}"
    return 0
}

mode_bridge_xray_install() {
    local domain="${1:-}"
    local fp="${2:-firefox}"
    shift 2 2>/dev/null || shift $#

    local routing_preset="ru"
    local xray_ver="${AUTOXRAY_XRAY_PIN:-v26.12.22}"
    local non_interactive="false"
    local vless_file=""
    local use_stdin="false"
    local raw_vless_args=()
    local total_steps=8

    if [[ -z "$domain" ]]; then
        log_err "Домен моста не задан."
        return 1
    fi
    if [[ ! "$domain" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]] || [[ "$domain" != *.* ]]; then
        log_err "Некорректное имя домена: ${domain}"
        return 1
    fi

    while (($# > 0)); do
        case "$1" in
            --routing)
                routing_preset="${2:-ru}"
                shift 2
                ;;
            --xray-version)
                xray_ver="${2:-${AUTOXRAY_XRAY_PIN:-v26.12.22}}"
                shift 2
                ;;
            --vless-file)
                vless_file="${2:-}"
                shift 2
                ;;
            --stdin|-)
                use_stdin="true"
                shift
                ;;
            --non-interactive)
                non_interactive="true"
                shift
                ;;
            *)
                raw_vless_args+=("$1")
                shift
                ;;
        esac
    done

    case "$routing_preset" in
        ru|global) ;;
        *) routing_preset="ru" ;;
    esac

    ui_banner "Установка Xray-моста RU → EU (bridge-xray)"
    ui_kv_card "Конфигурация запуска" \
        "Режим|${BOLD}bridge-xray${NC}" \
        "Домен|${CYAN}${domain}${NC}" \
        "Fingerprint|${fp}" \
        "Роутинг|${routing_preset}" \
        "Xray-core|${xray_ver}"

    # Collect and validate all vless:// links before modifying the system
    local uris_raw
    uris_raw="$(_bridge_xray_collect_uris "$non_interactive" "$vless_file" "$use_stdin" "${raw_vless_args[@]}")" || return 1
    local -a vless_uris=()
    local line
    while IFS= read -r line; do
        [[ -n "$line" ]] && vless_uris+=("$line")
    done <<< "$uris_raw"

    # Pre-validate parsing so we fail fast on bad input
    local valid_check=0 uri
    for uri in "${vless_uris[@]}"; do
        if parse_vless_uri "$uri" >/dev/null 2>&1; then
            valid_check=$((valid_check + 1))
        else
            log_warn "Ссылка не прошла предварительную проверку и будет пропущена."
        fi
    done
    if ((valid_check == 0)); then
        log_err "Нет ни одной валидной vless:// ссылки."
        return 1
    fi
    log_info "Валидных EU-ссылок к импорту: ${valid_check}"

    # [1/8] Preflight checks
    log_step 1 "$total_steps" "Проверка портов 80/443 и DNS-записей (A/AAAA)"
    if ! check_ports_free 80 443; then
        if state_exists || [[ -f /etc/nginx/conf.d/default.conf ]]; then
            log_warn "Порты 80/443 заняты текущей установкой — продолжаем."
        elif [[ "$non_interactive" != "true" ]]; then
            ui_confirm "Порты 80/443 заняты. Всё равно продолжить?" "n" || return 1
        fi
    fi

    if ! check_dns_records "$domain"; then
        log_warn "Проверьте DNS-записи для ${domain} (для ClouDNS оставьте только A-запись при проблемах ACME)."
        if [[ "$non_interactive" != "true" ]]; then
            ui_confirm "Продолжить установку несмотря на предупреждение DNS?" "n" || return 1
        fi
    fi

    # [2/8] System tuning & packages
    log_step 2 "$total_steps" "Настройка системы (swap, лимиты, journald, sysctl, пакеты)"
    system_apply_all || return 1

    # [3/8] Install Nginx & Xray
    log_step 3 "$total_steps" "Установка Nginx и Xray (${xray_ver})"
    nginx_install || return 1
    xray_install "$xray_ver" || return 1

    # [4/8] TLS cert
    log_step 4 "$total_steps" "Выпуск TLS-сертификата (${domain})"
    tls_setup_cert_group || return 1
    tls_install_acme "mail@${domain}" || return 1
    nginx_write_acme_bootstrap "$domain" || return 1
    tls_issue_cert "$domain" || return 1

    # [5/8] State + secrets + bridge nodes
    log_step 5 "$total_steps" "Сохранение состояния, ключей и EU-узлов моста"
    local installed_xray_ver
    installed_xray_ver="$(xray_get_version 2>/dev/null | awk '{print $2}' || true)"
    [[ -z "$installed_xray_ver" ]] && installed_xray_ver="$xray_ver"

    if state_exists; then
        state_set '.mode = "bridge-xray" | .domain = $d | .fingerprint = $fp | .routing_preset = $r | .xray_version = $v | .protocols.hysteria2.enabled = false' \
            --arg d "$domain" --arg fp "$fp" --arg r "$routing_preset" --arg v "$installed_xray_ver" || return 1
    else
        state_init "bridge-xray" "$domain" "$fp" "$routing_preset" || return 1
        state_set '.xray_version = $v | .protocols.hysteria2.enabled = false' \
            --arg v "$installed_xray_ver" || return 1
    fi

    proto_vless_xhttp_init_secrets || return 1
    proto_vless_vision_init_secrets || return 1
    _bridge_xray_save_nodes "${vless_uris[@]}" || return 1

    # [6/8] Decoy portal
    log_step 6 "$total_steps" "Генерация сайта-маскировки (/var/www/${domain})"
    ensure_dir "/var/www/${domain}" 755 root:root || return 1
    decoy_generate "/var/www/${domain}" "${AUTOXRAY_DECOY_OFFLINE:-false}" || return 1

    # [7/8] Build subs + Nginx (with /api/v1/authenticate) + Xray (vlessRoute + leastLoad)
    log_step 7 "$total_steps" "Сборка подписок и применение конфигов Nginx / Xray"
    sub_build_all || return 1
    nginx_generate_and_apply || return 1
    xray_generate_and_apply || return 1

    # [8/8] Print links & QR
    log_step 8 "$total_steps" "Готово! Подписки и QR-код"
    local final_sub geo_tag
    final_sub="$(state_user_get 0 "sub_path" 2>/dev/null || true)"
    geo_tag="$(state_get_server_tag 2>/dev/null || echo '🌐')"

    ui_kv_card "Установка Xray-моста завершена" \
        "Локация|${BOLD}${geo_tag}${NC}" \
        "Режим|${BOLD}bridge-xray${NC}" \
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
    echo -e "${CYAN}│${NC}    ${GRN}autoxray${NC}          — панель управления мостом"
    echo -e "${CYAN}│${NC}    ${GRN}autoxray qr${NC}       — показать QR-коды (подписка или отдельные профили)"
    echo -e "${CYAN}│${NC}    ${GRN}autoxray diag${NC}     — полная самодиагностика"
    echo -e "${CYAN}╰──────────────────────────────────────────────────────────────${NC}"
    echo ""
}

mode_bridge_xray_rebuild() {
    local rotate_decoy="false"
    while (($# > 0)); do
        case "$1" in
            --rotate-decoy) rotate_decoy="true" ;;
            *) log_warn "Неизвестный флаг rebuild: $1" ;;
        esac
        shift
    done

    if ! state_exists; then
        log_err "Файл состояния ${AUTOXRAY_STATE_FILE} не найден."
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

    log_info "Пересборка подписок, Nginx и Xray (bridge-xray)..."
    sub_build_all || return 1
    nginx_generate_and_apply || return 1
    xray_generate_and_apply || return 1
    log_ok "Пересборка Xray-моста (${domain}) завершена."
}
