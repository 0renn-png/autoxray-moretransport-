#!/bin/bash
# AutoXray v2 — Аддон серверного Cloudflare WARP (нативный Xray WireGuard или warp-cli)

[[ -n "${_AUTOXRAY_ADDON_WARP_LOADED:-}" ]] && return 0
_AUTOXRAY_ADDON_WARP_LOADED=1

_AUTOXRAY_WARP_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)"
[[ -n "${_AUTOXRAY_COMMON_LOADED:-}" ]] || source "$_AUTOXRAY_WARP_LIB_DIR/common.sh"
[[ -n "${_AUTOXRAY_STATE_LOADED:-}" ]] || source "$_AUTOXRAY_WARP_LIB_DIR/state.sh"
[[ -n "${_AUTOXRAY_XRAY_LOADED:-}" ]] || source "$_AUTOXRAY_WARP_LIB_DIR/xray.sh"

_AUTOXRAY_WARP_DEFAULT_PUBKEY="bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo="
_AUTOXRAY_WARP_DEFAULT_ENDPOINT="engage.cloudflareclient.com:2408"

# Генерация пары ключей Curve25519 (формат "priv|pub")
_warp_gen_x25519() {
    local priv="" pub=""

    if command -v xray >/dev/null 2>&1; then
        local out
        out="$(xray x25519 2>/dev/null || true)"
        priv="$(printf '%s\n' "$out" | awk '
            {
                low = tolower($0)
                if (low ~ /^[ \t]*(private[ \t]*key|privatekey)[^:]*:/) {
                    val = $0
                    sub(/^[^:]*:[ \t]*/, "", val)
                    gsub(/[ \t\r]+$/, "", val)
                    print val
                    exit
                }
            }
        ')"
        pub="$(printf '%s\n' "$out" | awk '
            {
                low = tolower($0)
                if (low ~ /^[ \t]*(public[ \t]*key|publickey|password)[^:]*:/) {
                    val = $0
                    sub(/^[^:]*:[ \t]*/, "", val)
                    gsub(/[ \t\r]+$/, "", val)
                    print val
                    exit
                }
            }
        ')"
    fi

    if [[ ( -z "$priv" || -z "$pub" ) ]] && command -v wg >/dev/null 2>&1; then
        priv="$(wg genkey 2>/dev/null || true)"
        if [[ -n "$priv" ]]; then
            pub="$(printf '%s' "$priv" | wg pubkey 2>/dev/null || true)"
        fi
    fi

    if [[ -z "$priv" || -z "$pub" ]]; then
        return 1
    fi
    printf '%s|%s\n' "$priv" "$pub"
}

# Декодирование base64 client_id (3 байта) в JSON-массив чисел [b0,b1,b2]
_warp_decode_reserved() {
    local b64="$1"
    if [[ -z "$b64" ]]; then
        echo "[0,0,0]"
        return 0
    fi

    local res=""
    if command -v python3 >/dev/null 2>&1; then
        res="$(python3 -c 'import base64,json,sys; b=base64.b64decode(sys.argv[1]); print(json.dumps(list(b[:3])))' "$b64" 2>/dev/null || true)"
    elif command -v od >/dev/null 2>&1; then
        res="$(printf '%s' "$b64" | base64 -d 2>/dev/null | od -An -tu1 -N3 2>/dev/null | awk 'NF>=3 {printf "[%d,%d,%d]", $1, $2, $3}')"
    fi

    if [[ -n "$res" ]] && printf '%s' "$res" | jq -e 'type=="array" and length==3' >/dev/null 2>&1; then
        echo "$res"
    else
        echo "[0,0,0]"
    fi
}

# Парсинг строки "0,0,0" в JSON-массив целых чисел
_warp_parse_reserved_csv() {
    local csv="$1"
    if [[ -z "$csv" ]]; then
        echo "[0,0,0]"
        return 0
    fi
    jq -nc --arg s "$csv" '
        $s | split(",") | map(gsub("^\\s+|\\s+$"; "") | select(length > 0) | tonumber)
        | if length == 3 then . else [0,0,0] end
    ' 2>/dev/null || echo "[0,0,0]"
}

