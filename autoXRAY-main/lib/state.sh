#!/bin/bash
# CRUD для файла состояния /etc/autoxray/state.json (права 600, схема v1) и миграция старых установок

[[ -n "${_AUTOXRAY_STATE_LOADED:-}" ]] && return 0
_AUTOXRAY_STATE_LOADED=1

_AUTOXRAY_STATE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${_AUTOXRAY_STATE_DIR}/common.sh"
# shellcheck source=lib/validate.sh
source "${_AUTOXRAY_STATE_DIR}/validate.sh"

state_exists() {
    [[ -s "$AUTOXRAY_STATE_FILE" ]]
}

state_init() {
    local mode="${1:-server}"
    local domain="${2:-}"
    local fingerprint="${3:-firefox}"
    local routing_preset="${4:-ru}"

    if [[ -z "$domain" ]]; then
        log_err "state_init: домен обязателен."
        return 1
    fi

    ensure_dir "$AUTOXRAY_ETC" "700" "root:root" || return 1

    local default_uuid default_hy2 default_sub xhttp_path enc_path reality_xhttp_path tmp
    default_uuid="$(gen_uuid)" || return 1
    default_hy2="$(gen_hy2_password)" || return 1
    default_sub="$(gen_random_str 20 'A-Za-z0-9')" || return 1
    xhttp_path="$(gen_random_str 6 'a-z0-9')" || return 1
    enc_path="$(gen_random_str 6 'a-z0-9')" || return 1
    while [[ "$enc_path" == "$xhttp_path" ]]; do
        enc_path="$(gen_random_str 6 'a-z0-9')" || return 1
    done
    reality_xhttp_path="$(gen_random_str 6 'a-z0-9')" || return 1
    while [[ "$reality_xhttp_path" == "$xhttp_path" || "$reality_xhttp_path" == "$enc_path" ]]; do
        reality_xhttp_path="$(gen_random_str 6 'a-z0-9')" || return 1
    done

    local geo_info server_country server_flag
    geo_info="$(detect_server_country 2>/dev/null || echo '|🌐')"
    server_country="${geo_info%%|*}"
    server_flag="${geo_info#*|}"
    [[ -n "$server_flag" ]] || server_flag="🌐"

    tmp="$(mktemp "${AUTOXRAY_ETC}/.state.tmp.XXXXXX")" || return 1

    if ! jq -n \
        --arg mode "$mode" \
        --arg domain "$domain" \
        --arg server_country "$server_country" \
        --arg server_flag "$server_flag" \
        --arg xray_version "$AUTOXRAY_XRAY_PIN" \
        --arg fp "$fingerprint" \
        --arg routing "$routing_preset" \
        --arg xhttp_path "$xhttp_path" \
        --arg enc_path "$enc_path" \
        --arg reality_xhttp_path "$reality_xhttp_path" \
        --arg uuid "$default_uuid" \
        --arg hy2 "$default_hy2" \
        --arg sub "$default_sub" \
        '{
            schema_version: 1,
            mode: $mode,
            domain: $domain,
            server_country: $server_country,
            server_flag: $server_flag,
            xray_version: $xray_version,
            fingerprint: $fp,
            routing_preset: $routing,
            protocols: {
                vless_xhttp: {
                    enabled: true,
                    path: $xhttp_path,
                    enc_enabled: false,
                    enc_path: $enc_path,
                    encryption: "none",
                    decryption: "none"
                },
                vless_vision: {
                    enabled: true,
                    fragment_profile: true
                },
                hysteria2: {
                    enabled: true
                },
                vless_reality: {
                    enabled: false,
                    mode: "dual_sni",
                    local_target: true,
                    sni: "",
                    target: "",
                    xhttp_path: $reality_xhttp_path,
                    private_key: "",
                    public_key: "",
                    short_id: "",
                    mldsa65_seed: "",
                    mldsa65_verify: ""
                }
            },
            users: [
                {
                    name: "default",
                    uuid: $uuid,
                    hy2_auth: $hy2,
                    sub_path: $sub
                }
            ],
            addons: {
                warp: {
                    enabled: false,
                    type: "wireguard",
                    domains: [
                        "geosite:openai",
                        "geosite:anthropic",
                        "geosite:google-gemini"
                    ],
                    wg: {
                        private_key: "",
                        peer_public_key: "bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=",
                        v4_address: "",
                        v6_address: "",
                        reserved: [0, 0, 0],
                        endpoint: "engage.cloudflareclient.com:2408"
                    }
                },
                telemt: {
                    enabled: false,
                    socks_user: "",
                    socks_pass: "",
                    secret: ""
                },
                geodata_auto_update: {
                    enabled: true,
                    source: "loyalsoldier"
                }
            },
            bridge_nodes: []
        }' > "$tmp"; then
        rm -f "$tmp"
        log_err "state_init: ошибка формирования state.json через jq."
        return 1
    fi

    if ! validate_json_file "$tmp"; then
        rm -f "$tmp"
        return 1
    fi

    atomic_write "$AUTOXRAY_STATE_FILE" "$tmp" "600" "root:root" || return 1
    return 0
}

