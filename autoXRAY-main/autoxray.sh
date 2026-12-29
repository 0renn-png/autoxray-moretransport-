#!/bin/bash
# AutoXray v2 — Pure Bash CLI & interactive management console.

set -o pipefail

_SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || printf '%s' "${BASH_SOURCE[0]}")"
AUTOXRAY_DIR="$(cd "$(dirname "$_SCRIPT_PATH")" && pwd)"
export AUTOXRAY_DIR

_autoxray_print_help() {
    cat <<EOF
AutoXray v${AUTOXRAY_VERSION:-2.0.0} — модульное управление VPN-сервером и мостами RU -> EU

Использование:
  autoxray                         Интерактивное меню с дашбордом
  autoxray status                  Показать статус и параметры сервера
  autoxray links [user|idx]        Показать ссылки подписки и конфигурации
  autoxray qr [user|idx] [txt|configs|json|html|all]
                                   Показать QR-коды в терминале (по умолчанию: txt)
  autoxray diag                    Полная самодиагностика системы и конфигов
  autoxray protocols               Управление протоколами, шифрованием и FP
  autoxray users [list|add <name>|remove <name>]
                                   Управление пользователями
  autoxray routing [ru|global]     Переключение пресета маршрутизации
  autoxray bridge [list|add <uri>|remove <idx>]
                                   Управление EU-узлами моста (bridge-*)
  autoxray addons [warp|telemt|geodata|firewall]
                                   Аддоны и защита сервера
  autoxray rebuild [--rotate-decoy]
                                   Пересборка подписок и конфигов сервисов
  autoxray backup [out_path]       Создать резервную копию конфигурации
  autoxray restore <archive_path>  Восстановить конфигурацию из архива
  autoxray update [xray|script]    Обновить Xray-core или скрипты AutoXray
  autoxray uninstall               Удалить AutoXray с сервера
  autoxray --help | -h             Показать эту справку
  autoxray --version | -v          Показать версию
EOF
}

# Handle non-root read-only flags before sourcing full stack
case "${1:-}" in
    -h|--help|help)
        if [[ -f "${AUTOXRAY_DIR}/lib/common.sh" ]]; then
            # shellcheck disable=SC1091
            source "${AUTOXRAY_DIR}/lib/common.sh"
        fi
        _autoxray_print_help
        exit 0
        ;;
    -v|--version|version)
        if [[ -f "${AUTOXRAY_DIR}/lib/common.sh" ]]; then
            # shellcheck disable=SC1091
            source "${AUTOXRAY_DIR}/lib/common.sh"
        fi
        echo "AutoXray v${AUTOXRAY_VERSION:-2.0.0}"
        exit 0
        ;;
esac

_autoxray_load_modules() {
    local mod
    local -a required=(
        "lib/common.sh"
        "lib/validate.sh"
        "lib/state.sh"
        "lib/vless_parser.sh"
        "lib/system.sh"
        "lib/tls.sh"
        "lib/decoy.sh"
        "lib/nginx.sh"
        "lib/caddy.sh"
        "lib/xray.sh"
        "lib/subscription.sh"
        "lib/ui.sh"
        "protocols/vless_xhttp.sh"
        "protocols/vless_vision.sh"
        "protocols/hysteria2.sh"
        "modes/server.sh"
        "modes/bridge_xray.sh"
        "modes/bridge_caddy.sh"
    )
    for mod in "${required[@]}"; do
        if [[ ! -f "${AUTOXRAY_DIR}/${mod}" ]]; then
            echo "ОШИБКА: отсутствует модуль ${AUTOXRAY_DIR}/${mod}" >&2
            exit 1
        fi
        # shellcheck disable=SC1090
        source "${AUTOXRAY_DIR}/${mod}"
    done
    # Optional Stage 4/5 modules
    local opt_mod
    for opt_mod in \
        "protocols/vless_reality.sh" \
        "addons/warp.sh" \
        "addons/telemt_webproxy.sh" \
        "addons/geodata.sh"; do
        if [[ -f "${AUTOXRAY_DIR}/${opt_mod}" ]]; then
            # shellcheck disable=SC1090
            source "${AUTOXRAY_DIR}/${opt_mod}"
        fi
    done
}

_autoxray_load_modules
require_root

_autoxray_resolve_user_idx() {
    local ref="${1:-0}"
    local count i name
    count="$(state_user_count 2>/dev/null || echo 0)"
    if ((count <= 0)); then
        log_err "В state.json нет пользователей."
        return 1
    fi
    if [[ "$ref" =~ ^[0-9]+$ ]]; then
        if ((ref >= 0 && ref < count)); then
            printf '%s\n' "$ref"
            return 0
        fi
        log_err "Неверный индекс пользователя: ${ref} (доступно: 0..$((count - 1)))"
        return 1
    fi
    for ((i = 0; i < count; i++)); do
        name="$(state_user_get "$i" "name" 2>/dev/null || true)"
        if [[ "$name" == "$ref" ]]; then
            printf '%s\n' "$i"
            return 0
        fi
    done
    log_err "Пользователь '${ref}' не найден."
    return 1
}

_autoxray_require_state() {
    if ! state_exists; then
        log_err "Конфигурация ${AUTOXRAY_STATE_FILE} не найдена. Сначала выполните установку через install.sh."
        return 1
    fi
    return 0
}

_autoxray_rebuild() {
    _autoxray_require_state || return 1
    local mode
    mode="$(state_get_raw '.mode')"
    case "$mode" in
        server)       mode_server_rebuild "$@" ;;
        bridge-xray)  mode_bridge_xray_rebuild "$@" ;;
        bridge-caddy) mode_bridge_caddy_rebuild "$@" ;;
        *)
            log_err "Неизвестный режим в state.json: ${mode}"
            return 1
            ;;
    esac
}

_autoxray_cmd_links() {
    _autoxray_require_state || return 1
    local idx
    idx="$(_autoxray_resolve_user_idx "${1:-0}")" || return 1
    sub_print_user_links "$idx"
}