# Гарантия наличия списка доменов WARP (если пуст — AI-пресет по умолчанию)
_warp_ensure_domains_default() {
    local cur_len
    cur_len="$(state_get_raw '.addons.warp.domains | if type=="array" then length else 0 end' 2>/dev/null || echo 0)"
    if [[ "${cur_len:-0}" -eq 0 ]]; then
        state_set '.addons.warp.domains = ["geosite:openai","geosite:anthropic","geosite:google-gemini"]' || return 1
    fi
    return 0
}

# Установка нативного Xray WireGuard WARP (API-регистрация с ручным fallback)
warp_install_wireguard() {
    local manual_only="${1:-false}"

    local priv="" pub="" v4="" v6="" peer_pub="$_AUTOXRAY_WARP_DEFAULT_PUBKEY"
    local endpoint="$_AUTOXRAY_WARP_DEFAULT_ENDPOINT" reserved_json="[0,0,0]"
    local api_ok=false

    if [[ "$manual_only" != "true" ]]; then
        local kp
        if kp="$(_warp_gen_x25519)"; then
            priv="${kp%%|*}"
            pub="${kp#*|}"
        fi

        if [[ -n "$priv" && -n "$pub" ]]; then
            log_info "Попытка автоматической регистрации Cloudflare WARP (WireGuard API)..."
            local install_id fcm_token tos serial payload resp
            install_id="$(gen_random_str 22 'A-Za-z0-9')"
            fcm_token="${install_id}:APA91b$(gen_random_str 134 'A-Za-z0-9_-')"
            tos="$(date -u '+%Y-%m-%dT%H:%M:%S.000Z')"
            serial="$(gen_random_str 16 '0-9a-f')"

            payload="$(jq -nc \
                --arg key "$pub" \
                --arg iid "$install_id" \
                --arg fcm "$fcm_token" \
                --arg tos "$tos" \
                --arg sn "$serial" \
                '{
                    key: $key,
                    install_id: $iid,
                    fcm_token: $fcm,
                    tos: $tos,
                    model: "PC",
                    serial_number: $sn,
                    locale: "en_US"
                }')"

            resp="$(curl -fsS --connect-timeout 10 --max-time 20 \
                -X POST 'https://api.cloudflareclient.com/v0a2158/reg' \
                -H 'Content-Type: application/json' \
                -H 'User-Agent: okhttp/3.12.1' \
                -d "$payload" 2>/dev/null || true)"

            if [[ -n "$resp" ]] && printf '%s' "$resp" | jq empty >/dev/null 2>&1; then
                v4="$(printf '%s' "$resp" | jq -r '.config.interface.addresses.v4 // ""')"
                v6="$(printf '%s' "$resp" | jq -r '.config.interface.addresses.v6 // ""')"
                local p_pub p_ep cid
                p_pub="$(printf '%s' "$resp" | jq -r '.config.peers[0].public_key // ""')"
                p_ep="$(printf '%s' "$resp" | jq -r '.config.peers[0].endpoint.host // ""')"
                cid="$(printf '%s' "$resp" | jq -r '.config.client_id // ""')"

                [[ -n "$p_pub" ]] && peer_pub="$p_pub"
                [[ -n "$p_ep" ]] && endpoint="$p_ep"
                reserved_json="$(_warp_decode_reserved "$cid")"

                if [[ -n "$v4" ]]; then
                    api_ok=true
                    log_ok "Регистрация Cloudflare WARP выполнена (IPv4: ${v4})."
                fi
            fi
        fi

        if [[ "$api_ok" != "true" ]]; then
            log_warn "Авторегистрация через API Cloudflare недоступна — переходим к ручному вводу параметров WireGuard."
        fi
    fi

    if [[ "$api_ok" != "true" ]]; then
        local input_res
        read -rp "Введите WireGuard private_key: " priv
        read -rp "Введите WireGuard IPv4 адрес (например 172.16.0.2/32): " v4
        read -rp "Введите WireGuard IPv6 адрес (опционально, Enter чтобы пропустить): " v6
        read -rp "Введите peer_public_key [${_AUTOXRAY_WARP_DEFAULT_PUBKEY}]: " peer_pub
        peer_pub="${peer_pub:-$_AUTOXRAY_WARP_DEFAULT_PUBKEY}"
        read -rp "Введите endpoint [${_AUTOXRAY_WARP_DEFAULT_ENDPOINT}]: " endpoint
        endpoint="${endpoint:-$_AUTOXRAY_WARP_DEFAULT_ENDPOINT}"
        read -rp "Введите reserved (3 числа через запятую) [0,0,0]: " input_res
        reserved_json="$(_warp_parse_reserved_csv "${input_res:-0,0,0}")"
    fi

    if [[ -z "$priv" || -z "$v4" ]]; then
        log_err "Не заданы обязательные параметры WireGuard (private_key и v4_address)."
        return 1
    fi

    [[ "$v4" == */* ]] || v4="${v4}/32"
    if [[ -n "$v6" && "$v6" != */* ]]; then
        v6="${v6}/128"
    fi

    state_set '
        .addons.warp.enabled = true
        | .addons.warp.type = "wireguard"
        | .addons.warp.wg = {
            private_key: $priv,
            peer_public_key: $pub,
            v4_address: $v4,
            v6_address: $v6,
            reserved: $res,
            endpoint: $ep
        }
    ' \
        --arg priv "$priv" \
        --arg pub "$peer_pub" \
        --arg v4 "$v4" \
        --arg v6 "$v6" \
        --arg ep "$endpoint" \
        --argjson res "$reserved_json" || return 1

    _warp_ensure_domains_default || return 1

    if ! xray_generate_and_apply; then
        log_err "Не удалось применить конфигурацию Xray с WARP WireGuard."
        return 1
    fi

    log_ok "WARP (нативный Xray WireGuard) включён (endpoint: ${endpoint})."
    return 0
}

