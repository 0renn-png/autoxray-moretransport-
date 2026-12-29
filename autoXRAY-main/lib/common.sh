#!/bin/bash
# Общие константы, цвета, логирование и системные утилиты AutoXray v2

[[ -n "${_AUTOXRAY_COMMON_LOADED:-}" ]] && return 0
_AUTOXRAY_COMMON_LOADED=1

# === КОНСТАНТЫ ===
AUTOXRAY_VERSION="${AUTOXRAY_VERSION:-2.0.0}"
AUTOXRAY_XRAY_PIN="${AUTOXRAY_XRAY_PIN:-v26.12.22}"
AUTOXRAY_DIR="${AUTOXRAY_DIR:-/opt/autoxray}"
AUTOXRAY_ETC="${AUTOXRAY_ETC:-/etc/autoxray}"
AUTOXRAY_STATE_FILE="${AUTOXRAY_STATE_FILE:-/etc/autoxray/state.json}"
AUTOXRAY_BACKUP_DIR="${AUTOXRAY_BACKUP_DIR:-/var/backups/autoxray}"
AUTOXRAY_LOG_DIR="${AUTOXRAY_LOG_DIR:-/var/log/autoxray}"
AUTOXRAY_INSTALL_LOG="${AUTOXRAY_INSTALL_LOG:-/var/log/autoxray/install.log}"
AUTOXRAY_CERT_DIR="${AUTOXRAY_CERT_DIR:-/var/lib/xray/cert}"
AUTOXRAY_CERT_GROUP="${AUTOXRAY_CERT_GROUP:-autoxray-cert}"
XRAY_CONFIG_FILE="${XRAY_CONFIG_FILE:-/usr/local/etc/xray/config.json}"
NGINX_MAIN_CONF="${NGINX_MAIN_CONF:-/etc/nginx/nginx.conf}"
NGINX_SITE_CONF="${NGINX_SITE_CONF:-/etc/nginx/conf.d/default.conf}"
CADDY_CONF="${CADDY_CONF:-/etc/caddy/Caddyfile}"

export AUTOXRAY_VERSION AUTOXRAY_XRAY_PIN AUTOXRAY_DIR AUTOXRAY_ETC \
       AUTOXRAY_STATE_FILE AUTOXRAY_BACKUP_DIR AUTOXRAY_LOG_DIR \
       AUTOXRAY_INSTALL_LOG AUTOXRAY_CERT_DIR AUTOXRAY_CERT_GROUP \
       XRAY_CONFIG_FILE NGINX_MAIN_CONF NGINX_SITE_CONF CADDY_CONF

# === ЦВЕТА ===
if [[ -t 1 || "${AUTOXRAY_FORCE_COLOR:-0}" == "1" ]]; then
    GRN='\033[1;32m'
    RED='\033[1;31m'
    YEL='\033[1;33m'
    CYAN='\033[1;36m'
    BLUE='\033[1;34m'
    MAG='\033[1;35m'
    BOLD='\033[1m'
    DIM='\033[2m'
    NC='\033[0m'
else
    GRN=''
    RED=''
    YEL=''
    CYAN=''
    BLUE=''
    MAG=''
    BOLD=''
    DIM=''
    NC=''
fi

# === ФАЙЛОВЫЕ И СИСТЕМНЫЕ ХЕЛПЕРЫ ===
ensure_dir() {
    local dir="$1"
    local mode="${2:-}"
    local owner="${3:-}"

    [[ -n "$dir" ]] || return 1
    mkdir -p "$dir" || return 1
    if [[ -n "$owner" ]]; then
        chown "$owner" "$dir" || return 1
    fi
    if [[ -n "$mode" ]]; then
        chmod "$mode" "$dir" || return 1
    fi
    return 0
}

_autoxray_log_file() {
    local level="$1"
    shift
    local msg="$*"
    local ts
    ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo '-')"

    if [[ ! -d "$AUTOXRAY_LOG_DIR" ]]; then
        mkdir -p "$AUTOXRAY_LOG_DIR" 2>/dev/null || return 0
        chmod 750 "$AUTOXRAY_LOG_DIR" 2>/dev/null || true
    fi
    if [[ -w "$AUTOXRAY_LOG_DIR" || ( -e "$AUTOXRAY_INSTALL_LOG" && -w "$AUTOXRAY_INSTALL_LOG" ) ]]; then
        printf '[%s] [%s] %s\n' "$ts" "$level" "$msg" >> "$AUTOXRAY_INSTALL_LOG" 2>/dev/null || true
    fi
}