_autoxray_cmd_qr() {
    _autoxray_require_state || return 1
    if ! command -v qrencode >/dev/null 2>&1; then
        log_err "Утилита qrencode не установлена."
        return 1
    fi
    local user_ref="${1:-0}"
    local qr_kind="${2:-txt}"
    # Allow shorthand: `autoxray qr configs` / `json` / `html` / `all` / `txt`
    if [[ -z "${2:-}" ]]; then
        case "$user_ref" in
            txt|configs|json|html|all)
                qr_kind="$user_ref"
                user_ref="0"
                ;;
        esac
    fi

    local idx domain sub_path name mode web_ui
    idx="$(_autoxray_resolve_user_idx "$user_ref")" || return 1
    domain="$(state_get_raw '.domain')"
    sub_path="$(state_user_get "$idx" "sub_path")"
    name="$(state_user_get "$idx" "name")"
    mode="$(state_get_raw '.mode')"
    web_ui="$(state_get_raw 'if .addons.caddy_web_ui == false then "false" else "true" end')"

    _autoxray_qr_txt() {
        echo ""
        echo -e "  ${BOLD}${GRN}Base64 URI подписка (.txt)${NC}  ${DIM}— v2RayTun, v2rayNG, Hiddify, Throne, v2rayN, Karing${NC}"
        echo -e "  ${CYAN}https://${domain}/${sub_path}.txt${NC}"
        ui_qr_print "https://${domain}/${sub_path}.txt"
    }
    _autoxray_qr_json() {
        echo ""
        echo -e "  ${BOLD}${YEL}JSON подписка (.json)${NC}  ${DIM}— ТОЛЬКО для Happ / Xray (встроенный роутинг и Fragment)${NC}"
        echo -e "  ${CYAN}https://${domain}/${sub_path}.json${NC}"
        ui_qr_print "https://${domain}/${sub_path}.json"
    }
    _autoxray_qr_html() {
        if [[ "$mode" != "bridge-caddy" || "$web_ui" != "false" ]]; then
            echo ""
            echo -e "  ${BOLD}${BLUE}Web UI (.html)${NC}  ${DIM}— открыть в БРАУЗЕРЕ телефона (НЕ сканировать в VPN-клиенте!)${NC}"
            echo -e "  ${CYAN}https://${domain}/${sub_path}.html${NC}"
            ui_qr_print "https://${domain}/${sub_path}.html"
        else
            log_info "Web UI (.html) отключён для режима bridge-caddy."
        fi
    }
    _autoxray_qr_configs() {
        _sub_load_protocols
        local base_tpl profiles_json='[]' cards_html=""
        local -a uris=()
        base_tpl="$(_sub_load_base_template "$(state_get_raw '.routing_preset // "ru"')")" || return 1
        case "$mode" in
            server)       _sub_collect_server_user "$idx" "$base_tpl" profiles_json uris cards_html ;;
            bridge-xray)  _sub_collect_bridge_xray_user "$idx" "$base_tpl" profiles_json uris cards_html ;;
            bridge-caddy) _sub_collect_bridge_caddy_user "$idx" "$base_tpl" profiles_json uris cards_html ;;
        esac
        if (( ${#uris[@]} == 0 )); then
            log_warn "Нет активных конфигураций для вывода QR."
            return 0
        fi
        local u label_part
        for u in "${uris[@]}"; do
            label_part="${u##*#}"
            if declare -F urldecode >/dev/null 2>&1 && [[ -n "$label_part" && "$label_part" != "$u" ]]; then
                label_part="$(urldecode "$label_part")"
            else
                label_part="конфигурация"
            fi
            echo ""
            echo -e "  ${BOLD}${GRN}${label_part}${NC}"
            if (( ${#u} > 2953 )); then
                log_warn "Ссылка слишком длинная (${#u} байт) для QR — скопируйте её вручную:"
                echo -e "  ${DIM}${u}${NC}"
            else
                ui_qr_print "$u"
            fi
        done
    }

    ui_banner "QR-коды (${name} · ${qr_kind})"
    case "$qr_kind" in
        txt)     _autoxray_qr_txt ;;
        json)    _autoxray_qr_json ;;
        html)    _autoxray_qr_html ;;
        configs) _autoxray_qr_configs ;;
        all)
            _autoxray_qr_txt
            _autoxray_qr_json
            _autoxray_qr_html
            ;;
        *)
            unset -f _autoxray_qr_txt _autoxray_qr_json _autoxray_qr_html _autoxray_qr_configs
            log_err "Неизвестный тип QR: ${qr_kind} (доступно: txt|configs|json|html|all)"
            return 1
            ;;
    esac
    unset -f _autoxray_qr_txt _autoxray_qr_json _autoxray_qr_html _autoxray_qr_configs
}

_autoxray_diag_ok()   { echo -e "  ${GRN}[OK]${NC}   $*"; }
_autoxray_diag_warn() { echo -e "  ${YEL}[WARN]${NC} $*"; }
_autoxray_diag_fail() { echo -e "  ${RED}[FAIL]${NC} $*"; _DIAG_FAILS=$((_DIAG_FAILS + 1)); }