# Установка официального cloudflare-warp в режиме SOCKS5 proxy (127.0.0.1:40000)
warp_install_cli() {
    local os_codename="${OS_CODENAME:-}"
    if [[ -z "$os_codename" ]]; then
        # shellcheck disable=SC1091
        . /etc/os-release 2>/dev/null || true
        os_codename="${VERSION_CODENAME:-}"
    fi
    if [[ -z "$os_codename" ]] && command -v lsb_release >/dev/null 2>&1; then
        os_codename="$(lsb_release -cs 2>/dev/null || true)"
    fi
    os_codename="${os_codename:-bookworm}"

    export DEBIAN_FRONTEND=noninteractive
    log_info "Установка официального пакета cloudflare-warp (${os_codename})..."

    run_logged "Обновление индекса apt и установка зависимостей WARP" \
        apt-get update -qq || return 1
    run_logged "Установка утилит для репозитория Cloudflare WARP" \
        apt-get install -y -qq gpg curl lsb-release iproute2 || return 1

    if ! curl -fsSL https://pkg.cloudflareclient.com/pubkey.gpg \
        | gpg --yes --dearmor --output /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg; then
        log_err "Ошибка загрузки GPG-ключа Cloudflare WARP!"
        return 1
    fi
    chmod 644 /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg

    printf 'deb [signed-by=/usr/share/keyrings/cloudflare-warp-archive-keyring.gpg] https://pkg.cloudflareclient.com/ %s main\n' \
        "$os_codename" > /etc/apt/sources.list.d/cloudflare-client.list

    run_logged "Обновление индекса apt (cloudflare-warp)" apt-get update -qq || return 1
    run_logged "Установка cloudflare-warp" apt-get install -y -qq cloudflare-warp || {
        log_err "Ошибка установки пакета cloudflare-warp!"
        return 1
    }

    yes y | warp-cli registration new >/dev/null 2>&1 \
        || warp-cli --accept-tos registration new >/dev/null 2>&1 \
        || log_warn "Регистрация warp-cli уже выполнена или вернула предупреждение."
    warp-cli mode proxy >/dev/null 2>&1 || true
    warp-cli connect >/dev/null 2>&1 || true

    log_info "Ожидание запуска WARP proxy на 127.0.0.1:40000..."
    local listening=false i
    for i in $(seq 1 10); do
        if ss -nlt 2>/dev/null | grep -qE ':40000\b'; then
            listening=true
            break
        fi
        sleep 1
    done

    if [[ "$listening" != "true" ]]; then
        log_warn "WARP-cli не слушает порт 40000. Проверьте: warp-cli status"
    else
        log_ok "WARP-cli слушает SOCKS5 на 127.0.0.1:40000."
    fi

    state_set '.addons.warp.enabled = true | .addons.warp.type = "cli"' || return 1
    _warp_ensure_domains_default || return 1

    if ! xray_generate_and_apply; then
        log_err "Не удалось применить конфигурацию Xray с WARP CLI."
        return 1
    fi

    log_ok "WARP (warp-cli proxy) включён в Xray."
    return 0
}

