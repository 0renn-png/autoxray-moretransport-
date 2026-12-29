#!/bin/bash
# AutoXray v2 — Аддон Telegram Web Proxy (TeleMT Classic + tproxy-server)

[[ -n "${_AUTOXRAY_ADDON_TELEMT_LOADED:-}" ]] && return 0
_AUTOXRAY_ADDON_TELEMT_LOADED=1

_AUTOXRAY_TELEMT_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)"
[[ -n "${_AUTOXRAY_COMMON_LOADED:-}" ]] || source "$_AUTOXRAY_TELEMT_LIB_DIR/common.sh"
[[ -n "${_AUTOXRAY_STATE_LOADED:-}" ]] || source "$_AUTOXRAY_TELEMT_LIB_DIR/state.sh"
[[ -n "${_AUTOXRAY_XRAY_LOADED:-}" ]] || source "$_AUTOXRAY_TELEMT_LIB_DIR/xray.sh"

# Скачивание и установка актуального бинарника TeleMT в /usr/local/bin/telemt
_telemt_download_bin() {
    local arch libc tmp_dir
    arch="$(uname -m)"
    if ldd --version 2>&1 | grep -iq musl; then
        libc="musl"
    else
        libc="gnu"
    fi

    tmp_dir="$(mktemp -d)" || return 1
    log_info "Загрузка TeleMT (${arch}-linux-${libc})..."

    if ! curl -fsSL --retry 2 "https://github.com/telemt/telemt/releases/latest/download/telemt-${arch}-linux-${libc}.tar.gz" \
        | tar -xz -C "$tmp_dir"; then
        rm -rf "$tmp_dir"
        log_err "Ошибка скачивания архива TeleMT!"
        return 1
    fi

    if [[ ! -f "${tmp_dir}/telemt" ]]; then
        rm -rf "$tmp_dir"
        log_err "Бинарник telemt не найден в архиве!"
        return 1
    fi

    mv -f "${tmp_dir}/telemt" /usr/local/bin/telemt
    chmod +x /usr/local/bin/telemt
    rm -rf "$tmp_dir"
    return 0
}

# Сборка статического /usr/local/bin/tproxy-server (с проверкой SHA256 Go и зеркалом)
_telemt_build_tproxy_bin() {
    local go_arch go_bin="" clean_opt_go=false
    go_arch="$(uname -m | sed 's/x86_64/amd64/;s/aarch64/arm64/')"

    if command -v go >/dev/null 2>&1; then
        local sys_go_minor
        sys_go_minor="$(go version 2>/dev/null | grep -oE 'go1\.[0-9]+' | cut -d. -f2 || true)"
        if [[ -n "$sys_go_minor" && "$sys_go_minor" -ge 20 ]] 2>/dev/null; then
            go_bin="$(command -v go)"
            log_info "Используется системный Go: $(go version)"
        fi
    fi

    if [[ -z "$go_bin" ]]; then
        local go_tgz="go1.22.6.linux-${go_arch}.tar.gz"
        local go_sha256=""
        case "$go_arch" in
            amd64) go_sha256="999805bed7d9039ec3da1a53bfbcafc13e367da52aa823cb60b68ba22d44c616" ;;
            arm64) go_sha256="c15fa895341b8eaf7f219fada25c36a610eb042985dc1a912410c1c90098eaf2" ;;
            *)
                log_err "Неподдерживаемая архитектура для Go: ${go_arch}"
                return 1
                ;;
        esac

        rm -rf /opt/go /tmp/go.tgz
        mkdir -p /opt/go
        clean_opt_go=true

        local url
        for url in "https://go.dev/dl/${go_tgz}" "https://mirrors.aliyun.com/golang/${go_tgz}"; do
            log_info "Загрузка Go 1.22.6 из ${url}..."
            if curl -fsSL --retry 2 "$url" -o /tmp/go.tgz \
                && echo "${go_sha256}  /tmp/go.tgz" | sha256sum -c --quiet - \
                && tar -C /opt/go --strip-components=1 -xzf /tmp/go.tgz; then
                break
            fi
            log_warn "Не удалось загрузить/проверить Go с ${url}, пробую зеркало..."
        done
        rm -f /tmp/go.tgz

        if [[ ! -x /opt/go/bin/go ]]; then
            rm -rf /opt/go
            log_err "Не удалось развернуть Go тулчейн для сборки tproxy-server!"
            return 1
        fi
        go_bin="/opt/go/bin/go"
    fi

    rm -rf /tmp/tproxy-source
    mkdir -p /tmp/tproxy-source

    log_info "Загрузка исходников tproxy-server..."
    if ! curl -fsSL --retry 2 "https://github.com/telegramdesktop/tproxy-server/archive/refs/heads/master.tar.gz" \
        | tar -xz -C /tmp/tproxy-source --strip-components=1; then
        rm -rf /tmp/tproxy-source
        [[ "$clean_opt_go" == "true" ]] && rm -rf /opt/go
        log_err "Ошибка скачивания исходников tproxy-server!"
        return 1
    fi

    log_info "Статическая компиляция tproxy-server..."
    local build_ok=false
    if ( cd /tmp/tproxy-source && CGO_ENABLED=0 "$go_bin" build -trimpath -ldflags="-s -w" -o /usr/local/bin/tproxy-server ./cmd/tproxy-server ); then
        build_ok=true
    fi

    rm -rf /tmp/tproxy-source
    [[ "$clean_opt_go" == "true" ]] && rm -rf /opt/go

    if [[ "$build_ok" != "true" ]]; then
        log_err "Ошибка сборки tproxy-server!"
        return 1
    fi

    chmod +x /usr/local/bin/tproxy-server
    return 0
}