_autoxray_cmd_diag() {
    _autoxray_require_state || return 1
    local _DIAG_FAILS=0
    local domain mode sub_path web_ui days_left hy2_enabled code body

    domain="$(state_get_raw '.domain')"
    mode="$(state_get_raw '.mode')"
    sub_path="$(state_user_get 0 "sub_path" 2>/dev/null || true)"
    web_ui="$(state_get_raw 'if .addons.caddy_web_ui == false then "false" else "true" end')"
    hy2_enabled="$(state_get_raw 'if .protocols.hysteria2.enabled == true then "true" else "false" end')"

    ui_banner "Самодиагностика AutoXray (${domain})"

    # 1. DNS A & AAAA
    echo -e "\n${BOLD}1. DNS-записи (A / AAAA)${NC}"
    if check_dns_records "$domain"; then
        _autoxray_diag_ok "DNS-записи для ${domain} корректны."
    else
        _autoxray_diag_warn "DNS-проверка вернула предупреждение (см. вывод выше)."
    fi

    # 2. Ports 80/443 TCP & UDP
    echo -e "\n${BOLD}2. Слушающие порты 80/443${NC}"
    if ss -tln 2>/dev/null | grep -qE '[:.]80[[:space:]]'; then
        _autoxray_diag_ok "TCP 80 слушается."
    else
        _autoxray_diag_fail "TCP 80 не слушается."
    fi
    if ss -tln 2>/dev/null | grep -qE '[:.]443[[:space:]]'; then
        _autoxray_diag_ok "TCP 443 слушается."
    else
        _autoxray_diag_fail "TCP 443 не слушается."
    fi
    if [[ "$mode" == "server" && "$hy2_enabled" == "true" ]] || [[ "$mode" == "bridge-caddy" ]]; then
        if ss -uln 2>/dev/null | grep -qE '[:.]443[[:space:]]'; then
            _autoxray_diag_ok "UDP 443 слушается."
        else
            _autoxray_diag_warn "UDP 443 не слушается (проверьте Hysteria2 / Caddy HTTP/3)."
        fi
    fi

    # 3. JSON & config validation
    echo -e "\n${BOLD}3. Проверка синтаксиса конфигов${NC}"
    if validate_json_file "$AUTOXRAY_STATE_FILE"; then
        _autoxray_diag_ok "jq empty: ${AUTOXRAY_STATE_FILE}"
    else
        _autoxray_diag_fail "Повреждён JSON: ${AUTOXRAY_STATE_FILE}"
    fi

    if [[ "$mode" == "bridge-caddy" ]]; then
        if validate_caddy_config >/dev/null 2>&1; then
            _autoxray_diag_ok "caddy validate: ${CADDY_CONF}"
        else
            _autoxray_diag_fail "Ошибка caddy validate (${CADDY_CONF})"
        fi
    else
        if validate_json_file "$XRAY_CONFIG_FILE"; then
            _autoxray_diag_ok "jq empty: ${XRAY_CONFIG_FILE}"
        else
            _autoxray_diag_fail "Повреждён JSON: ${XRAY_CONFIG_FILE}"
        fi
        if validate_xray_config "$XRAY_CONFIG_FILE" >/dev/null 2>&1; then
            _autoxray_diag_ok "xray run -test: ${XRAY_CONFIG_FILE}"
        else
            _autoxray_diag_fail "Ошибка xray run -test (${XRAY_CONFIG_FILE})"
        fi
        if validate_nginx_config >/dev/null 2>&1; then
            _autoxray_diag_ok "nginx -t: OK"
        else
            _autoxray_diag_fail "Ошибка nginx -t"
        fi
    fi

    # 4. TLS certificate & private key permissions
    echo -e "\n${BOLD}4. TLS-сертификат и права доступа${NC}"
    if [[ "$mode" == "bridge-caddy" ]]; then
        _autoxray_diag_ok "TLS управляется автоматически сервисом Caddy."
    else
        local privkey="${AUTOXRAY_CERT_DIR}/privkey.pem"
        if [[ -f "$privkey" ]]; then
            local pmode pgrp
            pmode="$(stat -c '%a' "$privkey" 2>/dev/null || echo 'unknown')"
            pgrp="$(stat -c '%G' "$privkey" 2>/dev/null || echo 'unknown')"
            if [[ "$pmode" == "640" ]]; then
                _autoxray_diag_ok "privkey.pem права: ${pmode}"
            else
                _autoxray_diag_fail "privkey.pem права: ${pmode} (ожидается 640!)"
            fi
            if [[ "$pgrp" == "$AUTOXRAY_CERT_GROUP" ]]; then
                _autoxray_diag_ok "privkey.pem группа: ${pgrp}"
            else
                _autoxray_diag_fail "privkey.pem группа: ${pgrp} (ожидается ${AUTOXRAY_CERT_GROUP}!)"
            fi
        else
            _autoxray_diag_fail "Файл приватного ключа не найден: ${privkey}"
        fi

        days_left="$(tls_cert_days_left 2>/dev/null || echo '-1')"
        if [[ "$days_left" =~ ^[0-9]+$ ]]; then
            if ((days_left >= 14)); then
                _autoxray_diag_ok "Срок действия TLS: осталось ${days_left} дн."
            else
                _autoxray_diag_warn "Скоро истекает TLS: осталось ${days_left} дн."
            fi
        else
            _autoxray_diag_fail "Не удалось определить срок действия сертификата."
        fi
    fi

    # 5. systemd services
    echo -e "\n${BOLD}5. Статусы служб systemd${NC}"
    local svc
    local -a svcs=("xray" "nginx")
    [[ "$mode" == "bridge-caddy" ]] && svcs=("caddy")
    for svc in "${svcs[@]}"; do
        if systemctl is-active --quiet "$svc" 2>/dev/null; then
            _autoxray_diag_ok "Служба ${svc}: active"
        else
            _autoxray_diag_fail "Служба ${svc}: НЕ активна"
            if [[ "$svc" == "xray" ]] && command -v journalctl >/dev/null 2>&1; then
                journalctl -u xray --no-pager -n 5 2>/dev/null | sed 's/^/      /' || true
            fi
        fi
    done

    # 6. Local HTTPS endpoints
    echo -e "\n${BOLD}6. Локальная проверка HTTPS (${domain})${NC}"
    code="$(curl -ksS -o /dev/null -w '%{http_code}' --max-time 8 --resolve "${domain}:443:127.0.0.1" "https://${domain}/" 2>/dev/null || true)"
    [[ -n "$code" ]] || code="000"
    if [[ "$code" == "200" ]]; then
        _autoxray_diag_ok "GET https://${domain}/ -> HTTP ${code}"
    else
        _autoxray_diag_fail "GET https://${domain}/ -> HTTP ${code} (ожидается 200)"
    fi

    local auth_tmp
    auth_tmp="$(mktemp)"
    code="$(curl -ksS -o "$auth_tmp" -w '%{http_code}' --max-time 8 -X POST \
        -H 'Content-Type: application/json' -d '{"user":"probe","pass":"probe"}' \
        --resolve "${domain}:443:127.0.0.1" "https://${domain}/api/v1/authenticate" 2>/dev/null || true)"
    [[ -n "$code" ]] || code="000"
    if [[ "$code" == "000" ]]; then
        # Nginx `return 401` без чтения тела POST может вызвать HTTP/2 RST_STREAM в curl — повторяем по HTTP/1.1
        code="$(curl -ksS --http1.1 -o "$auth_tmp" -w '%{http_code}' --max-time 8 -X POST \
            -H 'Content-Type: application/json' -d '{"user":"probe","pass":"probe"}' \
            --resolve "${domain}:443:127.0.0.1" "https://${domain}/api/v1/authenticate" 2>/dev/null || true)"
        [[ -n "$code" ]] || code="000"
    fi
    body="$(cat "$auth_tmp" 2>/dev/null || true)"
    rm -f "$auth_tmp"
    if [[ "$code" == "401" ]] && printf '%s' "$body" | jq empty >/dev/null 2>&1; then
        _autoxray_diag_ok "POST /api/v1/authenticate -> HTTP 401 JSON"
    else
        _autoxray_diag_fail "POST /api/v1/authenticate -> HTTP ${code} (ожидается 401 JSON)"
    fi

    if [[ -n "$sub_path" ]]; then
        local ext
        local -a exts=("txt" "json" "html")
        [[ "$mode" == "bridge-caddy" && "$web_ui" == "false" ]] && exts=("txt" "json")
        for ext in "${exts[@]}"; do
            code="$(curl -ksS -o /dev/null -w '%{http_code}' --max-time 8 --resolve "${domain}:443:127.0.0.1" "https://${domain}/${sub_path}.${ext}" 2>/dev/null || true)"
            [[ -n "$code" ]] || code="000"
            if [[ "$code" == "200" ]]; then
                _autoxray_diag_ok "GET /${sub_path}.${ext} -> HTTP ${code}"
            else
                _autoxray_diag_fail "GET /${sub_path}.${ext} -> HTTP ${code} (ожидается 200)"
            fi
        done
    else
        _autoxray_diag_warn "Не найден sub_path первого пользователя — проверка ссылок пропущена."
    fi

    # 7. Parallel PQ-Enc, REALITY, Addons & Firewall
    echo -e "\n${BOLD}7. Дополнительные модули (PQ-Enc / REALITY / Аддоны / Firewall)${NC}"
    if [[ "$mode" != "bridge-caddy" ]]; then
        local enc_on r_on r_mode r_local
        enc_on="$(state_get_raw 'if .protocols.vless_xhttp.enc_enabled == true then "true" else "false" end')"
        if [[ "$enc_on" == "true" ]]; then
            if ss -tln 2>/dev/null | grep -qE '127\.0\.0\.1:3334[[:space:]]'; then
                _autoxray_diag_ok "PQ-Enc XHTTP (127.0.0.1:3334): слушается"
            else
                _autoxray_diag_fail "PQ-Enc XHTTP (127.0.0.1:3334): НЕ слушается"
            fi
        fi

        r_on="$(state_get_raw 'if .protocols.vless_reality.enabled == true then "true" else "false" end')"
        if [[ "$r_on" == "true" ]]; then
            r_mode="$(state_get_raw '.protocols.vless_reality.mode // "dual_sni"')"
            r_local="$(state_get_raw 'if .protocols.vless_reality.local_target == false then "false" else "true" end')"
            if ss -tln 2>/dev/null | grep -qE '127\.0\.0\.1:2443[[:space:]]'; then
                _autoxray_diag_ok "REALITY Vision (127.0.0.1:2443): слушается"
            else
                _autoxray_diag_fail "REALITY Vision (127.0.0.1:2443): НЕ слушается"
            fi
            if ss -tln 2>/dev/null | grep -qE '127\.0\.0\.1:2444[[:space:]]'; then
                _autoxray_diag_ok "REALITY XHTTP (127.0.0.1:2444): слушается"
            else
                _autoxray_diag_fail "REALITY XHTTP (127.0.0.1:2444): НЕ слушается"
            fi
            if [[ "$r_mode" == "dual_sni" && "$r_local" == "true" ]]; then
                local r_priv="${AUTOXRAY_CERT_DIR}/reality/privkey.pem"
                local r_full="${AUTOXRAY_CERT_DIR}/reality/fullchain.pem"
                if [[ -f "$r_priv" ]]; then
                    local rpmode
                    rpmode="$(stat -c '%a' "$r_priv" 2>/dev/null || echo 'unknown')"
                    if [[ "$rpmode" == "640" ]]; then
                        _autoxray_diag_ok "REALITY privkey.pem права: 640"
                    else
                        _autoxray_diag_fail "REALITY privkey.pem права: ${rpmode} (ожидается 640!)"
                    fi
                else
                    _autoxray_diag_fail "REALITY privkey.pem не найден: ${r_priv}"
                fi
                local r_days
                r_days="$(tls_cert_days_left "$r_full" 2>/dev/null || echo '-1')"
                if [[ "$r_days" =~ ^[0-9]+$ ]]; then
                    if ((r_days >= 14)); then
                        _autoxray_diag_ok "REALITY TLS срок: осталось ${r_days} дн."
                    else
                        _autoxray_diag_warn "REALITY TLS скоро истекает: ${r_days} дн."
                    fi
                else
                    _autoxray_diag_fail "Не удалось проверить срок действия REALITY TLS (${r_full})."
                fi
                if ss -tln 2>/dev/null | grep -qE '127\.0\.0\.1:9443[[:space:]]'; then
                    _autoxray_diag_ok "Nginx local REALITY target (127.0.0.1:9443): слушается"
                else
                    _autoxray_diag_fail "Nginx local REALITY target (127.0.0.1:9443): НЕ слушается"
                fi
            elif [[ "$r_mode" == "self_steal" ]]; then
                if ss -tln 2>/dev/null | grep -qE '127\.0\.0\.1:9443[[:space:]]'; then
                    _autoxray_diag_ok "Nginx self-steal target (127.0.0.1:9443): слушается"
                else
                    _autoxray_diag_fail "Nginx self-steal target (127.0.0.1:9443): НЕ слушается"
                fi
            fi
        fi
    fi

    # WARP
    if [[ "$(state_get_raw 'if .addons.warp.enabled == true then "true" else "false" end')" == "true" ]]; then
        local w_type
        w_type="$(state_get_raw '.addons.warp.type // "wireguard"')"
        if declare -F warp_status >/dev/null 2>&1; then
            _autoxray_diag_ok "WARP: $(warp_status 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g')"
        fi
        if [[ "$w_type" == "cli" ]]; then
            if ss -tln 2>/dev/null | grep -qE '[:.]40000[[:space:]]'; then
                _autoxray_diag_ok "WARP CLI SOCKS5 (40000): слушается"
            else
                _autoxray_diag_fail "WARP CLI SOCKS5 (40000): НЕ слушается"
            fi
        fi
    fi

    # TeleMT
    if [[ "$(state_get_raw 'if .addons.telemt.enabled == true then "true" else "false" end')" == "true" ]]; then
        local tsvc
        for tsvc in telemt tproxy-server; do
            if systemctl is-active --quiet "$tsvc" 2>/dev/null; then
                _autoxray_diag_ok "Служба ${tsvc}: active"
            else
                _autoxray_diag_fail "Служба ${tsvc}: НЕ активна"
            fi
        done
        if ss -tln 2>/dev/null | grep -qE '127\.0\.0\.1:10443[[:space:]]'; then
            _autoxray_diag_ok "TeleMT Xray SOCKS5 (127.0.0.1:10443): слушается"
        else
            _autoxray_diag_fail "TeleMT Xray SOCKS5 (127.0.0.1:10443): НЕ слушается"
        fi
    fi

    # Geodata timer
    if systemctl is-active --quiet autoxray-geodata.timer 2>/dev/null; then
        _autoxray_diag_ok "autoxray-geodata.timer: active"
    else
        _autoxray_diag_warn "autoxray-geodata.timer: не активен"
    fi

    # Firewall
    if declare -F system_firewall_status >/dev/null 2>&1; then
        local fw_line
        fw_line="$(system_firewall_status 2>/dev/null || echo 'n/a')"
        fw_line="${fw_line%%$'\n'*}"
        _autoxray_diag_ok "Firewall: ${fw_line}"
    fi

    echo ""
    if ((_DIAG_FAILS == 0)); then
        log_ok "Диагностика завершена без критических ошибок."
        return 0
    else
        log_err "Обнаружено критических проблем: ${_DIAG_FAILS}."
        return 1
    fi
}