# Отключение WARP в Xray (пакеты не удаляются)
warp_disable() {
    state_set '.addons.warp.enabled = false' || return 1
    if ! xray_generate_and_apply; then
        log_err "Не удалось пересобрать конфигурацию Xray после отключения WARP."
        return 1
    fi
    log_ok "WARP отключён в маршрутизации Xray."
    return 0
}

# Выбор пресета или пользовательского CSV-списка доменов для маршрутизации через WARP
warp_set_domains() {
    local spec="${1:-}"
    if [[ -z "$spec" ]]; then
        log_err "warp_set_domains: укажите пресет (ai | streaming | ai+streaming) или домены через запятую."
        return 1
    fi

    local domains_json
    case "$spec" in
        ai)
            domains_json='["geosite:openai","geosite:anthropic","geosite:google-gemini","domain:chatgpt.com","domain:claude.ai","domain:gemini.google.com","domain:notebooklm.google.com"]'
            ;;
        streaming)
            domains_json='["geosite:netflix","geosite:disney","geosite:spotify"]'
            ;;
        ai+streaming)
            domains_json='["geosite:openai","geosite:anthropic","geosite:google-gemini","domain:chatgpt.com","domain:claude.ai","domain:gemini.google.com","domain:notebooklm.google.com","geosite:netflix","geosite:disney","geosite:spotify"]'
            ;;
        *)
            domains_json="$(jq -nc --arg s "$spec" '
                $s | split(",")
                | map(gsub("^\\s+|\\s+$"; ""))
                | map(select(length > 0))
            ')"
            ;;
    esac

    if [[ "$(printf '%s' "$domains_json" | jq 'length')" -eq 0 ]]; then
        log_err "Список доменов WARP пуст."
        return 1
    fi

    state_set '.addons.warp.domains = $d' --argjson d "$domains_json" || return 1
    log_ok "Домены WARP обновлены: $(printf '%s' "$domains_json" | jq -r 'join(", ")')"

    if [[ "$(state_get_raw 'if .addons.warp.enabled == true then "true" else "false" end')" == "true" ]]; then
        xray_generate_and_apply || return 1
    fi
    return 0
}

# Статус аддона WARP
warp_status() {
    local enabled wtype domains ep
    enabled="$(state_get_raw 'if .addons.warp.enabled == true then "true" else "false" end' 2>/dev/null || echo "false")"
    wtype="$(state_get_raw 'if (.addons.warp.type // "") != "" then .addons.warp.type else "wireguard" end' 2>/dev/null || echo "wireguard")"
    domains="$(state_get_raw '(.addons.warp.domains // []) | join(", ")' 2>/dev/null || echo "")"
    ep="$(state_get_raw '.addons.warp.wg.endpoint // ""' 2>/dev/null || echo "")"

    if [[ "$enabled" == "true" ]]; then
        echo -e "WARP: ${GRN}ВКЛЮЧЁН${NC} (режим: ${CYAN}${wtype}${NC})"
    else
        echo -e "WARP: ${DIM}выключен${NC} (режим по умолчанию: ${wtype})"
    fi

    if [[ "$wtype" == "wireguard" ]]; then
        echo -e "  Endpoint: ${ep:-не настроен}"
    else
        if ss -nlt 2>/dev/null | grep -qE ':40000\b'; then
            echo -e "  SOCKS5 127.0.0.1:40000: ${GRN}LISTENING${NC}"
        else
            echo -e "  SOCKS5 127.0.0.1:40000: ${RED}NOT LISTENING${NC}"
        fi
    fi
    echo -e "  Домены: ${domains:-не заданы}"
}
