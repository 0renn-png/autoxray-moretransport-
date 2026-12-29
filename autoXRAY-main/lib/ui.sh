#!/bin/bash
# Pure Bash CLI/TUI helpers for AutoXray v2 (zero external TUI dependencies).

[[ -n "${_AUTOXRAY_UI_LOADED:-}" ]] && return 0
_AUTOXRAY_UI_LOADED=1

: "${GRN:=\033[1;32m}"
: "${RED:=\033[1;31m}"
: "${YEL:=\033[1;33m}"
: "${CYAN:=\033[1;36m}"
: "${BLUE:=\033[1;34m}"
: "${MAG:=\033[1;35m}"
: "${BOLD:=\033[1m}"
: "${DIM:=\033[2m}"
: "${NC:=\033[0m}"

_ui_line() {
    local ch="${1:-─}"
    local width="${2:-62}"
    local out=""
    local i
    for ((i = 0; i < width; i++)); do
        out+="$ch"
    done
    printf '%s' "$out"
}

ui_logo() {
    local ver="${AUTOXRAY_VERSION:-2.0.0}"
    local bar
    bar="$(_ui_line '─' 62)"
    echo ""
    echo -e "${CYAN}╭${bar}${NC}"
    echo -e "${CYAN}│${NC}  ${BOLD}${BLUE}   ▄▀█ █ █ ▀█▀ █▀█ ▀▄▀ █▀█ ▄▀█ █▄█${NC}"
    echo -e "${CYAN}│${NC}  ${BOLD}${CYAN}   █▀█ █▄█  █  █▄█ █ █ █▀▄ █▀█  █ ${NC}   ${MAG}${BOLD}v${ver}${NC}"
    echo -e "${CYAN}│${NC}  ${DIM}   XHTTP · Vision · Hysteria2 · REALITY · PQ-Enc${NC}"
    echo -e "${CYAN}╰${bar}${NC}"
}

ui_banner() {
    local subtitle="${1:-Модульная платформа VPN / прокси}"
    local ver="${AUTOXRAY_VERSION:-2.0.0}"
    local bar
    bar="$(_ui_line '─' 62)"
    echo ""
    echo -e "${CYAN}╭${bar}${NC}"
    echo -e "${CYAN}│${NC}  ${BOLD}AutoXray v${ver}${NC}  ${DIM}│${NC}  ${subtitle}"
    echo -e "${CYAN}╰${bar}${NC}"
}

ui_kv_card() {
    local title="$1"
    shift
    local bar entry k v
    bar="$(_ui_line '─' 62)"
    echo ""
    echo -e "${CYAN}╭${bar}${NC}"
    echo -e "${CYAN}│${NC}  ${BOLD}${title}${NC}"
    echo -e "${CYAN}├${bar}${NC}"
    for entry in "$@"; do
        k="${entry%%|*}"
        v="${entry#*|}"
        printf "${CYAN}│${NC}  ${DIM}%-16s${NC} %b\n" "${k}:" "${v}"
    done
    echo -e "${CYAN}╰${bar}${NC}"
}

ui_qr_print() {
    local data="${1:-}"
    if [[ -z "$data" ]]; then
        return 1
    fi
    if ! command -v qrencode >/dev/null 2>&1; then
        log_warn "Утилита qrencode не установлена — QR-код пропущен."
        return 1
    fi
    echo ""
    if ! qrencode -t ANSI256UTF8 -m 2 "$data" 2>/dev/null; then
        qrencode -t ANSIUTF8 -m 2 "$data"
    fi
    echo ""
}

_ui_svc_badge() {
    local svc="$1"
    if ! command -v systemctl >/dev/null 2>&1; then
        echo -e "${DIM}n/a${NC}"
        return 0
    fi
    if systemctl is-active --quiet "$svc" 2>/dev/null; then
        echo -e "${GRN}● active${NC}"
    elif systemctl list-unit-files --type=service 2>/dev/null | grep -q "^${svc}\.service"; then
        echo -e "${RED}○ inactive${NC}"
    else
        echo -e "${DIM}— нет${NC}"
    fi
}

