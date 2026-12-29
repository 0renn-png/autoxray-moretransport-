#!/bin/bash
# AutoXray v2 — Установка и генерация конфигурации Caddy (режим Caddy Bridge)

[[ -n "${_AUTOXRAY_CADDY_LOADED:-}" ]] && return 0
_AUTOXRAY_CADDY_LOADED=1

_AUTOXRAY_CADDY_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -n "${_AUTOXRAY_COMMON_LOADED:-}" ]] || source "$_AUTOXRAY_CADDY_LIB_DIR/common.sh"
[[ -n "${_AUTOXRAY_VALIDATE_LOADED:-}" ]] || source "$_AUTOXRAY_CADDY_LIB_DIR/validate.sh"
[[ -n "${_AUTOXRAY_STATE_LOADED:-}" ]] || source "$_AUTOXRAY_CADDY_LIB_DIR/state.sh"
[[ -n "${_AUTOXRAY_DECOY_LOADED:-}" ]] || source "$_AUTOXRAY_CADDY_LIB_DIR/decoy.sh"

_AUTOXRAY_CADDY_HAPP_ROUTING_DEFAULT='happ://routing/onadd/eyJOYW1lIjoiYXV0b1hSQVkiLCJHbG9iYWxQcm94eSI6InRydWUiLCJSb3V0ZU9yZGVyIjoiYmxvY2stcHJveHktZGlyZWN0IiwiUmVtb3RlRE5TVHlwZSI6IkRvSCIsIlJlbW90ZUROU0RvbWFpbiI6Imh0dHBzOi8vZG5zLmdvb2dsZS9kbnMtcXVlcnkiLCJSZW1vdGVETlNJUCI6IjguOC40LjQiLCJEb21lc3RpY0ROU1R5cGUiOiJEb0giLCJEb21lc3RpY0ROU0RvbWFpbiI6Imh0dHBzOi8vY29tbW9uLmRvdC5kbnMueWFuZGV4Lm5ldC9kbnMtcXVlcnkiLCJEb21lc3RpY0ROU0lQIjoiNzcuODguOC44IiwiR2VvaXB1cmwiOiJodHRwczovL2Nkbi5qc2RlbGl2ci5uZXQvZ2gvTG95YWxzb2xkaWVyL3YycmF5LXJ1bGVzLWRhdEByZWxlYXNlL2dlb2lwLmRhdCIsIkdlb3NpdGV1cmwiOiJodHRwczovL2Nkbi5qc2RlbGl2ci5uZXQvZ2gvTG95YWxzb2xkaWVyL3YycmF5LXJ1bGVzLWRhdEByZWxlYXNlL2dlb3NpdGUuZGF0IiwiTGFzdFVwZGF0ZWQiOiIxNzc1MjA2MTA4IiwiRG5zSG9zdHMiOnt9LCJEaXJlY3RTaXRlcyI6WyJnZW9zaXRlOmNhdGVnb3J5LXJ1IiwiZ2Vvc2l0ZTpwcml2YXRlIl0sIkRpcmVjdElwIjpbImdlb2lwOnByaXZhdGUiLCJnZW9pcDpydSJdLCJQcm94eVNpdGVzIjpbXSwiUHJveHlJcCI6W10sIkJsb2NrU2l0ZXMiOlsiZ2Vvc2l0ZTpjYXRlZ29yeS1hZHMiXSwiQmxvY2tJcCI6W10sIkRvbWFpblN0cmF0ZWd5IjoiSVBJZk5vbk1hdGNoIiwiRmFrZUROUyI6ImZhbHNlIiwiVXNlQ2h1bmtGaWxlcyI6ImZhbHNlIn0'

_caddy_json_escape() {
    local s="$1"
    if command -v jq >/dev/null 2>&1; then
        jq -rn --arg v "$s" '$v | @json' | sed 's/^"//; s/"$//'
    else
        printf '%s' "$s" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
    fi
}