state_get() {
    local expr="$1"
    if ! state_exists; then
        log_err "Файл состояния не найден: ${AUTOXRAY_STATE_FILE}"
        return 1
    fi
    jq "$expr" "$AUTOXRAY_STATE_FILE"
}

state_get_raw() {
    local expr="$1"
    if ! state_exists; then
        return 1
    fi
    jq -r "$expr" "$AUTOXRAY_STATE_FILE"
}

state_set() {
    local filter="$1"
    shift

    if ! state_exists; then
        log_err "Файл состояния не найден: ${AUTOXRAY_STATE_FILE}"
        return 1
    fi

    local tmp
    tmp="$(mktemp "${AUTOXRAY_ETC}/.state.tmp.XXXXXX")" || return 1

    if ! jq "$@" "$filter" "$AUTOXRAY_STATE_FILE" > "$tmp"; then
        rm -f "$tmp"
        log_err "state_set: ошибка выполнения jq фильтра: ${filter}"
        return 1
    fi

    if ! validate_json_file "$tmp"; then
        rm -f "$tmp"
        return 1
    fi

    atomic_write "$AUTOXRAY_STATE_FILE" "$tmp" "600" "root:root" || return 1
    return 0
}

state_user_count() {
    state_get_raw '.users | length // 0' 2>/dev/null || echo "0"
}

state_user_add() {
    local name="$1"
    if [[ -z "$name" ]]; then
        log_err "Имя пользователя не может быть пустым."
        return 1
    fi

    if [[ ! "$name" =~ ^[A-Za-z0-9._-]+$ ]]; then
        log_err "Имя пользователя может содержать только латиницу, цифры, '.', '_' и '-'."
        return 1
    fi

    local exists
    exists="$(jq -r --arg n "$name" 'any(.users[]?; .name == $n)' "$AUTOXRAY_STATE_FILE" 2>/dev/null || echo "false")"
    if [[ "$exists" == "true" ]]; then
        log_err "Пользователь с именем '${name}' уже существует."
        return 1
    fi

    local uuid hy2 sub
    uuid="$(gen_uuid)" || return 1
    hy2="$(gen_hy2_password)" || return 1
    sub="$(gen_random_str 20 'A-Za-z0-9')" || return 1

    # Гарантируем уникальность sub_path
    while [[ "$(jq -r --arg s "$sub" 'any(.users[]?; .sub_path == $s)' "$AUTOXRAY_STATE_FILE" 2>/dev/null || echo "false")" == "true" ]]; do
        sub="$(gen_random_str 20 'A-Za-z0-9')" || return 1
    done

    state_set '.users += [{name: $n, uuid: $u, hy2_auth: $h, sub_path: $s}]' \
        --arg n "$name" --arg u "$uuid" --arg h "$hy2" --arg s "$sub" || return 1

    log_ok "Пользователь '${name}' добавлен (sub_path: ${sub})."
    return 0
}

state_user_remove() {
    local name="$1"
    if [[ -z "$name" ]]; then
        log_err "Укажите имя пользователя для удаления."
        return 1
    fi

    local count
    count="$(state_user_count)"
    if [[ "$count" -le 1 ]]; then
        log_err "Нельзя удалить последнего пользователя."
        return 1
    fi

    local exists
    exists="$(jq -r --arg n "$name" 'any(.users[]?; .name == $n)' "$AUTOXRAY_STATE_FILE" 2>/dev/null || echo "false")"
    if [[ "$exists" != "true" ]]; then
        log_err "Пользователь '${name}' не найден."
        return 1
    fi

    state_set 'del(.users[] | select(.name == $n))' --arg n "$name" || return 1
    log_ok "Пользователь '${name}' удалён."
    return 0
}

state_user_get() {
    local idx="$1"
    local field="$2"
    if ! state_exists; then
        return 1
    fi
    if [[ ! "$idx" =~ ^[0-9]+$ || -z "$field" ]]; then
        return 1
    fi
    jq -r --argjson i "$idx" --arg f "$field" '.users[$i][$f] // empty' "$AUTOXRAY_STATE_FILE"
}

state_bridge_clear() {
    state_set '.bridge_nodes = []'
}

state_bridge_add_node() {
    local node_json="$1"
    if [[ -z "$node_json" ]]; then
        log_err "state_bridge_add_node: пустой JSON узла."
        return 1
    fi
    if ! printf '%s' "$node_json" | jq empty >/dev/null 2>&1; then
        log_err "state_bridge_add_node: невалидный JSON узла."
        return 1
    fi
    state_set '.bridge_nodes += [$node]' --argjson node "$node_json"
}

state_bridge_count() {
    state_get_raw '.bridge_nodes | length // 0' 2>/dev/null || echo "0"
}