ui_dashboard() {
    local ver="${AUTOXRAY_VERSION:-2.0.0}"
    local bar
    bar="$(_ui_line '─' 62)"

    echo ""
    echo -e "${CYAN}╭${bar}${NC}"
    echo -e "${CYAN}│${NC}  ${BOLD}AutoXray v${ver}${NC}  ${DIM}— Панель управления${NC}"
    echo -e "${CYAN}├${bar}${NC}"

    if declare -F state_exists >/dev/null 2>&1 && state_exists; then
        local domain mode routing users_cnt xray_ver days_left cert_str
        local ram_line swap_line proto_list svc_line

        domain="$(state_get_raw '.domain' 2>/dev/null || echo '—')"
        mode="$(state_get_raw '.mode' 2>/dev/null || echo '—')"
        routing="$(state_get_raw '.routing_preset' 2>/dev/null || echo 'ru')"
        users_cnt="$(state_user_count 2>/dev/null || echo '0')"

        if [[ "$mode" == "bridge-caddy" ]]; then
            local caddy_ver="—"
            if command -v caddy >/dev/null 2>&1; then
                caddy_ver="$(caddy version 2>/dev/null | awk '{print $1}')"
            fi
            svc_line="caddy: $(_ui_svc_badge caddy)  ${DIM}(${caddy_ver})${NC}"
            cert_str="${CYAN}управляется Caddy${NC}"
            local node_cnt
            node_cnt="$(state_bridge_count 2>/dev/null || echo '0')"
            proto_list="XHTTP reverse-proxy (узлов EU: ${node_cnt})"
        else
            if declare -F xray_get_version >/dev/null 2>&1; then
                xray_ver="$(xray_get_version 2>/dev/null | awk '{print $1, $2}' || echo '—')"
            else
                xray_ver="$(state_get_raw '.xray_version' 2>/dev/null || echo '—')"
            fi
            [[ -z "$xray_ver" ]] && xray_ver="—"
            svc_line="xray: $(_ui_svc_badge xray)  ${DIM}|${NC}  nginx: $(_ui_svc_badge nginx)"

            if declare -F tls_cert_days_left >/dev/null 2>&1; then
                days_left="$(tls_cert_days_left 2>/dev/null || echo '-1')"
            else
                days_left="-1"
            fi
            if [[ "$days_left" =~ ^[0-9]+$ ]]; then
                if ((days_left > 30)); then
                    cert_str="${GRN}${days_left} дн.${NC}"
                elif ((days_left >= 7)); then
                    cert_str="${YEL}${days_left} дн.${NC}"
                else
                    cert_str="${RED}${days_left} дн. (нужно продлить!)${NC}"
                fi
            else
                cert_str="${RED}не найден${NC}"
            fi

            if [[ "$mode" == "bridge-xray" ]]; then
                local node_cnt
                node_cnt="$(state_bridge_count 2>/dev/null || echo '0')"
                proto_list="XHTTP + Vision мост (узлов EU: ${node_cnt})"
            else
                local protos=()
                [[ "$(state_get_raw '.protocols.vless_xhttp.enabled' 2>/dev/null)" == "true" ]] && protos+=("XHTTP")
                [[ "$(state_get_raw '.protocols.vless_vision.enabled' 2>/dev/null)" == "true" ]] && protos+=("Vision")
                [[ "$(state_get_raw '.protocols.hysteria2.enabled' 2>/dev/null)" == "true" ]] && protos+=("Hysteria2")
                [[ "$(state_get_raw '.protocols.vless_reality.enabled' 2>/dev/null)" == "true" ]] && protos+=("REALITY")
                if ((${#protos[@]} > 0)); then
                    local IFS=", "
                    proto_list="${protos[*]}"
                else
                    proto_list="нет активных"
                fi
            fi
        fi

        if command -v free >/dev/null 2>&1; then
            ram_line="$(free -m | awk '/^Mem:/ {printf "%d/%d MB", $3, $2}')"
            swap_line="$(free -m | awk '/^Swap:/ {printf "%d/%d MB", $3, $2}')"
        else
            ram_line="n/a"
            swap_line="n/a"
        fi

        local geo_tag
        geo_tag="$(state_get_server_tag 2>/dev/null || echo '🌐')"
        echo -e "${CYAN}│${NC}  Домен:        ${BOLD}${domain}${NC}   ${DIM}[режим: ${mode}]${NC}   ${BOLD}${geo_tag}${NC}"
        echo -e "${CYAN}│${NC}  Службы:       ${svc_line}"
        echo -e "${CYAN}│${NC}  TLS-серт.:    ${cert_str}   ${DIM}|${NC}   Xray: ${CYAN}${xray_ver:-n/a}${NC}"
        echo -e "${CYAN}│${NC}  RAM / Swap:   ${ram_line}  /  ${swap_line}"
        echo -e "${CYAN}│${NC}  Пользователи: ${BOLD}${users_cnt}${NC}   ${DIM}|${NC}   Роутинг: ${BOLD}${routing}${NC}"
        echo -e "${CYAN}│${NC}  Протоколы:    ${GRN}${proto_list}${NC}"

        if [[ "$mode" != "bridge-caddy" ]]; then
            local pq_enc_str reality_str
            if [[ "$(state_get_raw 'if .protocols.vless_xhttp.enc_enabled == true then "true" else "false" end' 2>/dev/null)" == "true" ]]; then
                pq_enc_str="${GRN}ON${NC}"
            else
                pq_enc_str="${DIM}OFF${NC}"
            fi

            if [[ "$(state_get_raw 'if .protocols.vless_reality.enabled == true then "true" else "false" end' 2>/dev/null)" == "true" ]]; then
                local r_mode r_sni r_mldsa r_extra=""
                r_mode="$(state_get_raw '.protocols.vless_reality.mode // "dual_sni"' 2>/dev/null)"
                r_sni="$(state_get_raw '.protocols.vless_reality.sni // ""' 2>/dev/null)"
                r_mldsa="$(state_get_raw '.protocols.vless_reality.mldsa65_verify // ""' 2>/dev/null)"
                [[ -n "$r_mldsa" ]] && r_extra=", ML-DSA-65"
                reality_str="${GRN}ON${NC} ${DIM}(${r_mode}, ${r_sni}${r_extra})${NC}"
            else
                reality_str="${DIM}OFF${NC}"
            fi
            echo -e "${CYAN}│${NC}  PQ-Enc:       ${pq_enc_str}   ${DIM}|${NC}   REALITY: ${reality_str}"
        fi

        local warp_str telemt_str geo_str fw_str
        if [[ "$(state_get_raw 'if .addons.warp.enabled == true then "true" else "false" end' 2>/dev/null)" == "true" ]]; then
            local w_type
            w_type="$(state_get_raw '.addons.warp.type // "wireguard"' 2>/dev/null)"
            if [[ "$w_type" == "cli" ]]; then
                warp_str="${GRN}CLI${NC}"
            else
                warp_str="${GRN}WG${NC}"
            fi
        else
            warp_str="${DIM}OFF${NC}"
        fi

        if [[ "$(state_get_raw 'if .addons.telemt.enabled == true then "true" else "false" end' 2>/dev/null)" == "true" ]]; then
            telemt_str="${GRN}ON${NC}"
        else
            telemt_str="${DIM}OFF${NC}"
        fi

        if command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet autoxray-geodata.timer 2>/dev/null; then
            geo_str="${GRN}timer on${NC}"
        elif [[ "$(state_get_raw 'if .addons.geodata_auto_update.enabled == true then "true" else "false" end' 2>/dev/null)" == "true" ]]; then
            geo_str="${YEL}timer off${NC}"
        else
            geo_str="${DIM}timer off${NC}"
        fi

        if declare -F system_firewall_status >/dev/null 2>&1; then
            fw_str="$(system_firewall_status 2>/dev/null || echo 'n/a')"
            fw_str="${fw_str%%$'\n'*}"
        else
            fw_str="n/a"
        fi
        echo -e "${CYAN}│${NC}  Аддоны:       WARP: ${warp_str}  ${DIM}|${NC}  TeleMT: ${telemt_str}  ${DIM}|${NC}  Geodata: ${geo_str}  ${DIM}|${NC}  FW: ${fw_str}"
    else
        echo -e "${CYAN}│${NC}  ${YEL}Конфигурация /etc/autoxray/state.json ещё не создана.${NC}"
        echo -e "${CYAN}│${NC}  Запустите установку через ${BOLD}install.sh${NC}."
    fi

    echo -e "${CYAN}╰${bar}${NC}"
}

ui_menu() {
    local title="$1"
    shift
    local options=("$@")
    local count="${#options[@]}"
    local i choice bar

    if ((count == 0)); then
        return 1
    fi

    bar="$(_ui_line '─' 58)"
    echo "" >&2
    echo -e "${CYAN}╭${bar}${NC}" >&2
    echo -e "${CYAN}│${NC}  ${BOLD}${title}${NC}" >&2
    echo -e "${CYAN}├${bar}${NC}" >&2
    for ((i = 0; i < count; i++)); do
        printf "${CYAN}│${NC}  ${GRN}%d)${NC} %s\n" "$((i + 1))" "${options[$i]}" >&2
    done
    echo -e "${CYAN}│${NC}  ${DIM}0) Выход / Назад${NC}" >&2
    echo -e "${CYAN}╰${bar}${NC}" >&2

    while true; do
        read -rp "$(echo -e "  ${YEL}›${NC} ${BOLD}Выберите пункт [0-${count}]:${NC} ")" choice </dev/tty
        if [[ "$choice" =~ ^[0-9]+$ ]] && ((choice >= 0 && choice <= count)); then
            printf '%s\n' "$choice"
            return 0
        fi
        echo -e "  ${RED}✖ Неверный ввод. Введите число от 0 до ${count}.${NC}" >&2
    done
}

ui_confirm() {
    local prompt="$1"
    local default="${2:-n}"
    local hint reply

    case "$default" in
        y|Y|yes|YES|true|1) hint="[Y/n]"; default="y" ;;
        *)                  hint="[y/N]"; default="n" ;;
    esac

    read -rp "$(echo -e "  ${YEL}›${NC} ${BOLD}${prompt}${NC} ${DIM}${hint}${NC}: ")" reply </dev/tty
    reply="${reply:-$default}"
    case "$reply" in
        y|Y|yes|YES|д|Д|да|ДА|1) return 0 ;;
        *) return 1 ;;
    esac
}