# Установка официального Caddy из репозитория Cloudsmith + systemd drop-in
caddy_install() {
    local os_id="${OS_ID:-}"
    if [[ -z "$os_id" ]]; then
        # shellcheck disable=SC1091
        . /etc/os-release 2>/dev/null || true
        os_id="${ID:-debian}"
    fi

    local srv
    for srv in nginx apache2; do
        if systemctl is-active --quiet "$srv" 2>/dev/null; then
            log_warn "Останавливаем и отключаем конфликтующий сервис ${srv}..."
            systemctl stop "$srv" 2>/dev/null || true
            systemctl disable "$srv" 2>/dev/null || true
        fi
    done

    local keyring_pkg="debian-archive-keyring"
    [[ "$os_id" == "ubuntu" ]] && keyring_pkg="ubuntu-keyring"

    export DEBIAN_FRONTEND=noninteractive
    log_info "Установка Caddy и зависимостей..."
    run_logged "Обновление индекса apt" apt-get update -qq || return 1
    run_logged "Установка пакетов для репозитория Caddy" \
        apt-get install -y -qq debian-keyring "$keyring_pkg" apt-transport-https curl gnupg2 || return 1

    local tmp_key
    tmp_key="$(mktemp)"
    if ! curl -fsSL 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' -o "$tmp_key" \
        || ! gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg "$tmp_key"; then
        rm -f "$tmp_key"
        log_err "Ошибка загрузки GPG-ключа Caddy!"
        return 1
    fi
    rm -f "$tmp_key"

    if ! curl -fsSL 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' -o /etc/apt/sources.list.d/caddy-stable.list; then
        log_err "Ошибка добавления репозитория Caddy!"
        return 1
    fi

    chmod 644 /usr/share/keyrings/caddy-stable-archive-keyring.gpg /etc/apt/sources.list.d/caddy-stable.list

    run_logged "Обновление индекса apt (caddy)" apt-get update -qq || return 1
    run_logged "Установка пакета caddy" apt-get install -y -qq caddy || {
        log_err "Ошибка установки Caddy!"
        return 1
    }

    local caddy_mem_mb
    caddy_mem_mb="$(calc_go_memlimit_mb 220 80)"

    ensure_dir /etc/systemd/system/caddy.service.d 755 root:root
    cat <<EOF > /etc/systemd/system/caddy.service.d/override.conf
[Service]
Restart=on-failure
RestartSec=3
LimitNOFILE=1048576
Environment="GOMEMLIMIT=${caddy_mem_mb}MiB"
EOF
    systemctl daemon-reload
    systemctl enable --now cron >/dev/null 2>&1 || true

    log_ok "Caddy установлен (GOMEMLIMIT: ${caddy_mem_mb}MiB)."
    return 0
}