log_info() {
    local msg="$*"
    echo -e "  ${CYAN}▸${NC} ${msg}"
    _autoxray_log_file "INFO" "$msg"
}

log_ok() {
    local msg="$*"
    echo -e "  ${GRN}✓${NC} ${msg}"
    _autoxray_log_file "OK" "$msg"
}

log_warn() {
    local msg="$*"
    echo -e "  ${YEL}▲${NC} ${YEL}${msg}${NC}" >&2
    _autoxray_log_file "WARN" "$msg"
}

log_err() {
    local msg="$*"
    echo -e "  ${RED}✖${NC} ${RED}${msg}${NC}" >&2
    _autoxray_log_file "ERROR" "$msg"
}

log_step() {
    local cur="$1"
    local total="$2"
    shift 2
    local msg="$*"
    local width=16 filled=0 pct=0 bar="" i
    if [[ "$cur" =~ ^[0-9]+$ && "$total" =~ ^[0-9]+$ && "$total" -gt 0 ]]; then
        filled=$(( cur * width / total ))
        pct=$(( cur * 100 / total ))
    fi
    (( filled > width )) && filled="$width"
    for (( i = 0; i < width; i++ )); do
        if (( i < filled )); then
            bar+="█"
        else
            bar+="░"
        fi
    done
    echo ""
    echo -e "${BLUE}╭──────────────────────────────────────────────────────────────${NC}"
    echo -e "${BLUE}│${NC}  ${CYAN}${bar}${NC} ${BOLD}${pct}%${NC}  ${DIM}[${cur}/${total}]${NC}  ${BOLD}${msg}${NC}"
    echo -e "${BLUE}╰──────────────────────────────────────────────────────────────${NC}"
    _autoxray_log_file "STEP" "[$cur/$total] $msg"
}

run_logged() {
    local desc="$1"
    shift

    if [[ ! -d "$AUTOXRAY_LOG_DIR" ]]; then
        mkdir -p "$AUTOXRAY_LOG_DIR" 2>/dev/null || true
    fi

    _autoxray_log_file "RUN" "$desc :: $*"

    local rc=0
    if [[ -w "$AUTOXRAY_LOG_DIR" || ( -e "$AUTOXRAY_INSTALL_LOG" && -w "$AUTOXRAY_INSTALL_LOG" ) ]]; then
        "$@" >> "$AUTOXRAY_INSTALL_LOG" 2>&1 || rc=$?
    else
        "$@" >/dev/null 2>&1 || rc=$?
    fi

    if [[ "$rc" -ne 0 ]]; then
        log_err "${desc} (код выхода: ${rc}). Лог: ${AUTOXRAY_INSTALL_LOG}"
        if [[ -r "$AUTOXRAY_INSTALL_LOG" ]]; then
            echo -e "${DIM}--- Последние строки лога ---${NC}" >&2
            tail -n 15 "$AUTOXRAY_INSTALL_LOG" >&2 || true
            echo -e "${DIM}----------------------------${NC}" >&2
        fi
        return "$rc"
    fi

    return 0
}

# === ПРОВЕРКИ ОКРУЖЕНИЯ ===
require_root() {
    if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
        log_err "Скрипту требуются права root (запустите через sudo или под root)!"
        return 1
    fi
    return 0
}

check_os() {
    if [[ ! -r /etc/os-release ]]; then
        log_err "Не удалось определить ОС (отсутствует /etc/os-release)."
        return 1
    fi

    # shellcheck disable=SC1091
    . /etc/os-release
    OS_ID="${ID:-unknown}"
    OS_CODENAME="${VERSION_CODENAME:-}"

    if [[ -z "$OS_CODENAME" ]] && command -v lsb_release >/dev/null 2>&1; then
        OS_CODENAME="$(lsb_release -cs 2>/dev/null || true)"
    fi

    export OS_ID OS_CODENAME

    if [[ ! "$OS_ID" =~ ^(debian|ubuntu)$ ]]; then
        log_err "Поддерживаются только Debian и Ubuntu (обнаружено: ${OS_ID})."
        return 1
    fi

    if [[ "$OS_ID" == "ubuntu" ]]; then
        log_warn "Запуск на Ubuntu (${OS_CODENAME:-unknown}). Рекомендованная система: Debian 12/13."
    fi

    return 0
}

