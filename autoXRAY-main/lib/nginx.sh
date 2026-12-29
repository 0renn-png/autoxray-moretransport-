#!/bin/bash
# AutoXray v2 — Конфигурация Nginx (stream ssl_preread на TCP 443 + HTTP/gRPC)

[[ -n "${_AUTOXRAY_NGINX_LOADED:-}" ]] && return 0
_AUTOXRAY_NGINX_LOADED=1

_AUTOXRAY_NGINX_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -n "${_AUTOXRAY_COMMON_LOADED:-}" ]] || source "$_AUTOXRAY_NGINX_LIB_DIR/common.sh"
[[ -n "${_AUTOXRAY_VALIDATE_LOADED:-}" ]] || source "$_AUTOXRAY_NGINX_LIB_DIR/validate.sh"
[[ -n "${_AUTOXRAY_STATE_LOADED:-}" ]] || source "$_AUTOXRAY_NGINX_LIB_DIR/state.sh"
[[ -n "${_AUTOXRAY_TLS_LOADED:-}" ]] || source "$_AUTOXRAY_NGINX_LIB_DIR/tls.sh"
[[ -n "${_AUTOXRAY_DECOY_LOADED:-}" ]] || source "$_AUTOXRAY_NGINX_LIB_DIR/decoy.sh"

_AUTOXRAY_HAPP_ROUTING_DEFAULT='happ://routing/onadd/eyJOYW1lIjoiYXV0b1hSQVkiLCJHbG9iYWxQcm94eSI6InRydWUiLCJSb3V0ZU9yZGVyIjoiYmxvY2stcHJveHktZGlyZWN0IiwiUmVtb3RlRE5TVHlwZSI6IkRvSCIsIlJlbW90ZUROU0RvbWFpbiI6Imh0dHBzOi8vZG5zLmdvb2dsZS9kbnMtcXVlcnkiLCJSZW1vdGVETlNJUCI6IjguOC40LjQiLCJEb21lc3RpY0ROU1R5cGUiOiJEb0giLCJEb21lc3RpY0ROU0RvbWFpbiI6Imh0dHBzOi8vY29tbW9uLmRvdC5kbnMueWFuZGV4Lm5ldC9kbnMtcXVlcnkiLCJEb21lc3RpY0ROU0lQIjoiNzcuODguOC44IiwiR2VvaXB1cmwiOiJodHRwczovL2Nkbi5qc2RlbGl2ci5uZXQvZ2gvTG95YWxzb2xkaWVyL3YycmF5LXJ1bGVzLWRhdEByZWxlYXNlL2dlb2lwLmRhdCIsIkdlb3NpdGV1cmwiOiJodHRwczovL2Nkbi5qc2RlbGl2ci5uZXQvZ2gvTG95YWxzb2xkaWVyL3YycmF5LXJ1bGVzLWRhdEByZWxlYXNlL2dlb3NpdGUuZGF0IiwiTGFzdFVwZGF0ZWQiOiIxNzc1MjA2MTA4IiwiRG5zSG9zdHMiOnt9LCJEaXJlY3RTaXRlcyI6WyJnZW9zaXRlOmNhdGVnb3J5LXJ1IiwiZ2Vvc2l0ZTpwcml2YXRlIl0sIkRpcmVjdElwIjpbImdlb2lwOnByaXZhdGUiLCJnZW9pcDpydSJdLCJQcm94eVNpdGVzIjpbXSwiUHJveHlJcCI6W10sIkJsb2NrU2l0ZXMiOlsiZ2Vvc2l0ZTpjYXRlZ29yeS1hZHMiXSwiQmxvY2tJcCI6W10sIkRvbWFpblN0cmF0ZWd5IjoiSVBJZk5vbk1hdGNoIiwiRmFrZUROUyI6ImZhbHNlIiwiVXNlQ2h1bmtGaWxlcyI6ImZhbHNlIn0'

# Определение пользователя Nginx (nginx на nginx.org, www-data на Debian)
_nginx_detect_user() {
    if id -u nginx >/dev/null 2>&1; then
        echo "nginx"
    elif id -u www-data >/dev/null 2>&1; then
        echo "www-data"
    else
        echo "nobody"
    fi
}