_autoxray_toggle_bool_path() {
    local jq_path="$1"
    local cur
    cur="$(state_get_raw "${jq_path} // false")"
    if [[ "$cur" == "true" ]]; then
        state_set "${jq_path} = false" || return 1
        echo "false"
    else
        state_set "${jq_path} = true" || return 1
        echo "true"
    fi
}

_autoxray_reality_menu() {
    if ! declare -F proto_vless_reality_configure >/dev/null 2>&1; then
        log_err "Модуль protocols/vless_reality.sh не найден."
        return 1
    fi

    local domain r_on r_mode r_sni r_mldsa choice
    domain="$(state_get_raw '.domain')"
    r_on="$(state_get_raw 'if .protocols.vless_reality.enabled == true then "true" else "false" end')"
    r_mode="$(state_get_raw '.protocols.vless_reality.mode // "dual_sni"')"
    r_sni="$(state_get_raw '.protocols.vless_reality.sni // ""')"
    r_mldsa="$(state_get_raw '.protocols.vless_reality.mldsa65_verify // ""')"

    echo -e "\n${BOLD}VLESS REALITY (+ ML-DSA-65):${NC} ${r_on} (mode=${r_mode}, sni=${r_sni:-—}, ml-dsa-65=$([[ -n "$r_mldsa" ]] && echo on || echo off))"
    choice="$(ui_menu "Настройка VLESS REALITY" \
        "Включить: 2-я A-запись ClouDNS / self-steal на том же VPS [рекомендуется]" \
        "Включить: Внешний чистый SNI из вашей AS" \
        "Включить: Один домен (self_steal, заменяет RAW TLS Vision на ${domain})" \
        "Отключить VLESS REALITY")"

    case "$choice" in
        0) return 0 ;;
        1)
            local sni check_res mldsa="false"
            sni="$(ui_prompt "Введите 2-й домен/поддомен ClouDNS (A-запись → IP этого VPS)")"
            [[ -z "$sni" ]] && { log_err "SNI не задан."; return 1; }
            check_res="$(proto_vless_reality_check_sni "$sni" 2>&1 | tail -n 1 || true)"
            if [[ "$check_res" != "local" ]]; then
                log_warn "DNS ${sni} не совпал с локальным IPv4 (${check_res}). Убедитесь, что A-запись указывает на этот VPS."
                ui_confirm "Всё равно продолжить настройку?" "n" || return 0
            fi
            ui_confirm "Включить постквантовую подпись ML-DSA-65?" "n" && mldsa="true"
            proto_vless_reality_configure "dual_sni" "$sni" "$mldsa" || return 1
            _autoxray_rebuild || return 1
            log_ok "VLESS REALITY (dual_sni local, ${sni}) включён."
            ;;
        2)
            local sni mldsa="false"
            sni="$(ui_prompt "Введите внешний чистый SNI (TLS 1.3 + h2 из вашей AS)")"
            [[ -z "$sni" ]] && { log_err "SNI не задан."; return 1; }
            proto_vless_reality_check_sni "$sni" || true
            ui_confirm "Продолжить с SNI '${sni}'?" "y" || return 0
            ui_confirm "Включить постквантовую подпись ML-DSA-65?" "n" && mldsa="true"
            proto_vless_reality_configure "dual_sni" "$sni" "$mldsa" || return 1
            _autoxray_rebuild || return 1
            log_ok "VLESS REALITY (dual_sni external, ${sni}) включён."
            ;;
        3)
            local mldsa="false"
            log_warn "В режиме self_steal VLESS RAW REALITY Vision заменяет VLESS RAW TLS Vision на ${domain}."
            ui_confirm "Продолжить в режиме self_steal?" "y" || return 0
            ui_confirm "Включить постквантовую подпись ML-DSA-65?" "n" && mldsa="true"
            proto_vless_reality_configure "self_steal" "$domain" "$mldsa" || return 1
            _autoxray_rebuild || return 1
            log_ok "VLESS REALITY (self_steal, ${domain}) включён."
            ;;
        4)
            proto_vless_reality_disable || return 1
            _autoxray_rebuild || return 1
            log_ok "VLESS REALITY отключён."
            ;;
    esac
}

