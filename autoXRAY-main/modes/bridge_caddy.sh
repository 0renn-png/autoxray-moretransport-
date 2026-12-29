#!/bin/bash
# Orchestrator for RU -> EU pure Caddy HTTP/2 bridge mode (bridge-caddy).

[[ -n "${_AUTOXRAY_MODE_BRIDGE_CADDY_LOADED:-}" ]] && return 0
_AUTOXRAY_MODE_BRIDGE_CADDY_LOADED=1

_bridge_caddy_trim_line() {
    local s="$1"
    s="${s//$'\r'/}"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

_bridge_caddy_collect_uris() {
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
            trimmed="$(_bridge_caddy_trim_line "$line")"
            [[ -z "$trimmed" || "$trimmed" == \#* ]] && continue
            collected+=("$trimmed")
        done < "$vless_file"
    fi

    if [[ "$use_stdin" == "true" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            trimmed="$(_bridge_caddy_trim_line "$line")"
            [[ -z "$trimmed" || "$trimmed" == \#* ]] && continue
            collected+=("$trimmed")
        done
    fi

    local arg
    for arg in "${raw_args[@]}"; do
        trimmed="$(_bridge_caddy_trim_line "$arg")"
        [[ -z "$trimmed" ]] && continue
        if [[ "$trimmed" == vless://* ]]; then
            collected+=("$trimmed")
        elif [[ -f "$trimmed" ]]; then
            while IFS= read -r line || [[ -n "$line" ]]; do
                line="$(_bridge_caddy_trim_line "$line")"
                [[ -z "$line" || "$line" == \#* ]] && continue
                collected+=("$line")
            done < "$trimmed"
        else
            log_warn "Пропущен неизвестный аргумент (ожидалась vless:// ссылка или файл)."
        fi
    done

    if ((${#collected[@]} == 0)) && [[ "$non_interactive" != "true" ]]; then
        echo "" >&2
        echo -e "${YEL}Вставьте EU vless:// (XHTTP) ссылки по одной на строку (ввод скрыт для безопасности).${NC}" >&2
        echo -e "${DIM}Нажмите Enter на пустой строке, когда закончите:${NC}" >&2
        local idx=0
        while true; do
            IFS= read -rsp "> " line </dev/tty || break
            echo "" >&2
            trimmed="$(_bridge_caddy_trim_line "$line")"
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
        log_err "Не передано ни одной vless:// ссылки для Caddy-моста."
        return 1
    fi

    printf '%s\n' "${collected[@]}"
}

_bridge_caddy_save_nodes() {
    local -a uris=("$@")
    local uri node_json node_type parsed_ok=0

    state_bridge_clear || return 1
    for uri in "${uris[@]}"; do
        if ! node_json="$(parse_vless_uri "$uri")"; then
            log_err "Ошибка парсинга ссылки vless:// (проверьте формат)."
            continue
        fi
        if ! printf '%s' "$node_json" | jq empty >/dev/null 2>&1; then
            log_err "Парсер вернул некорректный JSON для узла Caddy-моста."
            continue
        fi
        node_type="$(printf '%s' "$node_json" | jq -r '.type // ""')"
        if [[ "$node_type" != "xhttp" ]]; then
            log_warn "Узел имеет транспорт '${node_type}' (Caddy-мост предназначен для xhttp)."
        fi
        state_bridge_add_node "$node_json" || return 1
        parsed_ok=$((parsed_ok + 1))
    done

    if ((parsed_ok == 0)); then
        log_err "Ни одна из переданных vless:// ссылок не прошла проверку."
        return 1
    fi

    log_ok "Импортировано EU-узлов для Caddy-моста: ${parsed_ok}"
    return 0
}

mode_bridge_caddy_install() {
    local domain="${1:-}"
    shift 1 2>/dev/null || true

    local web_ui="true"
    local routing_preset="ru"
    local non_interactive="false"
    local vless_file=""
    local use_stdin="false"
    local raw_vless_args=()
    local total_steps=6

    if [[ -z "$domain" ]]; then
        log_err "Домен моста не задан."
        return 1
    fi
    if [[ ! "$domain" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]] || [[ "$domain" != *.* ]]; then
        log_err "Некорректное имя домена: ${domain}"
        return 1
    fi

    # Optional positional web_ui_bool as 2nd argument
    if (($# > 0)); then
        case "$1" in
            true|false)
                web_ui="$1"
                shift
                ;;
        esac
    fi

    while (($# > 0)); do
        case "$1" in
            --no-web-ui)
                web_ui="false"
                shift
                ;;
            --web-ui)
                web_ui="true"
                shift
                ;;
            --routing)
                routing_preset="${2:-ru}"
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

    ui_banner "Установка Caddy-моста RU → EU (bridge-caddy)"
    ui_kv_card "Конфигурация запуска" \
        "Режим|${BOLD}bridge-caddy${NC}" \
        "Домен|${CYAN}${domain}${NC}" \
        "Web UI|${web_ui}" \
        "Роутинг|${routing_preset}"

    # Collect and validate links before changing the system
    local uris_raw
    uris_raw="$(_bridge_caddy_collect_uris "$non_interactive" "$vless_file" "$use_stdin" "${raw_vless_args[@]}")" || return 1
    local -a vless_uris=()
    local line
    while IFS= read -r line; do
        [[ -n "$line" ]] && vless_uris+=("$line")
    done <<< "$uris_raw"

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

    # [1/6] Preflight checks
    log_step 1 "$total_steps" "Проверка портов 80/443 и DNS-записей (A/AAAA)"
    if ! check_ports_free 80 443; then
        if state_exists || [[ -f /etc/caddy/Caddyfile ]]; then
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

    # [2/6] System tuning & base deps
    log_step 2 "$total_steps" "Настройка системы (swap, лимиты, journald, sysctl, пакеты)"
    system_apply_all || return 1

    # [3/6] Install Caddy
    log_step 3 "$total_steps" "Установка Caddy"
    caddy_install || return 1

    # [4/6] State + bridge nodes
    log_step 4 "$total_steps" "Сохранение состояния и EU-узлов моста"
    if state_exists; then
        state_set '.mode = "bridge-caddy" | .domain = $d | .routing_preset = $r | .addons.caddy_web_ui = $w | .protocols.vless_vision.enabled = false | .protocols.hysteria2.enabled = false' \
            --arg d "$domain" --arg r "$routing_preset" --argjson w "$web_ui" || return 1
    else
        state_init "bridge-caddy" "$domain" "firefox" "$routing_preset" || return 1
        state_set '.addons.caddy_web_ui = $w | .protocols.vless_vision.enabled = false | .protocols.hysteria2.enabled = false' \
            --argjson w "$web_ui" || return 1
    fi

    _bridge_caddy_save_nodes "${vless_uris[@]}" || return 1

    # [5/6] Decoy + subscriptions + Caddyfile
    log_step 5 "$total_steps" "Генерация маскировки, подписок и Caddyfile"
    ensure_dir "/var/www/${domain}" 755 root:root || return 1
    decoy_generate "/var/www/${domain}" "${AUTOXRAY_DECOY_OFFLINE:-false}" || return 1
    sub_build_all || return 1
    caddy_generate_and_apply || return 1

    # [6/6] Links & summary
    log_step 6 "$total_steps" "Готово! Подписки и QR-код"
    local final_sub geo_tag
    final_sub="$(state_user_get 0 "sub_path" 2>/dev/null || true)"
    geo_tag="$(state_get_server_tag 2>/dev/null || echo '🌐')"

    if [[ "$web_ui" == "true" ]]; then
        ui_kv_card "Установка Caddy-моста завершена" \
            "Локация|${BOLD}${geo_tag}${NC}" \
            "Режим|${BOLD}bridge-caddy${NC}" \
            "Домен|${CYAN}${domain}${NC}" \
            "Base64 (.txt)|${GRN}https://${domain}/${final_sub}.txt${NC}" \
            "JSON (.json)|${YEL}https://${domain}/${final_sub}.json${NC} ${DIM}(только Happ)${NC}" \
            "Web UI (.html)|${BLUE}https://${domain}/${final_sub}.html${NC} ${DIM}(в браузере)${NC}"
    else
        ui_kv_card "Установка Caddy-моста завершена" \
            "Локация|${BOLD}${geo_tag}${NC}" \
            "Режим|${BOLD}bridge-caddy${NC}" \
            "Домен|${CYAN}${domain}${NC}" \
            "Base64 (.txt)|${GRN}https://${domain}/${final_sub}.txt${NC}" \
            "JSON (.json)|${YEL}https://${domain}/${final_sub}.json${NC} ${DIM}(только Happ)${NC}"
    fi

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

mode_bridge_caddy_rebuild() {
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

    log_info "Пересборка подписок и Caddyfile (bridge-caddy)..."
    sub_build_all || return 1
    caddy_generate_and_apply || return 1
    log_ok "Пересборка Caddy-моста (${domain}) завершена."
}