# Проверка наличия ngx_stream_module (встроенного или динамического .so)
_nginx_stream_module_directive() {
    if ! command -v nginx >/dev/null 2>&1; then
        return 1
    fi

    local ver_out
    ver_out="$(nginx -V 2>&1)"

    if echo "$ver_out" | grep -q -- '--with-stream\b'; then
        if ! echo "$ver_out" | grep -q -- '--with-stream=dynamic'; then
            # Модуль встроен статически
            echo ""
            return 0
        fi
    fi

    local so_path
    for so_path in \
        /usr/lib/nginx/modules/ngx_stream_module.so \
        /etc/nginx/modules/ngx_stream_module.so \
        /usr/lib64/nginx/modules/ngx_stream_module.so; do
        if [[ -f "$so_path" ]]; then
            echo "load_module ${so_path};"
            return 0
        fi
    done

    return 1
}

# Безопасное экранирование строки для вставки внутрь JSON-литерала в конфиге Nginx/Caddy
_nginx_json_escape() {
    local s="$1"
    if command -v jq >/dev/null 2>&1; then
        jq -rn --arg v "$s" '$v | @json' | sed 's/^"//; s/"$//'
    else
        printf '%s' "$s" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e "s/'/\\\\'/g"
    fi
}

# Установка официального Nginx (nginx.org) + systemd drop-in + группа сертификатов
nginx_install() {
    local os_id="${OS_ID:-}"
    local os_codename="${OS_CODENAME:-}"

    if [[ -z "$os_id" || -z "$os_codename" ]]; then
        # shellcheck disable=SC1091
        . /etc/os-release 2>/dev/null || true
        os_id="${ID:-debian}"
        os_codename="${VERSION_CODENAME:-bookworm}"
    fi

    local keyring_pkg="debian-archive-keyring"
    [[ "$os_id" == "ubuntu" ]] && keyring_pkg="ubuntu-keyring"

    log_info "Подготовка официального репозитория Nginx для ${os_id} (${os_codename})..."

    export DEBIAN_FRONTEND=noninteractive
    run_logged "Обновление списков apt и установка зависимостей Nginx" \
        apt-get update -qq || return 1
    run_logged "Установка утилит для репозитория Nginx" \
        apt-get install -y -qq curl gnupg2 ca-certificates lsb-release "$keyring_pkg" cron || return 1

    if ! curl -fsSL https://nginx.org/keys/nginx_signing.key | gpg --dearmor --yes \
        -o /usr/share/keyrings/nginx-archive-keyring.gpg; then
        log_err "Ошибка загрузки GPG-ключа nginx.org!"
        return 1
    fi
    chmod 644 /usr/share/keyrings/nginx-archive-keyring.gpg

    printf 'deb [signed-by=/usr/share/keyrings/nginx-archive-keyring.gpg] https://nginx.org/packages/%s %s nginx\n' \
        "$os_id" "$os_codename" > /etc/apt/sources.list.d/nginx.list

    cat <<'EOF' > /etc/apt/preferences.d/99nginx
Package: *
Pin: origin nginx.org
Pin: release o=nginx
Pin-Priority: 900
EOF

    run_logged "Обновление индекса apt (nginx.org)" apt-get update -qq || return 1
    run_logged "Установка пакета nginx" apt-get install -y -qq nginx || {
        log_err "Ошибка установки Nginx!"
        return 1
    }

    # Проверка доступности ngx_stream_module
    if ! _nginx_stream_module_directive >/dev/null; then
        log_warn "ngx_stream_module не обнаружен, пробуем доустановить динамический модуль..."
        apt-get install -y -qq nginx-module-stream >/dev/null 2>&1 || \
            apt-get install -y -qq libnginx-mod-stream >/dev/null 2>&1 || true
        if ! _nginx_stream_module_directive >/dev/null; then
            log_err "Не найден ngx_stream_module! TCP 443 multiplexing (stream ssl_preread) невозможен."
            return 1
        fi
    fi

    # Systemd drop-in: автоперезапуск, лимит NOFILE и очистка устаревшего сокета
    ensure_dir /etc/systemd/system/nginx.service.d 755 root:root
    cat <<'EOF' > /etc/systemd/system/nginx.service.d/override.conf
[Service]
Restart=on-failure
RestartSec=3
LimitNOFILE=1048576
ExecStartPre=-/bin/rm -f /dev/shm/nginx.sock
EOF
    systemctl daemon-reload

    # Настройка группы доступа к сертификатам (privkey.pem с правами 640)
    tls_setup_cert_group || return 1
    tls_add_user_to_cert_group nginx
    if id -u www-data >/dev/null 2>&1; then
        tls_add_user_to_cert_group www-data
    fi

    systemctl enable --now nginx >/dev/null 2>&1 || log_warn "Не удалось сразу запустить nginx (будет запущен после генерации конфига)."
    systemctl enable --now cron >/dev/null 2>&1 || true

    log_ok "Nginx установлен и настроен."
    return 0
}