_autoxray_cmd_protocols() {
    _autoxray_require_state || return 1
    local mode
    mode="$(state_get_raw '.mode')"
    if [[ "$mode" == "bridge-caddy" ]]; then
        log_info "В режиме bridge-caddy используется только HTTP/2 XHTTP reverse-proxy через Caddy."
        return 0
    fi

    while true; do
        local xhttp_on vision_on hy2_on enc_on frag_on cur_fp enc_label reality_on reality_label choice
        xhttp_on="$(state_get_raw 'if .protocols.vless_xhttp.enabled == false then "false" else "true" end')"
        vision_on="$(state_get_raw 'if .protocols.vless_vision.enabled == false then "false" else "true" end')"
        hy2_on="$(state_get_raw 'if .protocols.hysteria2.enabled == true then "true" else "false" end')"
        enc_on="$(state_get_raw 'if .protocols.vless_xhttp.enc_enabled == true then "true" else "false" end')"
        frag_on="$(state_get_raw 'if .protocols.vless_vision.fragment_profile == true then "true" else "false" end')"
        reality_on="$(state_get_raw 'if .protocols.vless_reality.enabled == true then "true" else "false" end')"
        cur_fp="$(state_get_raw '.fingerprint // "firefox"')"
        if [[ "$enc_on" == "true" ]]; then
            enc_label="ON (параллельный PQ-Enc XHTTP :3334)"
        else
            enc_label="OFF (параллельный PQ-Enc XHTTP :3334)"
        fi
        if [[ "$reality_on" == "true" ]]; then
            reality_label="ON ($(state_get_raw '.protocols.vless_reality.mode // "dual_sni"'), $(state_get_raw '.protocols.vless_reality.sni // ""'))"
        else
            reality_label="OFF"
        fi

        choice="$(ui_menu "Протоколы и транспорты" \
            "VLESS XHTTP TLS: ${xhttp_on}" \
            "VLESS RAW TLS Vision: ${vision_on}" \
            "Hysteria2 (UDP/BBR): ${hy2_on}" \
            "VLESS Encryption (mlkem768x25519plus): ${enc_label}" \
            "VLESS REALITY (+ ML-DSA-65): ${reality_label}" \
            "Клиентский профиль TLS Fragment: ${frag_on}" \
            "Сменить TLS Fingerprint (сейчас: ${cur_fp})")"

        case "$choice" in
            0) return 0 ;;
            1)
                _autoxray_toggle_bool_path '.protocols.vless_xhttp.enabled' >/dev/null && _autoxray_rebuild
                ;;
            2)
                _autoxray_toggle_bool_path '.protocols.vless_vision.enabled' >/dev/null && _autoxray_rebuild
                ;;
            3)
                if [[ "$mode" != "server" ]]; then
                    log_warn "Hysteria2 поддерживается только в режиме server."
                else
                    _autoxray_toggle_bool_path '.protocols.hysteria2.enabled' >/dev/null && _autoxray_rebuild
                fi
                ;;
            4)
                if [[ "$enc_on" == "true" ]]; then
                    log_info "Отключаем параллельный PQ-Enc XHTTP (:3334)..."
                    proto_vless_xhttp_toggle_encryption "off" && _autoxray_rebuild
                else
                    log_info "Включаем параллельный PQ-Enc XHTTP (:3334) — стандартные XHTTP-профили останутся рабочими!"
                    proto_vless_xhttp_toggle_encryption "on" && _autoxray_rebuild
                fi
                ;;
            5)
                if [[ "$mode" != "server" ]]; then
                    log_warn "VLESS REALITY поддерживается только в режиме server."
                else
                    _autoxray_reality_menu
                fi
                ;;
            6)
                _autoxray_toggle_bool_path '.protocols.vless_vision.fragment_profile' >/dev/null && _autoxray_rebuild
                ;;
            7)
                local new_fp
                new_fp="$(ui_select_fingerprint "$cur_fp")"
                state_set '.fingerprint = $fp' --arg fp "$new_fp" && _autoxray_rebuild
                ;;
        esac
        ui_pause
    done
}

_autoxray_users_list() {
    local count i name sub_path uuid_prefix
    count="$(state_user_count)"
    echo -e "\n${BOLD}Пользователи (${count}):${NC}"
    printf "  %-4s %-18s %-24s %s\n" "IDX" "ИМЯ" "SUB_PATH" "UUID"
    for ((i = 0; i < count; i++)); do
        name="$(state_user_get "$i" "name")"
        sub_path="$(state_user_get "$i" "sub_path")"
        uuid_prefix="$(state_user_get "$i" "uuid" | cut -c1-13)..."
        printf "  %-4s %-18s %-24s %s\n" "$i" "$name" "$sub_path" "$uuid_prefix"
    done
}

_autoxray_cmd_users() {
    _autoxray_require_state || return 1
    local action="${1:-}"
    local arg="${2:-}"

    case "$action" in
        list)
            _autoxray_users_list
            ;;
        add)
            if [[ -z "$arg" ]]; then
                log_err "Укажите имя пользователя: autoxray users add <name>"
                return 1
            fi
            state_user_add "$arg" || return 1
            _autoxray_rebuild || return 1
            log_ok "Пользователь '${arg}' добавлен и конфиги пересобраны."
            ;;
        remove|rm|del)
            if [[ -z "$arg" ]]; then
                log_err "Укажите имя пользователя: autoxray users remove <name>"
                return 1
            fi
            state_user_remove "$arg" || return 1
            _autoxray_rebuild || return 1
            log_ok "Пользователь '${arg}' удалён и конфиги пересобраны."
            ;;
        "")
            while true; do
                _autoxray_users_list
                local choice
                choice="$(ui_menu "Управление пользователями" \
                    "Добавить пользователя" \
                    "Удалить пользователя" \
                    "Показать ссылки пользователя")"
                case "$choice" in
                    0) return 0 ;;
                    1)
                        local uname
                        uname="$(ui_prompt "Имя нового пользователя")"
                        [[ -n "$uname" ]] && state_user_add "$uname" && _autoxray_rebuild
                        ;;
                    2)
                        local dname
                        dname="$(ui_prompt "Имя пользователя для удаления")"
                        if [[ -n "$dname" ]] && ui_confirm "Удалить пользователя '${dname}'?" "n"; then
                            state_user_remove "$dname" && _autoxray_rebuild
                        fi
                        ;;
                    3)
                        local ref idx
                        ref="$(ui_prompt "Имя или индекс пользователя" "0")"
                        if idx="$(_autoxray_resolve_user_idx "$ref")"; then
                            sub_print_user_links "$idx"
                        fi
                        ;;
                esac
                ui_pause
            done
            ;;
        *)
            log_err "Неизвестная подкоманда users: ${action} (доступно: list|add|remove)"
            return 1
            ;;
    esac
}

