#!/bin/bash
# Безопасный парсер vless:// URI (IPv4, IPv6, без ?query, экранирование через jq, без eval)

[[ -n "${_AUTOXRAY_VLESS_PARSER_LOADED:-}" ]] && return 0
_AUTOXRAY_VLESS_PARSER_LOADED=1

_AUTOXRAY_PARSER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${_AUTOXRAY_PARSER_DIR}/common.sh"

urldecode() {
    local rest="${1:-}"
    local out="" hex="" ch=""

    while [[ "$rest" == *%* ]]; do
        out+="${rest%%\%*}"
        rest="${rest#*\%}"
        hex="${rest:0:2}"
        if [[ "$hex" =~ ^[0-9A-Fa-f]{2}$ ]]; then
            if [[ "$hex" != "00" ]]; then
                printf -v ch "\\x${hex}"
                out+="$ch"
            fi
            rest="${rest:2}"
        else
            out+='%'
        fi
    done
    out+="$rest"
    printf '%s' "$out"
}

urlencode() {
    jq -rn --arg x "${1:-}" '$x | @uri'
}

parse_vless_uri() {
    local raw_input="${1:-}"
    # Удаляем пробелы и \r по краям
    local uri="${raw_input//$'\r'/}"
    uri="${uri#"${uri%%[![:space:]]*}"}"
    uri="${uri%"${uri##*[![:space:]]}"}"

    if [[ -z "$uri" || "$uri" != vless://* ]]; then
        log_err "Неверный формат ссылки (ожидается vless://): ${uri:0:40}..."
        return 1
    fi

    local body="${uri#vless://}"
    local name=""
    if [[ "$body" == *"#"* ]]; then
        local remark_enc="${body#*#}"
        body="${body%%#*}"
        name="$(urldecode "$remark_enc")"
    fi

    if [[ "$body" != *"@"* ]]; then
        log_err "В vless:// ссылке отсутствует '@' (разделитель UUID и адреса)."
        return 1
    fi

    local uuid="${body%%@*}"
    local rest="${body#*@}"
    uuid="$(urldecode "$uuid")"
    if [[ -z "$uuid" ]]; then
        log_err "В vless:// ссылке пустой UUID."
        return 1
    fi

    local authority="" query_string=""
    if [[ "$rest" == *"?"* ]]; then
        authority="${rest%%\?*}"
        query_string="${rest#*\?}"
    else
        authority="$rest"
    fi

    # Удаляем завершающий '/' после порта (например example.com:443/?type=xhttp)
    authority="${authority%/}"

    local address="" port=""
    if [[ "$authority" =~ ^\[([^]]+)\]:([0-9]+)$ ]]; then
        address="${BASH_REMATCH[1]}"
        port="${BASH_REMATCH[2]}"
    elif [[ "$authority" =~ ^([^:]+):([0-9]+)$ ]]; then
        address="${BASH_REMATCH[1]}"
        port="${BASH_REMATCH[2]}"
    else
        log_err "Не удалось разобрать адрес и порт в vless:// ссылке: '${authority}'."
        return 1
    fi

    if [[ -z "$address" ]]; then
        log_err "В vless:// ссылке пустой адрес сервера."
        return 1
    fi

    # Проверка порта (и защита от восьмеричной интерпретации ведущих нулей)
    if [[ ! "$port" =~ ^[0-9]+$ ]]; then
        log_err "Некорректный порт в vless:// ссылке: '${port}'."
        return 1
    fi
    local port_num=$((10#$port))
    if [[ "$port_num" -lt 1 || "$port_num" -gt 65535 ]]; then
        log_err "Порт вне допустимого диапазона 1-65535: '${port}'."
        return 1
    fi

    local -A params=()
    if [[ -n "$query_string" ]]; then
        local -a pairs=()
        IFS='&' read -ra pairs <<< "$query_string"
        local pair key val
        for pair in "${pairs[@]}"; do
            [[ -z "$pair" ]] && continue
            if [[ "$pair" == *"="* ]]; then
                key="${pair%%=*}"
                val="${pair#*=}"
            else
                key="$pair"
                val=""
            fi
            key="$(urldecode "$key")"
            val="$(urldecode "$val")"
            # Ключи нормализуем в нижний регистр
            key="${key,,}"
            [[ -n "$key" ]] && params["$key"]="$val"
        done
    fi

    local type="${params[type]:-tcp}"
    local security="${params[security]:-tls}"
    local sni="${params[sni]:-$address}"
    local fp="${params[fp]:-firefox}"
    local path="${params[path]:-/}"
    local mode="${params[mode]:-auto}"
    local flow="${params[flow]:-}"
    local alpn_raw="${params[alpn]:-}"
    local extra_raw="${params[extra]:-}"

    [[ "$path" == /* ]] || path="/${path}"
    [[ -n "$name" ]] || name="${address}:${port_num}"

    local alpn_json="[]"
    if [[ -n "$alpn_raw" ]]; then
        alpn_json="$(jq -Rn --arg a "$alpn_raw" '
            $a | split(",") | map(gsub("^\\s+|\\s+$"; "")) | map(select(length > 0))
        ')" || alpn_json="[]"
    fi

    local extra_json="null"
    if [[ -n "$extra_raw" ]]; then
        if printf '%s' "$extra_raw" | jq -e 'type == "object"' >/dev/null 2>&1; then
            extra_json="$(printf '%s' "$extra_raw" | jq -c '.')"
        else
            log_warn "Параметр extra в vless:// не является валидным JSON-объектом — проигнорирован."
            extra_json="null"
        fi
    fi

    jq -n \
        --arg uuid "$uuid" \
        --arg address "$address" \
        --argjson port "$port_num" \
        --arg name "$name" \
        --arg type "$type" \
        --arg security "$security" \
        --arg sni "$sni" \
        --arg fp "$fp" \
        --arg path "$path" \
        --arg mode "$mode" \
        --arg flow "$flow" \
        --argjson alpn "$alpn_json" \
        --argjson extra "$extra_json" \
        --arg raw_uri "$uri" \
        '{
            uuid: $uuid,
            address: $address,
            port: $port,
            name: $name,
            type: $type,
            security: $security,
            sni: $sni,
            fp: $fp,
            path: $path,
            mode: $mode,
            flow: $flow,
            alpn: $alpn,
            extra: $extra,
            raw_uri: $raw_uri
        }'
}