# Временный конфиг HTTP-01 на порту 80 для выпуска TLS-сертификата через acme.sh
nginx_write_acme_bootstrap() {
    local domain="$1"
    if [[ -z "$domain" ]]; then
        log_err "nginx_write_acme_bootstrap: не указан домен."
        return 1
    fi

    ensure_dir /var/www/html 755 root:root

    local ipv6_listen=""
    if ipv6_enabled; then
        ipv6_listen="    listen [::]:80 default_server;"
    fi

    local tmp_conf rb_conf=""
    tmp_conf="$(mktemp)"

    cat <<EOF > "$tmp_conf"
server {
    listen 80 default_server;
${ipv6_listen}
    server_name _;

    location /.well-known/acme-challenge/ {
        root /var/www/html;
        allow all;
    }

    location / {
        return 301 https://\$host\$request_uri;
    }
}
EOF

    if [[ -f "$NGINX_SITE_CONF" ]]; then
        backup_file "$NGINX_SITE_CONF" >/dev/null 2>&1 || true
        rb_conf="$(mktemp)"
        cp -a "$NGINX_SITE_CONF" "$rb_conf"
    fi

    if ! atomic_write "$NGINX_SITE_CONF" "$tmp_conf" 644 root:root; then
        rm -f "$tmp_conf" "${rb_conf:-}"
        log_err "Не удалось записать временный ACME-конфиг Nginx."
        return 1
    fi

    if ! validate_nginx_config; then
        log_err "Временный ACME-конфиг Nginx не прошёл проверку nginx -t, выполняю откат."
        if [[ -n "$rb_conf" && -f "$rb_conf" ]]; then
            cp -a "$rb_conf" "$NGINX_SITE_CONF"
            rm -f "$rb_conf"
        else
            rm -f "$NGINX_SITE_CONF"
        fi
        return 1
    fi

    rm -f "${rb_conf:-}"
    systemctl reload-or-restart nginx || {
        log_err "Не удалось перезагрузить Nginx для ACME HTTP-01."
        return 1
    }

    log_ok "Временный ACME HTTP-01 конфиг Nginx активирован для ${domain}."
    return 0
}