# Генерация /etc/caddy/Caddyfile, форматирование, валидация и проверка TLS
caddy_generate_and_apply() {
    local domain web_ui node_count user_count
    domain="$(state_get_raw '.domain // ""')"
    web_ui="$(state_get_raw 'if .addons.caddy_web_ui == false then "false" else "true" end')"
    node_count="$(state_bridge_count)"
    user_count="$(state_user_count)"

    if [[ -z "$domain" ]]; then
        log_err "caddy_generate_and_apply: домен не задан в state.json."
        return 1
    fi

    local rand_auth auth_code auth_msg auth_code_esc auth_msg_esc
    rand_auth="$(decoy_random_auth_variant)"
    auth_code="${rand_auth%%|*}"
    auth_msg="${rand_auth#*|}"
    auth_code_esc="$(_caddy_json_escape "$auth_code")"
    auth_msg_esc="$(_caddy_json_escape "$auth_msg")"

    # --- Per-user обработчики подписок ---
    local geo_tag profile_title_b64
    geo_tag="$(state_get_server_tag)"
    profile_title_b64="$(printf '%s' "${geo_tag} AutoXray" | base64 -w 0 2>/dev/null || printf '%s' "${geo_tag} AutoXray" | base64 | tr -d '\r\n')"
    [[ -n "$profile_title_b64" ]] || profile_title_b64="YXV0b1hSQVk="

    local user_handlers="" i sub_path
    for (( i=0; i<user_count; i++ )); do
        sub_path="$(state_user_get "$i" "sub_path")"
        [[ -n "$sub_path" ]] || continue

        user_handlers+=$(cat <<EOF

    @happJson${i} path /${sub_path}.json
    handle @happJson${i} {
        header {
            profile-title "base64:${profile_title_b64}"
            routing "${_AUTOXRAY_CADDY_HAPP_ROUTING_DEFAULT}"
            socks-auth-mode "auto"
            http-auth-mode "auto"
            routing-enable "0"
            Content-Type "application/json; charset=utf-8"
            Cache-Control "no-store, no-cache, must-revalidate"
            Referrer-Policy "no-referrer"
            X-Content-Type-Options "nosniff"
            defer
        }
        file_server
    }

    @subTxt${i} path /${sub_path}.txt
    handle @subTxt${i} {
        header {
            profile-title "base64:${profile_title_b64}"
            Content-Type "text/plain; charset=utf-8"
            Cache-Control "no-store, no-cache, must-revalidate"
            Referrer-Policy "no-referrer"
            X-Content-Type-Options "nosniff"
            defer
        }
        file_server
    }
EOF
)
        if [[ "$web_ui" != "false" ]]; then
            user_handlers+=$(cat <<EOF

    @subHtml${i} path /${sub_path}.html
    handle @subHtml${i} {
        header {
            Cache-Control "no-store, no-cache, must-revalidate"
            Referrer-Policy "no-referrer"
            X-Content-Type-Options "nosniff"
            defer
        }
        file_server
    }
EOF
)
        fi
    done

    # --- Reverse-proxy обработчики для XHTTP нод (с дедупликацией путей) ---
    local caddy_handlers=""
    local -A seen_paths=()
    local node_json node_addr node_port node_sni node_path bridge_path strip_prefix_directive upstream_addr

    for (( i=0; i<node_count; i++ )); do
        node_json="$(state_get ".bridge_nodes[${i}]")"
        node_addr="$(printf '%s' "$node_json" | jq -r '.address // ""')"
        node_port="$(printf '%s' "$node_json" | jq -r '.port // 443')"
        node_sni="$(printf '%s' "$node_json" | jq -r 'if (.sni // "") != "" then .sni else (.address // "") end')"
        node_path="$(printf '%s' "$node_json" | jq -r 'if (.path // "") != "" then .path else "/" end')"

        [[ -n "$node_addr" ]] || continue
        [[ "$node_path" == /* ]] || node_path="/${node_path}"

        bridge_path="$node_path"
        strip_prefix_directive=""

        if (( node_count > 1 )); then
            if [[ -n "${seen_paths[$node_path]:-}" || "$node_path" == "/" ]]; then
                bridge_path="/n$((i + 1))${node_path%/}"
                strip_prefix_directive="        uri strip_prefix /n$((i + 1))"
            fi
            seen_paths["$node_path"]=1
        fi

        # Корректное оформление IPv6-адреса в URL upstream
        upstream_addr="$node_addr"
        if [[ "$upstream_addr" == *:* && "$upstream_addr" != \[*\] ]]; then
            upstream_addr="[${upstream_addr}]"
        fi

        caddy_handlers+=$(cat <<EOF

    handle ${bridge_path}* {
${strip_prefix_directive}
        reverse_proxy https://${upstream_addr}:${node_port} {
            header_up Host ${node_sni}
            transport http {
                tls
                tls_server_name ${node_sni}
                compression off
            }
            flush_interval -1
        }
    }
EOF
)
    done

    local tmp_caddy
    tmp_caddy="$(mktemp)"

    cat <<EOF > "$tmp_caddy"
{
    log {
        exclude http.handlers.reverse_proxy
        level ERROR
    }
}

http://${domain} {
    redir https://{host} permanent
}

${domain}:443 {
    log {
        output discard
    }

    root * /var/www/${domain}

    @authPost {
        path /api/v1/authenticate*
        method POST
    }
    handle @authPost {
        header {
            Content-Type "application/json"
            Set-Cookie "X-Auth-Token={http.request.uuid}; Path=/; HttpOnly; Secure; SameSite=Lax"
            X-Content-Type-Options "nosniff"
            Cache-Control "no-store, no-cache, must-revalidate"
        }
        respond \`{"success":false,"code":"${auth_code_esc}","message":"${auth_msg_esc}","request_id":"{http.request.uuid}"}\` 401
    }

    @authOther path /api/v1/authenticate*
    handle @authOther {
        respond 403
    }
${user_handlers}
${caddy_handlers}

    handle {
        file_server
    }
}
EOF

    log_info "Форматирование и валидация Caddyfile..."
    if ! caddy fmt --overwrite "$tmp_caddy"; then
        rm -f "$tmp_caddy"
        log_err "Ошибка форматирования Caddyfile!"
        return 1
    fi

    if ! safe_apply_and_restart caddy "$CADDY_CONF" "$tmp_caddy" validate_caddy_config 644 root:root; then
        rm -f "$tmp_caddy"
        log_err "Не удалось применить Caddyfile."
        return 1
    fi

    systemctl enable caddy >/dev/null 2>&1 || true

    log_info "Ожидание выпуска и проверки TLS-сертификата от Caddy..."
    local cert_ready=false attempt
    for attempt in $(seq 1 20); do
        if curl -sSI --resolve "${domain}:443:127.0.0.1" "https://${domain}" >/dev/null 2>&1; then
            cert_ready=true
            break
        fi
        sleep 2
    done

    if [[ "$cert_ready" != "true" ]]; then
        log_err "Не удалось проверить TLS-сертификат Caddy для ${domain}!"
        journalctl -u caddy --no-pager -n 25 2>/dev/null | grep -iE 'tls|certificate|error|acme' || true
        return 1
    fi

    log_ok "Конфигурация Caddy применена, TLS-сертификат активен."
    return 0
}