state_migrate_legacy() {
    local domain="$1"
    if [[ -z "$domain" ]]; then
        log_err "state_migrate_legacy: домен обязателен."
        return 1
    fi

    if state_exists; then
        log_info "Файл состояния ${AUTOXRAY_STATE_FILE} уже существует — миграция не требуется."
        return 0
    fi

    local web_path="/var/www/${domain}"
    local legacy_sub_json="" legacy_sub_path=""
    if [[ -d "$web_path" ]]; then
        local f
        for f in "$web_path"/*.json; do
            [[ -f "$f" ]] || continue
            if [[ -f "${f%.json}.html" ]] || grep -q '"outbounds"' "$f" 2>/dev/null; then
                legacy_sub_json="$f"
                break
            fi
            [[ -z "$legacy_sub_json" ]] && legacy_sub_json="$f"
        done
    fi

    if [[ -n "$legacy_sub_json" ]]; then
        legacy_sub_path="$(basename "$legacy_sub_json" .json)"
    fi

    local legacy_uuid="" legacy_hy2="" legacy_xhttp_path="" legacy_fp="" legacy_mode="server"
    if [[ -s "$XRAY_CONFIG_FILE" ]] && jq empty "$XRAY_CONFIG_FILE" >/dev/null 2>&1; then
        if jq -e 'any(.inbounds[]?; (.tag // "") | startswith("RUbrEU"))' "$XRAY_CONFIG_FILE" >/dev/null 2>&1; then
            legacy_mode="bridge-xray"
        fi

        legacy_uuid="$(jq -r '
            [.inbounds[]? | select(.protocol == "vless") | .settings.clients[]?.id // empty] | .[0] // empty
        ' "$XRAY_CONFIG_FILE" 2>/dev/null || true)"

        legacy_hy2="$(jq -r '
            [.inbounds[]? | select(.protocol == "hysteria") | .settings.clients[]?.auth // empty] | .[0] // empty
        ' "$XRAY_CONFIG_FILE" 2>/dev/null || true)"

        legacy_xhttp_path="$(jq -r '
            [.inbounds[]? | select(.streamSettings.network == "xhttp") | .streamSettings.xhttpSettings.path // empty] | .[0] // empty
        ' "$XRAY_CONFIG_FILE" 2>/dev/null || true)"
        legacy_xhttp_path="${legacy_xhttp_path#/}"
    fi

    if [[ -n "$legacy_sub_json" ]] && jq empty "$legacy_sub_json" >/dev/null 2>&1; then
        legacy_fp="$(jq -r '
            [if type == "array" then .[] else . end | .outbounds[]?.streamSettings.tlsSettings.fingerprint // empty] | .[0] // empty
        ' "$legacy_sub_json" 2>/dev/null || true)"
    fi

    if [[ -z "$legacy_sub_path" && -z "$legacy_uuid" ]]; then
        log_info "Предыдущая установка AutoXray для ${domain} не обнаружена."
        return 1
    fi

    [[ -n "$legacy_fp" ]] || legacy_fp="firefox"
    state_init "$legacy_mode" "$domain" "$legacy_fp" "ru" || return 1

    if [[ -n "$legacy_sub_path" ]]; then
        state_set '.users[0].sub_path = $s' --arg s "$legacy_sub_path" || return 1
    fi
    if [[ -n "$legacy_uuid" ]]; then
        state_set '.users[0].uuid = $u' --arg u "$legacy_uuid" || return 1
    fi
    if [[ -n "$legacy_hy2" ]]; then
        state_set '.users[0].hy2_auth = $h' --arg h "$legacy_hy2" || return 1
        if [[ "${#legacy_hy2}" -lt 24 ]]; then
            log_warn "Импортирован короткий пароль Hysteria2 из старой установки. Рекомендуется перегенерировать его в меню протоколов."
        fi
    fi
    if [[ -n "$legacy_xhttp_path" ]]; then
        state_set '.protocols.vless_xhttp.path = $p' --arg p "$legacy_xhttp_path" || return 1
    fi

    log_ok "Миграция завершена: режим=${legacy_mode}, домен=${domain}, sub_path=${legacy_sub_path:-сгенерирован}."
    return 0
}

state_ensure_server_geo() {
    if ! state_exists; then
        return 1
    fi

    local cc flag
    cc="$(state_get_raw '.server_country // empty' 2>/dev/null || true)"
    flag="$(state_get_raw '.server_flag // empty' 2>/dev/null || true)"

    if [[ "$cc" =~ ^[A-Z]{2}$ && -n "$flag" ]]; then
        return 0
    fi

    local geo_info
    geo_info="$(detect_server_country 2>/dev/null || echo '|🌐')"
    cc="${geo_info%%|*}"
    flag="${geo_info#*|}"
    [[ -n "$flag" ]] || flag="🌐"

    state_set '.server_country = $cc | .server_flag = $flag' \
        --arg cc "$cc" --arg flag "$flag" >/dev/null 2>&1 || true
    return 0
}

state_get_server_tag() {
    state_ensure_server_geo >/dev/null 2>&1 || true
    local cc flag
    cc="$(state_get_raw '.server_country // empty' 2>/dev/null || true)"
    flag="$(state_get_raw '.server_flag // empty' 2>/dev/null || true)"
    [[ -n "$flag" ]] || flag="🌐"

    if [[ "$cc" =~ ^[A-Z]{2}$ ]]; then
        printf '%s %s' "$flag" "$cc"
    else
        printf '%s' "$flag"
    fi
}