# Генерация /etc/nginx/nginx.conf (stream ssl_preread) и /etc/nginx/conf.d/default.conf
nginx_generate_and_apply() {
    local mode domain xhttp_enabled path_xhttp enc_enabled enc_path
    local reality_enabled reality_sni reality_mode reality_local_target
    mode="$(state_get_raw '.mode // "server"')"
    domain="$(state_get_raw '.domain // ""')"
    xhttp_enabled="$(state_get_raw 'if .protocols.vless_xhttp.enabled == false then "false" else "true" end')"
    path_xhttp="$(state_get_raw '.protocols.vless_xhttp.path // ""')"
    path_xhttp="${path_xhttp#/}"
    enc_enabled="$(state_get_raw 'if .protocols.vless_xhttp.enc_enabled == true then "true" else "false" end')"
    enc_path="$(state_get_raw '.protocols.vless_xhttp.enc_path // ""')"
    enc_path="${enc_path#/}"
    reality_enabled="$(state_get_raw 'if .protocols.vless_reality.enabled == true then "true" else "false" end')"
    reality_sni="$(state_get_raw '.protocols.vless_reality.sni // ""')"
    reality_mode="$(state_get_raw 'if (.protocols.vless_reality.mode // "") != "" then .protocols.vless_reality.mode else "dual_sni" end')"
    reality_local_target="$(state_get_raw 'if .protocols.vless_reality.local_target == false then "false" else "true" end')"

    if [[ -z "$domain" ]]; then
        log_err "nginx_generate_and_apply: домен не задан в state.json."
        return 1
    fi

    local stream_load_line=""
    if ! stream_load_line="$(_nginx_stream_module_directive)"; then
        log_err "ngx_stream_module недоступен — невозможно сгенерировать stream-конфиг Nginx."
        return 1
    fi

    local nginx_user
    nginx_user="$(_nginx_detect_user)"

    local ipv6_stream_listen="" ipv6_http_listen=""
    if ipv6_enabled; then
        ipv6_stream_listen="        listen [::]:443 reuseport;"
        ipv6_http_listen="    listen [::]:80;"
    fi

    # --- Сборка map и upstream для Nginx stream (TCP 443) ---
    local stream_map_entries="" stream_upstreams=""
    local reality_case="none"
    local http_server_names="${domain}"

    if [[ "$reality_enabled" == "true" && "$reality_mode" == "self_steal" ]]; then
        reality_case="self_steal"
        stream_map_entries="        ${domain}      xray_reality;
        default       xray_reality;"
        stream_upstreams="    upstream xray_reality {
        server 127.0.0.1:2443;
    }"
    elif [[ "$reality_enabled" == "true" && "$reality_mode" == "dual_sni" && -n "$reality_sni" && "$reality_sni" != "$domain" ]]; then
        if [[ "$reality_local_target" == "true" ]]; then
            reality_case="dual_local"
            http_server_names="${domain} ${reality_sni}"
        else
            reality_case="dual_external"
        fi
        stream_map_entries="        ${domain}      xray_tls_vision;
        ${reality_sni} xray_reality;
        default       xray_tls_vision;"
        stream_upstreams="    upstream xray_tls_vision {
        server 127.0.0.1:1443;
    }
    upstream xray_reality {
        server 127.0.0.1:2443;
    }"
    else
        stream_map_entries="        ${domain}      xray_tls_vision;
        default       xray_tls_vision;"
        stream_upstreams="    upstream xray_tls_vision {
        server 127.0.0.1:1443;
    }"
    fi

    # --- Генерация /etc/nginx/nginx.conf ---
    local tmp_main tmp_site
    tmp_main="$(mktemp)"
    tmp_site="$(mktemp)"

    cat <<EOF > "$tmp_main"
user ${nginx_user};
worker_processes auto;
worker_rlimit_nofile 65535;
error_log /var/log/nginx/error.log notice;
pid /run/nginx.pid;
${stream_load_line}

events {
    worker_connections 16384;
}