_autoxray_cmd_routing() {
    _autoxray_require_state || return 1
    local preset="${1:-}"
    local cur
    cur="$(state_get_raw '.routing_preset // "ru"')"

    if [[ -z "$preset" ]]; then
        local choice
        choice="$(ui_menu "Маршрутизация клиента (сейчас: ${cur})" \
            "ru — RU/приватные/реклама раздельно (по умолчанию)" \
            "global — весь внешний трафик через прокси")"
        case "$choice" in
            0) return 0 ;;
            1) preset="ru" ;;
            2) preset="global" ;;
        esac
    fi

    case "$preset" in
        ru|global)
            state_set '.routing_preset = $r' --arg r "$preset" || return 1
            _autoxray_rebuild || return 1
            log_ok "Пресет маршрутизации переключён на '${preset}'."
            ;;
        *)
            log_err "Неизвестный пресет: ${preset} (доступно: ru|global)"
            return 1
            ;;
    esac
}

_autoxray_bridge_list() {
    local count i node name addr port ntype
    count="$(state_bridge_count)"
    echo -e "\n${BOLD}EU-узлы моста (${count}):${NC}"
    if ((count == 0)); then
        echo -e "  ${DIM}(список пуст)${NC}"
        return 0
    fi
    for ((i = 0; i < count; i++)); do
        node="$(state_get ".bridge_nodes[${i}]")"
        name="$(printf '%s' "$node" | jq -r '.name // "node"')"
        addr="$(printf '%s' "$node" | jq -r '.address // ""')"
        port="$(printf '%s' "$node" | jq -r '.port // 443')"
        ntype="$(printf '%s' "$node" | jq -r '.type // ""')"
        printf "  [%d] %s  (%s:%s, %s)\n" "$i" "$name" "$addr" "$port" "$ntype"
    done
}

_autoxray_bridge_add_uri() {
    local uri="$1"
    local node_json
    node_json="$(parse_vless_uri "$uri")" || { log_err "Некорректная ссылка vless://"; return 1; }
    state_bridge_add_node "$node_json" || return 1
    _autoxray_rebuild || return 1
    log_ok "EU-узел добавлен и мост пересобран."
}

_autoxray_bridge_remove_idx() {
    local idx="$1"
    local count
    count="$(state_bridge_count)"
    if [[ ! "$idx" =~ ^[0-9]+$ ]] || ((idx < 0 || idx >= count)); then
        log_err "Неверный индекс узла: ${idx} (доступно: 0..$((count - 1)))"
        return 1
    fi
    if ((count <= 1)); then
        log_err "Нельзя удалить единственный EU-узел моста."
        return 1
    fi
    state_set 'del(.bridge_nodes[$i])' --argjson i "$idx" || return 1
    _autoxray_rebuild || return 1
    log_ok "EU-узел #${idx} удалён и мост пересобран."
}

_autoxray_cmd_bridge() {
    _autoxray_require_state || return 1
    local mode
    mode="$(state_get_raw '.mode')"
    if [[ "$mode" == "server" ]]; then
        log_info "Текущий режим — 'server'. Управление EU-узлами доступно в режимах 'bridge-xray' и 'bridge-caddy'."
        log_info "Для развёртывания моста используйте: install.sh --mode bridge-xray|bridge-caddy --domain <ru-domain>"
        return 0
    fi

    local action="${1:-}"
    local arg="${2:-}"
    case "$action" in
        list)
            _autoxray_bridge_list
            ;;
        add)
            if [[ -z "$arg" ]]; then
                log_err "Укажите vless:// ссылку: autoxray bridge add \"vless://...\""
                return 1
            fi
            _autoxray_bridge_add_uri "$arg"
            ;;
        remove|rm|del)
            if [[ -z "$arg" ]]; then
                log_err "Укажите индекс узла: autoxray bridge remove <idx>"
                return 1
            fi
            _autoxray_bridge_remove_idx "$arg"
            ;;
        "")
            while true; do
                _autoxray_bridge_list
                local choice
                choice="$(ui_menu "Мост RU → EU (${mode})" \
                    "Добавить EU-узел (vless://)" \
                    "Удалить EU-узел по индексу")"
                case "$choice" in
                    0) return 0 ;;
                    1)
                        local uri
                        IFS= read -rsp "$(echo -e "${YEL}Вставьте vless:// ссылку (ввод скрыт): ${NC}")" uri </dev/tty
                        echo ""
                        [[ -n "$uri" ]] && _autoxray_bridge_add_uri "$uri"
                        ;;
                    2)
                        local ridx
                        ridx="$(ui_prompt "Индекс узла для удаления")"
                        if [[ -n "$ridx" ]] && ui_confirm "Удалить узел #${ridx}?" "n"; then
                            _autoxray_bridge_remove_idx "$ridx"
                        fi
                        ;;
                esac
                ui_pause
            done
            ;;
        *)
            log_err "Неизвестная подкоманда bridge: ${action} (доступно: list|add|remove)"
            return 1
            ;;
    esac
}

_autoxray_cmd_backup() {
    _autoxray_require_state || return 1
    ensure_dir "$AUTOXRAY_BACKUP_DIR" 700 root:root || return 1
    local out_path="${1:-${AUTOXRAY_BACKUP_DIR}/autoxray-backup-$(date +%Y%m%d-%H%M%S).tar.gz}"
    local stage_dir
    stage_dir="$(mktemp -d)"
    trap 'rm -rf "$stage_dir"; trap - RETURN' RETURN

    cp -a "$AUTOXRAY_STATE_FILE" "${stage_dir}/state.json" || return 1
    if [[ -d "$AUTOXRAY_CERT_DIR" ]]; then
        cp -a "$AUTOXRAY_CERT_DIR" "${stage_dir}/cert" || true
    fi
    tar -czf "$out_path" -C "$stage_dir" . || return 1
    chmod 600 "$out_path"
    log_ok "Резервная копия создана: ${out_path}"
}