ui_prompt() {
    local prompt="$1"
    local default="${2:-}"
    local reply

    if [[ -n "$default" ]]; then
        read -rp "$(echo -e "  ${YEL}›${NC} ${BOLD}${prompt}${NC} ${DIM}[${default}]${NC}: ")" reply </dev/tty
        reply="${reply:-$default}"
    else
        read -rp "$(echo -e "  ${YEL}›${NC} ${BOLD}${prompt}:${NC} ")" reply </dev/tty
    fi

    # Trim leading and trailing whitespace
    reply="${reply#"${reply%%[![:space:]]*}"}"
    reply="${reply%"${reply##*[![:space:]]}"}"
    printf '%s\n' "$reply"
}

ui_select_fingerprint() {
    local default="${1:-firefox}"
    local default_num=2
    local choice fp bar

    case "$default" in
        chrome)  default_num=1 ;;
        firefox) default_num=2 ;;
        safari)  default_num=3 ;;
        ios)     default_num=4 ;;
        android) default_num=5 ;;
        edge)    default_num=6 ;;
        360)     default_num=7 ;;
        qq)      default_num=8 ;;
        *)       default="firefox"; default_num=2 ;;
    esac

    bar="$(_ui_line '─' 58)"
    echo "" >&2
    echo -e "${CYAN}╭${bar}${NC}" >&2
    echo -e "${CYAN}│${NC}  ${BOLD}TLS fingerprint (маскировка отпечатка браузера)${NC}" >&2
    echo -e "${CYAN}├${bar}${NC}" >&2
    echo -e "${CYAN}│${NC}  ${GRN}1)${NC} chrome    ${GRN}3)${NC} safari   ${GRN}5)${NC} android   ${GRN}7)${NC} 360" >&2
    echo -e "${CYAN}│${NC}  ${GRN}2)${NC} firefox   ${GRN}4)${NC} ios      ${GRN}6)${NC} edge      ${GRN}8)${NC} qq" >&2
    echo -e "${CYAN}╰${bar}${NC}" >&2
    read -rp "$(echo -e "  ${YEL}›${NC} ${BOLD}Номер [1-8]${NC} ${DIM}(по умолчанию ${default_num} — ${default})${NC}: ")" choice </dev/tty

    case "${choice:-$default_num}" in
        1|chrome)  fp="chrome" ;;
        2|firefox) fp="firefox" ;;
        3|safari)  fp="safari" ;;
        4|ios)     fp="ios" ;;
        5|android) fp="android" ;;
        6|edge)    fp="edge" ;;
        7|360)     fp="360" ;;
        8|qq)      fp="qq" ;;
        *)         fp="$default" ;;
    esac

    echo -e "  ${GRN}✓${NC} Выбран fingerprint: ${BOLD}${fp}${NC}" >&2
    printf '%s\n' "$fp"
}

ui_pause() {
    local msg="${1:-Нажмите Enter для продолжения...}"
    echo "" >&2
    read -rp "$(echo -e "${DIM}${msg}${NC}")" _ </dev/tty
}