http {
    include /etc/nginx/mime.types;
    default_type application/octet-stream;

    server_tokens off;
    access_log off;
    sendfile on;
    tcp_nopush on;
    tcp_nodelay on;
    keepalive_timeout 65;
    types_hash_max_size 2048;

    include /etc/nginx/conf.d/*.conf;
}

stream {
    map_hash_bucket_size 128;

    map \$ssl_preread_server_name \$autoxray_backend {
${stream_map_entries}
    }

${stream_upstreams}

    server {
        listen 443 reuseport;
${ipv6_stream_listen}
        ssl_preread on;
        proxy_protocol on;
        proxy_pass \$autoxray_backend;
    }
}
EOF

    # --- Сборка location для каждого пользователя ---
    local geo_tag profile_title_b64
    geo_tag="$(state_get_server_tag)"
    profile_title_b64="$(printf '%s' "${geo_tag} AutoXray" | base64 -w 0 2>/dev/null || printf '%s' "${geo_tag} AutoXray" | base64 | tr -d '\r\n')"
    [[ -n "$profile_title_b64" ]] || profile_title_b64="YXV0b1hSQVk="

    local user_count user_locations="" i sub_path
    user_count="$(state_user_count)"
    for (( i=0; i<user_count; i++ )); do
        sub_path="$(state_user_get "$i" "sub_path")"
        [[ -n "$sub_path" ]] || continue

        user_locations+=$(cat <<EOF

    location = /${sub_path}.html {
        add_header Cache-Control "no-store, no-cache, must-revalidate" always;
        add_header Referrer-Policy "no-referrer" always;
        add_header X-Content-Type-Options "nosniff" always;
        try_files \$uri =404;
    }

    location = /${sub_path}.json {
        types { }
        default_type "application/json; charset=utf-8";
        add_header profile-title "base64:${profile_title_b64}" always;
        add_header routing "${_AUTOXRAY_HAPP_ROUTING_DEFAULT}" always;
        add_header socks-auth-mode auto always;
        add_header http-auth-mode auto always;
        add_header routing-enable 0 always;
        add_header Cache-Control "no-store, no-cache, must-revalidate" always;
        add_header Referrer-Policy "no-referrer" always;
        add_header X-Content-Type-Options "nosniff" always;
        try_files \$uri =404;
    }

    location = /${sub_path}.txt {
        types { }
        default_type "text/plain; charset=utf-8";
        add_header profile-title "base64:${profile_title_b64}" always;
        add_header Cache-Control "no-store, no-cache, must-revalidate" always;
        add_header Referrer-Policy "no-referrer" always;
        add_header X-Content-Type-Options "nosniff" always;
        try_files \$uri =404;
    }
EOF
)
    done

    # --- XHTTP location (для server и bridge-xray) + параллельный PQ-Enc ---
    local xhttp_location=""
    if [[ ( "$xhttp_enabled" == "true" || "$mode" == "bridge-xray" ) && -n "$path_xhttp" ]]; then
        xhttp_location=$(cat <<EOF

    # XHTTP endpoint (режим stream-up / auto через gRPC)
    location /${path_xhttp} {
        client_max_body_size 0;
        client_body_buffer_size 512k;
        grpc_buffer_size 64k;

        client_body_timeout 120s;
        grpc_read_timeout 180s;
        grpc_send_timeout 180s;
        grpc_socket_keepalive on;

        grpc_set_header Host \$host;
        grpc_set_header X-Real-IP \$remote_addr;
        grpc_set_header X-Forwarded-For \$remote_addr;

        grpc_pass grpc://127.0.0.1:3333;
    }
EOF
)
    fi

    if [[ "$xhttp_enabled" != "false" && "$enc_enabled" == "true" && -n "$enc_path" && "$enc_path" != "$path_xhttp" ]]; then
        xhttp_location+=$(cat <<EOF

    # XHTTP PQ-Enc параллельный endpoint (mlkem768x25519plus)
    location /${enc_path} {
        client_max_body_size 0;
        client_body_buffer_size 512k;
        grpc_buffer_size 64k;

        client_body_timeout 120s;
        grpc_read_timeout 180s;
        grpc_send_timeout 180s;
        grpc_socket_keepalive on;

        grpc_set_header Host \$host;
        grpc_set_header X-Real-IP \$remote_addr;
        grpc_set_header X-Forwarded-For \$remote_addr;

        grpc_pass grpc://127.0.0.1:3334;
    }
EOF
)
    fi

    # --- Фейковый /api/v1/authenticate (всегда для server и bridge-xray) ---
    local rand_auth auth_code auth_msg auth_code_esc auth_msg_esc auth_location
    rand_auth="$(decoy_random_auth_variant)"
    auth_code="${rand_auth%%|*}"
    auth_msg="${rand_auth#*|}"
    auth_code_esc="$(_nginx_json_escape "$auth_code")"
    auth_msg_esc="$(_nginx_json_escape "$auth_msg")"

    auth_location=$(cat <<EOF
    location /api/v1/authenticate {
        limit_except POST {
            deny all;
        }

        default_type application/json;

        add_header Set-Cookie "X-Auth-Token=\$request_id; Path=/; HttpOnly; Secure; SameSite=Lax" always;
        add_header X-Content-Type-Options "nosniff" always;
        add_header Cache-Control "no-store, no-cache, must-revalidate" always;

        return 401 '{"success":false,"code":"${auth_code_esc}","message":"${auth_msg_esc}","request_id":"\$request_id"}';
    }
EOF
)

    # --- Настройка основного listener и опционального REALITY local target (127.0.0.1:9443) ---
    local main_listen_block reality_local_server=""
    if [[ "$reality_case" == "self_steal" ]]; then
        main_listen_block="    listen 127.0.0.1:9443 ssl proxy_protocol;
    http2 on;

    ssl_certificate ${AUTOXRAY_CERT_DIR}/fullchain.pem;
    ssl_certificate_key ${AUTOXRAY_CERT_DIR}/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;

    set_real_ip_from 127.0.0.1;
    real_ip_header proxy_protocol;"
    else
        main_listen_block="    listen unix:/dev/shm/nginx.sock proxy_protocol;
    http2 on;

    set_real_ip_from unix:;
    real_ip_header proxy_protocol;"
    fi

    if [[ "$reality_case" == "dual_local" ]]; then
        local reality_root="/var/www/${reality_sni}"
        [[ -d "$reality_root" ]] || reality_root="/var/www/${domain}"
        reality_local_server=$(cat <<EOF

server {
    listen 127.0.0.1:9443 ssl proxy_protocol;
    http2 on;

    set_real_ip_from 127.0.0.1;
    real_ip_header proxy_protocol;

    server_name ${reality_sni};
    ssl_certificate ${AUTOXRAY_CERT_DIR}/reality/fullchain.pem;
    ssl_certificate_key ${AUTOXRAY_CERT_DIR}/reality/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;

    server_tokens off;
    access_log off;
    error_log /var/log/nginx/error.log crit;

    root ${reality_root};
    index index.html;

${auth_location}

    location / {
        try_files \$uri \$uri/ =404;
    }

    location ~ /\.ht {
        deny all;
    }
}
EOF
)
    fi

    # --- Генерация /etc/nginx/conf.d/default.conf ---
    cat <<EOF > "$tmp_site"
server {
    server_name ${domain};
${main_listen_block}

    server_tokens off;
    access_log off;
    error_log /var/log/nginx/error.log crit;

    root /var/www/${domain};
    index index.html;
${user_locations}
${xhttp_location}

${auth_location}

    location / {
        try_files \$uri \$uri/ =404;
    }

    location ~ /\.ht {
        deny all;
    }
}
${reality_local_server}

server {
    listen 80;
${ipv6_http_listen}
    server_name ${http_server_names};

    location /.well-known/acme-challenge/ {
        root /var/www/html;
    }

    location / {
        return 301 https://\$host\$request_uri;
    }
}
EOF

    # --- Координированный бэкап, применение, валидация и откат ---
    local rb_main="" rb_site=""
    local had_main=false had_site=false

    if [[ -f "$NGINX_MAIN_CONF" ]]; then
        had_main=true
        backup_file "$NGINX_MAIN_CONF" >/dev/null 2>&1 || true
        rb_main="$(mktemp)"
        cp -a "$NGINX_MAIN_CONF" "$rb_main"
    fi
    if [[ -f "$NGINX_SITE_CONF" ]]; then
        had_site=true
        backup_file "$NGINX_SITE_CONF" >/dev/null 2>&1 || true
        rb_site="$(mktemp)"
        cp -a "$NGINX_SITE_CONF" "$rb_site"
    fi

    _nginx_rollback() {
        if [[ "$had_main" == "true" && -n "$rb_main" && -f "$rb_main" ]]; then
            cp -a "$rb_main" "$NGINX_MAIN_CONF"
        elif [[ "$had_main" == "false" ]]; then
            rm -f "$NGINX_MAIN_CONF"
        fi
        if [[ "$had_site" == "true" && -n "$rb_site" && -f "$rb_site" ]]; then
            cp -a "$rb_site" "$NGINX_SITE_CONF"
        elif [[ "$had_site" == "false" ]]; then
            rm -f "$NGINX_SITE_CONF"
        fi
        rm -f "${rb_main:-}" "${rb_site:-}" "$tmp_main" "$tmp_site"
    }

    if ! atomic_write "$NGINX_MAIN_CONF" "$tmp_main" 644 root:root; then
        _nginx_rollback
        unset -f _nginx_rollback
        log_err "Не удалось записать ${NGINX_MAIN_CONF}."
        return 1
    fi

    if ! atomic_write "$NGINX_SITE_CONF" "$tmp_site" 644 root:root; then
        _nginx_rollback
        unset -f _nginx_rollback
        log_err "Не удалось записать ${NGINX_SITE_CONF}."
        return 1
    fi

    if ! validate_nginx_config; then
        log_err "Ошибка проверки конфигурации Nginx (nginx -t). Выполняю откат обоих файлов."
        _nginx_rollback
        unset -f _nginx_rollback
        return 1
    fi

    if ! systemctl restart nginx || ! systemctl is-active --quiet nginx; then
        log_err "Nginx не запустился после обновления конфига. Выполняю откат."
        journalctl -u nginx --no-pager -n 20 2>/dev/null || true
        _nginx_rollback
        unset -f _nginx_rollback
        systemctl restart nginx >/dev/null 2>&1 || true
        return 1
    fi

    unset -f _nginx_rollback
    rm -f "${rb_main:-}" "${rb_site:-}"
    log_ok "Конфигурация Nginx (stream + HTTP/gRPC) успешно применена."
    return 0
}