ipv6_enabled() {
    if [[ -f /proc/net/if_inet6 ]]; then
        local disabled
        disabled="$(cat /proc/sys/net/ipv6/conf/all/disable_ipv6 2>/dev/null || echo 0)"
        if [[ "$disabled" != "1" ]]; then
            return 0
        fi
    fi
    return 1
}

get_total_ram_mb() {
    local mem=""
    if command -v free >/dev/null 2>&1; then
        mem="$(free -m 2>/dev/null | awk '/^Mem:/ {print $2; exit}')"
    fi
    if [[ -z "$mem" || ! "$mem" =~ ^[0-9]+$ ]] && [[ -r /proc/meminfo ]]; then
        local kb
        kb="$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null)"
        if [[ "$kb" =~ ^[0-9]+$ ]]; then
            mem=$(( kb / 1024 ))
        fi
    fi
    if [[ -z "$mem" || ! "$mem" =~ ^[0-9]+$ ]]; then
        mem=1024
    fi
    printf '%s\n' "$mem"
}

calc_go_memlimit_mb() {
    local reserve_mb="${1:-260}"
    local pct="${2:-75}"
    local total_mb
    total_mb="$(get_total_ram_mb)"

    local by_reserve=$(( total_mb - reserve_mb ))
    local by_pct=$(( total_mb * pct / 100 ))
    local result="$by_reserve"

    if [[ "$by_pct" -lt "$result" ]]; then
        result="$by_pct"
    fi
    if [[ "$result" -lt 256 ]]; then
        result=256
    fi

    printf '%s\n' "$result"
}