_autoxray_cmd_restore() {
    local archive="${1:-}"
    if [[ -z "$archive" || ! -f "$archive" ]]; then
        log_err "Укажите существующий архив: autoxray restore <archive.tar.gz>"
        return 1
    fi
    local stage_dir
    stage_dir="$(mktemp -d)"
    trap 'rm -rf "$stage_dir"; trap - RETURN' RETURN

    tar -xzf "$archive" -C "$stage_dir" || { log_err "Не удалось распаковать архив."; return 1; }
    if [[ ! -f "${stage_dir}/state.json" ]]; then
        log_err "В архиве отсутствует state.json."
        return 1
    fi
    if ! validate_json_file "${stage_dir}/state.json"; then
        log_err "state.json в архиве повреждён."
        return 1
    fi

    ensure_dir "$AUTOXRAY_ETC" 700 root:root || return 1
    local tmp_state="${AUTOXRAY_ETC}/state.json.restore.$$"
    cp -a "${stage_dir}/state.json" "$tmp_state"
    atomic_write "$AUTOXRAY_STATE_FILE" "$tmp_state" 600 root:root || return 1

    if [[ -d "${stage_dir}/cert" ]]; then
        tls_setup_cert_group || true
        cp -a "${stage_dir}/cert/." "${AUTOXRAY_CERT_DIR}/" || true
        [[ -f "${AUTOXRAY_CERT_DIR}/privkey.pem" ]] && chmod 640 "${AUTOXRAY_CERT_DIR}/privkey.pem" && chown "root:${AUTOXRAY_CERT_GROUP}" "${AUTOXRAY_CERT_DIR}/privkey.pem"
        [[ -f "${AUTOXRAY_CERT_DIR}/fullchain.pem" ]] && chmod 644 "${AUTOXRAY_CERT_DIR}/fullchain.pem" && chown "root:${AUTOXRAY_CERT_GROUP}" "${AUTOXRAY_CERT_DIR}/fullchain.pem"
        if [[ -d "${AUTOXRAY_CERT_DIR}/reality" ]]; then
            chown "root:${AUTOXRAY_CERT_GROUP}" "${AUTOXRAY_CERT_DIR}/reality"
            chmod 750 "${AUTOXRAY_CERT_DIR}/reality"
            [[ -f "${AUTOXRAY_CERT_DIR}/reality/privkey.pem" ]] && chmod 640 "${AUTOXRAY_CERT_DIR}/reality/privkey.pem" && chown "root:${AUTOXRAY_CERT_GROUP}" "${AUTOXRAY_CERT_DIR}/reality/privkey.pem"
            [[ -f "${AUTOXRAY_CERT_DIR}/reality/fullchain.pem" ]] && chmod 644 "${AUTOXRAY_CERT_DIR}/reality/fullchain.pem" && chown "root:${AUTOXRAY_CERT_GROUP}" "${AUTOXRAY_CERT_DIR}/reality/fullchain.pem"
        fi
    fi

    _autoxray_rebuild || return 1
    log_ok "Конфигурация восстановлена из ${archive}."
}

_autoxray_cmd_update() {
    local target="${1:-}"
    if [[ -z "$target" ]]; then
        local choice
        choice="$(ui_menu "Обновление" \
            "Обновить Xray-core (latest)" \
            "Обновить скрипты AutoXray с GitHub")"
        case "$choice" in
            0) return 0 ;;
            1) target="xray" ;;
            2) target="script" ;;
        esac
    fi

    case "$target" in
        xray)
            xray_install "latest" || return 1
            if state_exists; then
                local new_ver
                new_ver="$(xray_get_version 2>/dev/null | awk '{print $2}' || echo 'latest')"
                state_set '.xray_version = $v' --arg v "$new_ver" || true
                _autoxray_rebuild || return 1
            fi
            log_ok "Xray-core обновлён."
            ;;
        script)
            local tmp_dir tar_url extracted
            tmp_dir="$(mktemp -d)"
            trap 'rm -rf "$tmp_dir"; trap - RETURN' RETURN
            tar_url="${AUTOXRAY_REPO_URL:-https://github.com/0renn-png/autoxray-moretransport-/archive/refs/heads/main.tar.gz}"
            log_info "Скачивание обновления AutoXray с GitHub..."
            if ! curl -fsSL "$tar_url" -o "${tmp_dir}/autoxray.tar.gz"; then
                log_err "Не удалось скачать архив с GitHub (${tar_url}). Проверьте доступность сети."
                return 1
            fi
            tar -xzf "${tmp_dir}/autoxray.tar.gz" -C "$tmp_dir" || { log_err "Ошибка распаковки архива."; return 1; }
            extracted="$(find "$tmp_dir" -maxdepth 3 -name 'install.sh' -printf '%h\n' -quit)"
            if [[ -z "$extracted" || ! -f "${extracted}/lib/common.sh" ]]; then
                log_err "В архиве не найдена структура AutoXray v2."
                return 1
            fi
            local item
            for item in lib protocols modes addons templates autoxray.sh install.sh autoXRAY2.sh bridgeTLSxhttp.sh caddyBridge.sh; do
                if [[ -e "${extracted}/${item}" ]]; then
                    rm -rf "${AUTOXRAY_DIR}/${item}"
                    cp -a "${extracted}/${item}" "${AUTOXRAY_DIR}/${item}"
                fi
            done
            chmod +x "${AUTOXRAY_DIR}/autoxray.sh" "${AUTOXRAY_DIR}/install.sh"
            ln -sf "${AUTOXRAY_DIR}/autoxray.sh" /usr/local/bin/autoxray
            log_ok "Скрипты AutoXray обновлены в ${AUTOXRAY_DIR}."
            ;;
        *)
            log_err "Неизвестная цель обновления: ${target} (доступно: xray|script)"
            return 1
            ;;
    esac
}

_autoxray_cmd_uninstall() {
    local domain="" mode=""
    if state_exists; then
        domain="$(state_get_raw '.domain' 2>/dev/null || true)"
        mode="$(state_get_raw '.mode' 2>/dev/null || true)"
    fi

    echo -e "${RED}${BOLD}ВНИМАНИЕ: удаление AutoXray остановит сервисы и удалит файлы установки.${NC}"
    ui_confirm "Продолжить удаление AutoXray?" "n" || { log_info "Удаление отменено."; return 0; }

    local svc
    for svc in xray nginx caddy; do
        if [[ "$mode" == "bridge-caddy" && "$svc" != "caddy" ]]; then
            continue
        fi
        if systemctl is-active --quiet "$svc" 2>/dev/null; then
            systemctl stop "$svc" 2>/dev/null || true
            systemctl disable "$svc" 2>/dev/null || true
        fi
    done

    if [[ -n "$domain" && -d "/var/www/${domain}" ]]; then
        if ui_confirm "Удалить веб-директорию /var/www/${domain}?" "n"; then
            rm -rf "/var/www/${domain}"
        fi
    fi

    rm -f /usr/local/bin/autoxray
    rm -rf "$AUTOXRAY_ETC"
    if [[ "$AUTOXRAY_DIR" == "/opt/autoxray" ]]; then
        rm -rf "$AUTOXRAY_DIR"
    fi
    log_ok "AutoXray удалён. Резервные копии сохранены в ${AUTOXRAY_BACKUP_DIR}."
}

_autoxray_cmd_maintenance() {
    while true; do
        local choice
        choice="$(ui_menu "Обслуживание" \
            "Пересобрать конфиги и подписки (rebuild)" \
            "Обновить сайт-маскировку (rotate decoy)" \
            "Создать резервную копию (backup)" \
            "Восстановить из резервной копии (restore)" \
            "Обновить Xray-core" \
            "Обновить скрипты AutoXray" \
            "Удалить AutoXray (uninstall)")"
        case "$choice" in
            0) return 0 ;;
            1) _autoxray_rebuild ;;
            2) _autoxray_rebuild --rotate-decoy ;;
            3) _autoxray_cmd_backup ;;
            4)
                local arch
                arch="$(ui_prompt "Путь к архиву резервной копии")"
                [[ -n "$arch" ]] && _autoxray_cmd_restore "$arch"
                ;;
            5) _autoxray_cmd_update xray ;;
            6) _autoxray_cmd_update script ;;
            7) _autoxray_cmd_uninstall; return 0 ;;
        esac
        ui_pause
    done
}

_autoxray_addons_warp() {
    if ! declare -F warp_status >/dev/null 2>&1; then
        log_err "Модуль addons/warp.sh не найден."
        return 1
    fi
    while true; do
        echo ""
        warp_status || true
        local choice
        choice="$(ui_menu "Cloudflare WARP (на EU VPS)" \
            "Установить / включить WARP (нативный Xray WireGuard)" \
            "Установить / включить WARP (warp-cli, SOCKS5 :40000)" \
            "Настроить домены WARP (ai / streaming / ai+streaming / custom)" \
            "Отключить WARP" \
            "Показать статус")"
        case "$choice" in
            0) return 0 ;;
            1) warp_install_wireguard ;;
            2) warp_install_cli ;;
            3)
                local preset
                preset="$(ui_prompt "Пресет (ai | streaming | ai+streaming) или список доменов через запятую" "ai")"
                [[ -n "$preset" ]] && warp_set_domains "$preset"
                ;;
            4) warp_disable ;;
            5) warp_status ;;
        esac
        ui_pause
    done
}