# Получение ссылки tg://webproxy?... (возвращает 1 если отключён)
telemt_get_link() {
    local enabled domain secret
    enabled="$(state_get_raw 'if .addons.telemt.enabled == true then "true" else "false" end' 2>/dev/null || echo "false")"
    if [[ "$enabled" != "true" ]]; then
        return 1
    fi
    domain="$(state_get_raw '.domain // ""' 2>/dev/null || echo "")"
    secret="$(state_get_raw '.addons.telemt.secret // ""' 2>/dev/null || echo "")"
    if [[ -z "$domain" || -z "$secret" ]]; then
        return 1
    fi
    printf 'tg://webproxy?server=%s&secret=%s\n' "$domain" "$secret"
}

# Установка TeleMT + tproxy-server + автоматическое открытие socks5:10443 в Xray
telemt_install() {
    local domain
    domain="$(state_get_raw '.domain // ""')"
    if [[ -z "$domain" ]]; then
        log_err "telemt_install: домен не задан в state.json."
        return 1
    fi

    local web_path="/var/www/${domain}"
    log_info "Установка TeleMT Classic и Telegram Web Proxy (tproxy-server)..."

    systemctl stop telemt tproxy-server 2>/dev/null || true

    local socks_user socks_pass secret
    socks_user="$(gen_random_str 6 'A-Za-z0-9')"
    socks_pass="$(gen_random_str 16 'A-Za-z0-9')"
    secret="$(openssl rand -hex 16)"

    # Сохраняем учётные данные в state.json и открываем socks5:10443 в Xray
    state_set '
        .addons.telemt = {
            enabled: true,
            socks_user: $u,
            socks_pass: $p,
            secret: $s
        }
    ' --arg u "$socks_user" --arg p "$socks_pass" --arg s "$secret" || return 1

    if ! xray_generate_and_apply; then
        log_err "Не удалось пересобрать Xray с socks5:10443 для TeleMT."
        return 1
    fi

    _telemt_download_bin || return 1
    _telemt_build_tproxy_bin || return 1

    ensure_dir /etc/telemt 755 root:root
    ensure_dir /opt/telemt 755 root:root

    cat <<EOF > /etc/telemt/telemt.toml
[general]
prefer_ipv6 = false
fast_mode = true
use_middle_proxy = false

[general.modes]
classic = true
secure = false
tls = false

[server]
port = 9000
listen_addr_ipv4 = "127.0.0.1"

[timeouts]
client_handshake = 15
client_keepalive = 60
client_ack = 300

[server.api]
enabled = true
listen = "127.0.0.1:9091"
whitelist = ["127.0.0.1/32"]

[access.users]
default = "${secret}"

[[upstreams]]
type = "socks5"
address = "127.0.0.1:10443"
username = "${socks_user}"
password = "${socks_pass}"
weight = 10
enabled = true
EOF

    id -u telemt >/dev/null 2>&1 || useradd -d /opt/telemt -m -r -U telemt
    chown -R telemt:telemt /etc/telemt /opt/telemt

    cat <<'EOF' > /etc/systemd/system/telemt.service
[Unit]
Description=TeleMT Classic MTProto Backend
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=telemt
Group=telemt
WorkingDirectory=/opt/telemt
ExecStart=/usr/local/bin/telemt /etc/telemt/telemt.toml
Restart=on-failure
RestartSec=3
LimitNOFILE=65536
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
EOF

    ensure_dir /etc/tproxy-server 755 root:root
    if [[ ! -s /etc/tproxy-server/token.key || "$(wc -c < /etc/tproxy-server/token.key)" -ne 32 ]]; then
        head -c 32 /dev/urandom > /etc/tproxy-server/token.key
    fi

    ensure_dir "$web_path" 755 root:root
    if [[ ! -f "${web_path}/index.html" ]]; then
        printf "<!DOCTYPE html><html><head><meta charset='utf-8'><title>%s</title></head><body><h1>Server Ready</h1></body></html>\n" \
            "$domain" > "${web_path}/index.html"
    fi

    jq -n --arg domain "$domain" --arg web_path "$web_path" '{
        public_hostname: $domain,
        listen: "127.0.0.1:8080",
        admin_listen: "127.0.0.1:8081",
        public_dir: $web_path,
        profiles_file: "/etc/tproxy-server/profiles.json",
        token_key_file: "/etc/tproxy-server/token.key",
        enable_pprof: false,
        limits: {
            max_header_bytes: 16384,
            max_body_bytes: 2097152,
            max_frame_payload: 1048576,
            carrier_batch_bytes: 2097152,
            max_streams_per_session: 128,
            max_closed_stream_ids: 4096,
            max_pending_per_session: 33554432,
            max_pending_global: 536870912,
            max_pending_items_per_session: 16384,
            max_pending_items_global: 262144,
            max_sessions_per_ip: 0,
            max_sessions_global: 256,
            max_streams_global: 4096,
            max_backend_dials_in_flight: 256,
            new_sessions_per_minute: 600,
            new_sessions_burst: 128,
            new_streams_per_minute: 6000,
            new_streams_burst: 512,
            max_bootstraps_per_ip: 0,
            max_bootstraps_global: 512,
            new_bootstraps_per_minute: 1200,
            new_bootstraps_burst: 256,
            max_profiles: 32
        },
        timeouts: {
            backend_dial: "5s",
            long_poll: "25s",
            reconnect_grace: "2m",
            bootstrap_lifetime: "2m",
            read_header: "10s",
            idle: "75s",
            shutdown: "15s"
        }
    }' > /etc/tproxy-server/config.json

    jq -n --arg secret "$secret" '{
        profiles: [
            {
                name: "default",
                secret: $secret,
                backend: "127.0.0.1:9000"
            }
        ]
    }' > /etc/tproxy-server/profiles.json

    chmod 0400 /etc/tproxy-server/token.key
    chmod 0600 /etc/tproxy-server/profiles.json
    chown -R telemt:telemt /etc/tproxy-server

    cat <<'EOF' > /etc/systemd/system/tproxy-server.service