_autoxray_is_private_ipv4() {
    local ip="$1"
    [[ "$ip" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 0
    local o1="${BASH_REMATCH[1]}" o2="${BASH_REMATCH[2]}"
    # 0.x, 10.x, 127.x, 169.254.x, 172.16-31.x, 192.168.x, 100.64-127.x
    if [[ "$o1" -eq 0 || "$o1" -eq 10 || "$o1" -eq 127 ]]; then
        return 0
    fi
    if [[ "$o1" -eq 169 && "$o2" -eq 254 ]]; then
        return 0
    fi
    if [[ "$o1" -eq 172 && "$o2" -ge 16 && "$o2" -le 31 ]]; then
        return 0
    fi
    if [[ "$o1" -eq 192 && "$o2" -eq 168 ]]; then
        return 0
    fi
    if [[ "$o1" -eq 100 && "$o2" -ge 64 && "$o2" -le 127 ]]; then
        return 0
    fi
    return 1
}

get_public_ipv4() {
    local ip=""

    # 1. Быстрый локальный способ через таблицу маршрутизации
    if command -v ip >/dev/null 2>&1; then
        ip="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") {print $(i+1); exit}}')"
        if [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] && ! _autoxray_is_private_ipv4 "$ip"; then
            printf '%s\n' "$ip"
            return 0
        fi
    fi

    # 2. Внешние сервисы (полезно для VPS за NAT)
    if command -v curl >/dev/null 2>&1; then
        local svc candidate
        for svc in \
            "https://api.ipify.org" \
            "https://ipv4.icanhazip.com" \
            "https://ifconfig.me/ip"; do
            candidate="$(curl -4 -fsS --connect-timeout 4 --max-time 6 "$svc" 2>/dev/null | tr -d '[:space:]' || true)"
            if [[ "$candidate" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] && ! _autoxray_is_private_ipv4 "$candidate"; then
                printf '%s\n' "$candidate"
                return 0
            fi
        done
    fi

    # 3. Если публичный не найден — вернуть route IP, затем hostname -I
    if [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        printf '%s\n' "$ip"
        return 0
    fi

    if command -v hostname >/dev/null 2>&1; then
        ip="$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | grep -v '^127\.' | head -n 1 || true)"
        if [[ -n "$ip" ]]; then
            printf '%s\n' "$ip"
            return 0
        fi
    fi

    return 1
}

check_dns_records() {
    local domain="$1"
    local expected_ip="${2:-}"

    if [[ -z "$domain" ]]; then
        log_err "Домен не указан для проверки DNS."
        return 1
    fi

    if [[ -z "$expected_ip" ]]; then
        expected_ip="$(get_public_ipv4 2>/dev/null || true)"
    fi

    local a_records="" aaaa_records=""
    if command -v dig >/dev/null 2>&1; then
        a_records="$(dig +short "$domain" A 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' || true)"
        aaaa_records="$(dig +short "$domain" AAAA 2>/dev/null | grep -E '^[0-9a-fA-F:]+$' || true)"
    elif command -v getent >/dev/null 2>&1; then
        a_records="$(getent ahostsv4 "$domain" 2>/dev/null | awk '$1 !~ /^127\./ {print $1}' | sort -u || true)"
        aaaa_records="$(getent ahostsv6 "$domain" 2>/dev/null | awk '$1 != "::1" {print $1}' | sort -u || true)"
    else
        log_warn "Утилиты dig и getent недоступны — проверка DNS пропущена."
        return 0
    fi

    if [[ -n "$aaaa_records" ]]; then
        local aaaa_one_line
        aaaa_one_line="$(echo "$aaaa_records" | tr '\n' ' ' | sed 's/ *$//')"
        if ipv6_enabled; then
            log_warn "Обнаружена AAAA-запись для ${domain}: ${aaaa_one_line}. Убедитесь, что IPv6-адрес ведёт именно на этот VPS (иначе ACME HTTP-01 не пройдёт)."
        else
            log_warn "Обнаружена AAAA-запись для ${domain}: ${aaaa_one_line}, но IPv6 на сервере отключён!"
            log_warn "В панели ClouDNS/DNS удалите AAAA-запись, чтобы ZeroSSL/Let's Encrypt успешно выпустил сертификат."
        fi
    fi

    if [[ -z "$a_records" ]]; then
        log_err "A-запись для ${domain} не найдена."
        log_warn "В панели ClouDNS/DNS создайте A-запись: ${domain} -> ${expected_ip:-<IPv4_сервера>} и дождитесь распространения DNS."
        return 1
    fi

    local a_count
    a_count="$(echo "$a_records" | wc -l | tr -d ' ')"
    if [[ "$a_count" -gt 1 ]]; then
        log_warn "Для ${domain} найдено несколько A-записей: $(echo "$a_records" | tr '\n' ' '). Рекомендуется оставить ровно одну: ${expected_ip:-<IPv4_сервера>}."
    fi

    local first_a
    first_a="${a_records%%$'\n'*}"

    if [[ -n "$expected_ip" && "$first_a" != "$expected_ip" ]]; then
        log_err "IPv4 сервера (${expected_ip}) не совпадает с A-записью ${domain} (${first_a})."
        log_warn "В панели ClouDNS/DNS укажите одну A-запись: ${domain} -> ${expected_ip} (без проксирования)."
        return 1
    fi

    log_ok "DNS A-запись ${domain} -> ${first_a} корректна."
    return 0
}

check_ports_free() {
    if [[ $# -eq 0 ]]; then
        return 0
    fi

    if ! command -v ss >/dev/null 2>&1; then
        log_warn "Утилита ss не найдена — проверка занятости портов пропущена."
        return 0
    fi

    local ss_out
    ss_out="$(ss -tulpn 2>/dev/null || true)"
    local busy=0 port matches

    for port in "$@"; do
        [[ "$port" =~ ^[0-9]+$ ]] || continue
        matches="$(printf '%s\n' "$ss_out" | awk -v p="$port" '
            NR > 1 {
                local_addr = $5
                if (local_addr ~ (":" p "$")) {
                    print $0
                }
            }')"
        if [[ -n "$matches" ]]; then
            log_warn "Порт ${port} уже занят:"
            while IFS= read -r line; do
                [[ -n "$line" ]] && echo -e "  ${DIM}${line}${NC}" >&2
            done <<< "$matches"
            busy=1
        fi
    done

    return "$busy"
}

# === ГЕНЕРАЦИЯ СЛУЧАЙНЫХ ЗНАЧЕНИЙ ===
gen_random_str() {
    local len="${1:-16}"
    local charset="${2:-A-Za-z0-9}"
    local out="" chunk=""

    if [[ ! "$len" =~ ^[0-9]+$ || "$len" -le 0 ]]; then
        return 1
    fi

    while [[ "${#out}" -lt "$len" ]]; do
        if command -v openssl >/dev/null 2>&1; then
            chunk="$(openssl rand -base64 "$(( len * 2 + 16 ))" 2>/dev/null | LC_ALL=C tr -dc "$charset" || true)"
        else
            chunk="$(dd if=/dev/urandom bs=1024 count=2 2>/dev/null | LC_ALL=C tr -dc "$charset" || true)"
        fi
        out+="$chunk"
        if [[ -z "$chunk" ]]; then
            log_err "Не удалось сгенерировать случайную строку (charset=${charset})."
            return 1
        fi
    done

    printf '%s\n' "${out:0:$len}"
}

gen_uuid() {
    local uid=""
    if command -v xray >/dev/null 2>&1; then
        uid="$(xray uuid 2>/dev/null | tr -d '[:space:]' || true)"
    fi
    if [[ ! "$uid" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
        if [[ -r /proc/sys/kernel/random/uuid ]]; then
            uid="$(cat /proc/sys/kernel/random/uuid 2>/dev/null | tr -d '[:space:]' || true)"
        fi
    fi
    if [[ ! "$uid" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
        local hex
        hex="$(openssl rand -hex 16 2>/dev/null | tr -d '[:space:]')"
        # UUIDv4 version/variant bits
        uid="${hex:0:8}-${hex:8:4}-4${hex:13:3}-a${hex:17:3}-${hex:20:12}"
    fi
    printf '%s\n' "$uid"
}

gen_hy2_password() {
    gen_random_str 32 'A-Za-z0-9'
}

# Преобразование 2-буквенного ISO кода страны (например, NL, DE, FI) в emoji-флаг
country_code_to_flag() {
    local cc="${1:-}"
    cc="${cc^^}"
    if [[ ! "$cc" =~ ^[A-Z]{2}$ ]]; then
        printf '🌐'
        return 0
    fi

    local c1 c2 o1 o2 b1 b2
    c1="${cc:0:1}"
    c2="${cc:1:1}"
    printf -v o1 '%d' "'${c1}"
    printf -v o2 '%d' "'${c2}"
    # Regional Indicator Symbol Letter A = U+1F1E6 = F0 9F 87 A6 (65 + 101 = 166 = 0xA6)
    printf -v b1 '%02x' "$(( o1 + 101 ))"
    printf -v b2 '%02x' "$(( o2 + 101 ))"
    printf "\\xf0\\x9f\\x87\\x${b1}\\xf0\\x9f\\x87\\x${b2}"
}

# Автоопределение страны сервера по внешнему IPv4 (вывод: "CC|FLAG", например "NL|🇳🇱")
detect_server_country() {
    local cc="" raw=""

    if command -v curl >/dev/null 2>&1; then
        # 1. api.country.is (JSON)
        raw="$(curl -4 -fsS --connect-timeout 3 --max-time 5 "https://api.country.is" 2>/dev/null || true)"
        if [[ -n "$raw" ]] && command -v jq >/dev/null 2>&1; then
            cc="$(printf '%s' "$raw" | jq -r '.country // empty' 2>/dev/null | tr -d '[:space:]' || true)"
            cc="${cc^^}"
        fi

        # 2. ipinfo.io/country (plain text)
        if [[ ! "$cc" =~ ^[A-Z]{2}$ ]]; then
            cc="$(curl -4 -fsS --connect-timeout 3 --max-time 5 "https://ipinfo.io/country" 2>/dev/null | tr -d '[:space:]' || true)"
            cc="${cc^^}"
        fi

        # 3. ifconfig.co/country-iso (plain text)
        if [[ ! "$cc" =~ ^[A-Z]{2}$ ]]; then
            cc="$(curl -4 -fsS --connect-timeout 3 --max-time 5 "https://ifconfig.co/country-iso" 2>/dev/null | tr -d '[:space:]' || true)"
            cc="${cc^^}"
        fi
    fi

    if [[ "$cc" =~ ^[A-Z]{2}$ ]]; then
        printf '%s|%s\n' "$cc" "$(country_code_to_flag "$cc")"
    else
        printf '|🌐\n'
    fi
}