_autoxray_addons_telemt() {
    if ! declare -F telemt_status >/dev/null 2>&1; then
        log_err "Модуль addons/telemt_webproxy.sh не найден."
        return 1
    fi
    while true; do
        echo ""
        telemt_status || true
        local choice
        choice="$(ui_menu "Telegram Web Proxy (TeleMT + tproxy)" \
            "Установить TeleMT + tproxy (откроет socks5:10443)" \
            "Обновить TeleMT + tproxy" \
            "Показать ссылку tg://" \
            "Удалить TeleMT + tproxy (закроет socks5:10443)" \
            "Показать статус")"
        case "$choice" in
            0) return 0 ;;
            1) telemt_install ;;
            2) telemt_update ;;
            3) telemt_get_link || log_warn "TeleMT не включён." ;;
            4)
                if ui_confirm "Удалить TeleMT + tproxy и закрыть socks5:10443?" "n"; then
                    telemt_uninstall
                fi
                ;;
            5) telemt_status ;;
        esac
        ui_pause
    done
}

_autoxray_addons_geodata() {
    if ! declare -F geodata_status >/dev/null 2>&1; then
        log_err "Модуль addons/geodata.sh не найден."
        return 1
    fi
    while true; do
        echo ""
        geodata_status || true
        local choice
        choice="$(ui_menu "Автообновление GeoData (geoip.dat / geosite.dat)" \
            "Обновить сейчас (loyalsoldier)" \
            "Обновить сейчас (runetfreedom)" \
            "Включить еженедельный таймер (loyalsoldier)" \
            "Включить еженедельный таймер (runetfreedom)" \
            "Отключить еженедельный таймер" \
            "Показать статус")"
        case "$choice" in
            0) return 0 ;;
            1) geodata_update_now "loyalsoldier" ;;
            2) geodata_update_now "runetfreedom" ;;
            3) geodata_enable_timer "loyalsoldier" ;;
            4) geodata_enable_timer "runetfreedom" ;;
            5) geodata_disable_timer ;;
            6) geodata_status ;;
        esac
        ui_pause
    done
}

_autoxray_addons_firewall() {
    if ! declare -F system_setup_firewall >/dev/null 2>&1; then
        log_err "Функции firewall не найдены в lib/system.sh."
        return 1
    fi
    while true; do
        echo ""
        system_firewall_status || true
        local choice
        choice="$(ui_menu "Фаервол (UFW / nftables)" \
            "Настроить фаервол (автоопределение SSH + 80/tcp, 443/tcp, 443/udp)" \
            "Показать статус фаервола")"
        case "$choice" in
            0) return 0 ;;
            1)
                local ssh_ports=()
                local p
                if declare -F system_detect_ssh_port >/dev/null 2>&1; then
                    while IFS= read -r p; do
                        [[ -n "$p" ]] && ssh_ports+=("$p")
                    done < <(system_detect_ssh_port 2>/dev/null || true)
                fi
                if ((${#ssh_ports[@]} > 0)); then
                    log_warn "Обнаруженные SSH-порты (будут разрешены): ${ssh_ports[*]}"
                fi
                system_setup_firewall "false" "${ssh_ports[@]}"
                ;;
            2) system_firewall_status ;;
        esac
        ui_pause
    done
}

_autoxray_cmd_addons() {
    _autoxray_require_state || return 1
    local sub="${1:-}"
    case "$sub" in
        warp)     _autoxray_addons_warp ;;
        telemt)   _autoxray_addons_telemt ;;
        geodata)  _autoxray_addons_geodata ;;
        firewall) _autoxray_addons_firewall ;;
        "")
            while true; do
                local choice
                choice="$(ui_menu "Аддоны и защита" \
                    "Cloudflare WARP (WireGuard / warp-cli)" \
                    "Telegram Web Proxy (TeleMT + tproxy)" \
                    "Автообновление GeoData (systemd timer)" \
                    "Фаервол (UFW / nftables)")"
                case "$choice" in
                    0) return 0 ;;
                    1) _autoxray_addons_warp ;;
                    2) _autoxray_addons_telemt ;;
                    3) _autoxray_addons_geodata ;;
                    4) _autoxray_addons_firewall ;;
                esac
            done
            ;;
        *)
            log_err "Неизвестный аддон: ${sub} (доступно: warp|telemt|geodata|firewall)"
            return 1
            ;;
    esac
}

_autoxray_main_menu() {
    while true; do
        ui_dashboard
        local choice
        choice="$(ui_menu "Главное меню" \
            "Ссылки и QR-коды" \
            "Протоколы и транспорты" \
            "Пользователи" \
            "Маршрутизация" \
            "Мост RU → EU" \
            "Диагностика (diag)" \
            "Обслуживание" \
            "Аддоны и защита (WARP / TeleMT / Geodata / Firewall)")"
        case "$choice" in
            0) exit 0 ;;
            1)
                _autoxray_cmd_links 0
                if command -v qrencode >/dev/null 2>&1; then
                    local qr_choice
                    qr_choice="$(ui_menu "Показать QR-код?" \
                        "Base64 подписка (.txt) — универсальная" \
                        "Отдельные конфиги (vless:// / hy2://)" \
                        "JSON подписка (.json) — только для Happ" \
                        "Web UI (.html) — открыть в браузере")"
                    case "$qr_choice" in
                        1) _autoxray_cmd_qr 0 txt ;;
                        2) _autoxray_cmd_qr 0 configs ;;
                        3) _autoxray_cmd_qr 0 json ;;
                        4) _autoxray_cmd_qr 0 html ;;
                    esac
                fi
                ui_pause
                ;;
            2) _autoxray_cmd_protocols ;;
            3) _autoxray_cmd_users ;;
            4) _autoxray_cmd_routing; ui_pause ;;
            5) _autoxray_cmd_bridge; ui_pause ;;
            6) _autoxray_cmd_diag; ui_pause ;;
            7) _autoxray_cmd_maintenance ;;
            8) _autoxray_cmd_addons ;;
        esac
    done
}

# Command dispatch
CMD="${1:-}"
shift 1 2>/dev/null || true

case "$CMD" in
    "")         _autoxray_main_menu ;;
    status)     ui_dashboard ;;
    links)      _autoxray_cmd_links "$@" ;;
    qr)         _autoxray_cmd_qr "$@" ;;
    diag)       _autoxray_cmd_diag ;;
    protocols)  _autoxray_cmd_protocols ;;
    users)      _autoxray_cmd_users "$@" ;;
    routing)    _autoxray_cmd_routing "$@" ;;
    bridge)     _autoxray_cmd_bridge "$@" ;;
    addons)     _autoxray_cmd_addons "$@" ;;
    rebuild)    _autoxray_rebuild "$@" ;;
    backup)     _autoxray_cmd_backup "$@" ;;
    restore)    _autoxray_cmd_restore "$@" ;;
    update)     _autoxray_cmd_update "$@" ;;
    uninstall)  _autoxray_cmd_uninstall ;;
    *)
        echo -e "${RED}Неизвестная команда: ${CMD}${NC}" >&2
        _autoxray_print_help >&2
        exit 1
        ;;
esac