[Unit]
Description=Telegram Web Proxy Relay
After=network.target telemt.service
Wants=telemt.service

[Service]
Type=simple
User=telemt
Group=telemt
ExecStart=/usr/local/bin/tproxy-server -config /etc/tproxy-server/config.json
Restart=on-failure
RestartSec=3
LimitNOFILE=65536
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable --now telemt tproxy-server

    sleep 2
    if systemctl is-active --quiet telemt && systemctl is-active --quiet tproxy-server; then
        log_ok "TeleMT (127.0.0.1:9000) и tproxy-server (127.0.0.1:8080) успешно запущены."
        local link
        if link="$(telemt_get_link)"; then
            echo -e "Ссылка Telegram Web Proxy: ${GRN}${link}${NC}"
        fi
        return 0
    fi

    log_err "Ошибка запуска TeleMT/tproxy-server! Проверьте: journalctl -u telemt -u tproxy-server -e"
    return 1
}

# Обновление бинарников TeleMT и tproxy-server с сохранением конфигов и секретов
telemt_update() {
    log_info "Обновление TeleMT и tproxy-server..."

    systemctl stop telemt 2>/dev/null || true
    if ! _telemt_download_bin; then
        systemctl start telemt 2>/dev/null || true
        return 1
    fi
    systemctl start telemt

    systemctl stop tproxy-server 2>/dev/null || true
    if ! _telemt_build_tproxy_bin; then
        systemctl start tproxy-server 2>/dev/null || true
        return 1
    fi
    systemctl start tproxy-server

    sleep 2
    telemt_status
    log_ok "TeleMT и tproxy-server обновлены (секреты сохранены)."
    return 0
}

# Полное удаление TeleMT + tproxy-server и закрытие socks5:10443 в Xray
telemt_uninstall() {
    log_info "Удаление TeleMT и tproxy-server..."

    systemctl stop telemt tproxy-server 2>/dev/null || true
    systemctl disable telemt tproxy-server 2>/dev/null || true

    rm -f /etc/systemd/system/telemt.service /etc/systemd/system/tproxy-server.service
    systemctl daemon-reload

    rm -f /usr/local/bin/tproxy-server /usr/local/bin/telemt
    rm -rf /etc/tproxy-server /etc/telemt /opt/telemt

    if id -u telemt >/dev/null 2>&1; then
        userdel telemt 2>/dev/null || true
    fi
    if getent group telemt >/dev/null 2>&1; then
        groupdel telemt 2>/dev/null || true
    fi

    state_set '
        .addons.telemt = {
            enabled: false,
            socks_user: "",
            socks_pass: "",
            secret: ""
        }
    ' || return 1

    if ! xray_generate_and_apply; then
        log_warn "Не удалось автоматически пересобрать Xray после удаления TeleMT."
        return 1
    fi

    log_ok "TeleMT и tproxy-server полностью удалены, порт 10443 закрыт."
    return 0
}

# Вывод статуса служб TeleMT и ссылки Web Proxy
telemt_status() {
    local enabled t_st p_st link
    enabled="$(state_get_raw 'if .addons.telemt.enabled == true then "true" else "false" end' 2>/dev/null || echo "false")"
    t_st="$(systemctl is-active telemt 2>/dev/null || echo "inactive")"
    p_st="$(systemctl is-active tproxy-server 2>/dev/null || echo "inactive")"

    if [[ "$enabled" == "true" ]]; then
        echo -e "Telegram Web Proxy: ${GRN}ВКЛЮЧЁН${NC}"
    else
        echo -e "Telegram Web Proxy: ${DIM}выключен${NC}"
    fi
    echo -e "  telemt:        ${t_st}"
    echo -e "  tproxy-server: ${p_st}"
    if link="$(telemt_get_link)"; then
        echo -e "  Ссылка:        ${CYAN}${link}${NC}"
    fi
}
