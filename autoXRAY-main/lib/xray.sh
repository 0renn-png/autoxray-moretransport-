#!/bin/bash
# AutoXray v2 — Установка Xray-core и сборка /usr/local/etc/xray/config.json через jq

[[ -n "${_AUTOXRAY_XRAY_LOADED:-}" ]] && return 0
_AUTOXRAY_XRAY_LOADED=1

_AUTOXRAY_XRAY_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_AUTOXRAY_XRAY_ROOT_DIR="$(cd "$_AUTOXRAY_XRAY_LIB_DIR/.." && pwd)"
[[ -n "${_AUTOXRAY_COMMON_LOADED:-}" ]] || source "$_AUTOXRAY_XRAY_LIB_DIR/common.sh"
[[ -n "${_AUTOXRAY_VALIDATE_LOADED:-}" ]] || source "$_AUTOXRAY_XRAY_LIB_DIR/validate.sh"
[[ -n "${_AUTOXRAY_STATE_LOADED:-}" ]] || source "$_AUTOXRAY_XRAY_LIB_DIR/state.sh"
[[ -n "${_AUTOXRAY_TLS_LOADED:-}" ]] || source "$_AUTOXRAY_XRAY_LIB_DIR/tls.sh"

# Получение установленной версии Xray (первая строка)
xray_get_version() {
    if ! command -v xray >/dev/null 2>&1; then
        return 1
    fi
    local out
    out="$(xray version 2>/dev/null)" || return 1
    printf '%s\n' "${out%%$'\n'*}"
}

# Определение директории модулей протоколов
_xray_proto_dir() {
    if [[ -d "${AUTOXRAY_DIR:-/opt/autoxray}/protocols" ]]; then
        echo "${AUTOXRAY_DIR:-/opt/autoxray}/protocols"
    else
        echo "${_AUTOXRAY_XRAY_ROOT_DIR}/protocols"
    fi
}

# Определение пользователя, под которым запускается xray.service
_xray_detect_service_user() {
    local svc_user=""
    if command -v systemctl >/dev/null 2>&1; then
        svc_user="$(systemctl show -p User --value xray 2>/dev/null || true)"
    fi
    if [[ -z "$svc_user" ]]; then
        local unit_file
        for unit_file in /etc/systemd/system/xray.service /lib/systemd/system/xray.service; do
            if [[ -f "$unit_file" ]]; then
                svc_user="$(grep -m1 '^User=' "$unit_file" 2>/dev/null | cut -d'=' -f2 | tr -d '[:space:]')"
                [[ -n "$svc_user" ]] && break
            fi
        done
    fi
    echo "$svc_user"
}

_xray_ensure_runtime_perms() {
    # Systemd drop-in: автоперезапуск, NOFILE=1048576, SupplementaryGroups и GOMEMLIMIT
    local xray_mem_mb
    xray_mem_mb="$(calc_go_memlimit_mb 260 75)"
    if [[ -z "$xray_mem_mb" || "$xray_mem_mb" -lt 256 ]]; then
        xray_mem_mb=256
    fi

    local override_file="/etc/systemd/system/xray.service.d/override.conf"
    ensure_dir /etc/systemd/system/xray.service.d 755 root:root
    if [[ ! -f "$override_file" ]] || ! grep -q "SupplementaryGroups=${AUTOXRAY_CERT_GROUP}" "$override_file" 2>/dev/null; then
        cat <<EOF > "$override_file"
[Service]
Restart=on-failure
RestartSec=3
LimitNOFILE=1048576
SupplementaryGroups=${AUTOXRAY_CERT_GROUP}
Environment="GOMEMLIMIT=${xray_mem_mb}MiB"
EOF
        systemctl daemon-reload
    fi

    # Группа сертификатов и права на приватный ключ (640 root:autoxray-cert)
    tls_setup_cert_group || return 1

    local svc_user
    svc_user="$(_xray_detect_service_user)"
    if [[ -n "$svc_user" && "$svc_user" != "root" ]]; then
        tls_add_user_to_cert_group "$svc_user"
    fi
    if id -u xray >/dev/null 2>&1; then
        tls_add_user_to_cert_group xray
    fi
    if id -u nobody >/dev/null 2>&1 && [[ "$svc_user" == "nobody" || -z "$svc_user" ]]; then
        tls_add_user_to_cert_group nobody
    fi

    # Владение /var/log/xray и error.log (чтобы xray run -test от root не блокировал запись для nobody/xray)
    ensure_dir /var/log/xray 750 root:root
    touch /var/log/xray/error.log 2>/dev/null || true
    if [[ -n "$svc_user" && "$svc_user" != "root" ]] && id -u "$svc_user" >/dev/null 2>&1; then
        local svc_group
        svc_group="$(id -gn "$svc_user" 2>/dev/null || echo "$svc_user")"
        chown -R "${svc_user}:${svc_group}" /var/log/xray
    elif id -u xray >/dev/null 2>&1; then
        chown -R xray:xray /var/log/xray
    elif id -u nobody >/dev/null 2>&1; then
        local nogrp
        nogrp="$(id -gn nobody 2>/dev/null || echo nobody)"
        chown -R "nobody:${nogrp}" /var/log/xray
    fi
    return 0
}

# Установка или обновление Xray-core (по умолчанию pin AUTOXRAY_XRAY_PIN)
xray_install() {
    local version="${1:-${AUTOXRAY_XRAY_PIN:-v26.12.22}}"

    log_info "Установка Xray-core (версия: ${version})..."
    systemctl stop xray >/dev/null 2>&1 || true

    local installer_tmp
    installer_tmp="$(mktemp)"
    if ! curl -fsSL https://raw.githubusercontent.com/XTLS/Xray-install/main/install-release.sh -o "$installer_tmp"; then
        rm -f "$installer_tmp"
        log_err "Не удалось загрузить официальный установщик Xray!"
        return 1
    fi

    local install_ok=false
    if [[ "$version" == "latest" ]]; then
        if run_logged "Установка Xray-core (latest)" bash "$installer_tmp" install; then
            install_ok=true
        fi
    else
        if run_logged "Установка Xray-core (${version})" bash "$installer_tmp" install --version "$version"; then
            install_ok=true
        fi
    fi
    rm -f "$installer_tmp"

    if [[ "$install_ok" != "true" ]]; then
        log_err "Ошибка установки Xray-core (${version})!"
        return 1
    fi

    _xray_ensure_runtime_perms || return 1

    local xray_mem_mb
    xray_mem_mb="$(calc_go_memlimit_mb 260 75)"
    if [[ -z "$xray_mem_mb" || "$xray_mem_mb" -lt 256 ]]; then
        xray_mem_mb=256
    fi

    local installed_ver
    installed_ver="$(xray_get_version || echo "$version")"
    log_ok "Xray-core установлен: ${installed_ver} (GOMEMLIMIT: ${xray_mem_mb}MiB)."
    return 0
}

# Сборка плоского VLESS outbound (формат Xray v26.12+) для ноды моста через jq
xray_build_vless_bridge_outbound() {
    local node_json="$1"
    local tag="$2"

    if [[ -z "$node_json" || -z "$tag" ]]; then
        log_err "xray_build_vless_bridge_outbound: требуются node_json и tag."
        return 1
    fi

    printf '%s' "$node_json" | jq -c --arg tag "$tag" '
        . as $n |
        (if ($n.type // "") != "" then $n.type else "xhttp" end) as $net |
        (if ($n.security // "") != "" then $n.security else "tls" end) as $sec |
        (if ($n.sni // "") != "" then $n.sni else $n.address end) as $sni |
        (if ($n.fp // "") != "" then $n.fp else "firefox" end) as $fp |
        (if ($n.alpn | type == "array") and (($n.alpn | length) > 0) then $n.alpn else ["h2", "http/1.1"] end) as $alpn |
        {
            tag: $tag,
            protocol: "vless",
            settings: (
                {
                    address: $n.address,
                    port: ($n.port | tonumber),
                    id: $n.uuid,
                    encryption: "none"
                }
                + (if ($n.flow // "") != "" then { flow: $n.flow } else {} end)
            ),
            streamSettings: (
                { network: $net }
                + (if $net == "xhttp" then
                    {
                        xhttpSettings: (
                            {
                                mode: (if ($n.mode // "") != "" then $n.mode else "auto" end),
                                path: (if ($n.path // "") != "" then $n.path else "/" end)
                            }
                            + (if $n.extra != null then { extra: $n.extra } else {} end)
                        )
                    }
                   else {} end)
                + (if $sec == "tls" then
                    {
                        security: "tls",
                        tlsSettings: {
                            serverName: $sni,
                            fingerprint: $fp,
                            alpn: $alpn
                        }
                    }
                   else
                    { security: "none" }
                   end)
            )
        }
    '
}

# Формирование JSON-массива socks5 inbound (строго только при addons.telemt.enabled == true)
_xray_build_telemt_inbound_json() {
    local tag="$1"
    local telemt_enabled
    telemt_enabled="$(state_get_raw '.addons.telemt.enabled // false')"

    if [[ "$telemt_enabled" != "true" ]]; then
        echo "[]"
        return 0
    fi

    local socks_user socks_pass
    socks_user="$(state_get_raw '.addons.telemt.socks_user // ""')"
    socks_pass="$(state_get_raw '.addons.telemt.socks_pass // ""')"

    if [[ -z "$socks_user" || -z "$socks_pass" ]]; then
        log_warn "addons.telemt.enabled=true, но socks_user/socks_pass пусты — socks5:10443 пропущен."
        echo "[]"
        return 0
    fi

    jq -nc --arg tag "$tag" --arg user "$socks_user" --arg pass "$socks_pass" '[
        {
            tag: $tag,
            port: 10443,
            listen: "127.0.0.1",
            protocol: "mixed",
            settings: {
                ip: "127.0.0.1",
                udp: true,
                auth: "password",
                accounts: [
                    { user: $user, pass: $pass }
                ]
            }
        }
    ]'
}

# Сборка серверного config.json (mode == "server")
_xray_build_server_config() {
    local proto_dir
    proto_dir="$(_xray_proto_dir)"

    local inbounds_json="[]" frag_json
    local reality_enabled reality_mode
    reality_enabled="$(state_get_raw 'if .protocols.vless_reality.enabled == true then "true" else "false" end')"
    reality_mode="$(state_get_raw 'if (.protocols.vless_reality.mode // "") != "" then .protocols.vless_reality.mode else "dual_sni" end')"

    # В режиме REALITY self_steal основной vsRAWtlsVISION заменяется на vsRAWrealityVISION
    if [[ "$(state_get_raw 'if .protocols.vless_vision.enabled == false then "false" else "true" end')" == "true" ]]; then
        if [[ "$reality_enabled" == "true" && "$reality_mode" == "self_steal" ]]; then
            log_info "REALITY self_steal активен — vsRAWtlsVISION пропущен (роль выполняет vsRAWrealityVISION)."
        else
            if [[ ! -f "${proto_dir}/vless_vision.sh" ]]; then
                log_err "Не найден модуль ${proto_dir}/vless_vision.sh."
                return 1
            fi
            # shellcheck disable=SC1090
            [[ -n "${_AUTOXRAY_PROTO_VLESS_VISION_LOADED:-}" ]] || source "${proto_dir}/vless_vision.sh"
            frag_json="$(proto_vless_vision_server_inbounds)" || return 1
            inbounds_json="$(jq -nc --argjson a "$inbounds_json" --argjson b "$frag_json" '$a + $b')" || return 1
        fi
    fi

    if [[ "$(state_get_raw 'if .protocols.vless_xhttp.enabled == false then "false" else "true" end')" == "true" ]]; then
        if [[ ! -f "${proto_dir}/vless_xhttp.sh" ]]; then
            log_err "Не найден модуль ${proto_dir}/vless_xhttp.sh."
            return 1
        fi
        # shellcheck disable=SC1090
        [[ -n "${_AUTOXRAY_PROTO_VLESS_XHTTP_LOADED:-}" ]] || source "${proto_dir}/vless_xhttp.sh"
        frag_json="$(proto_vless_xhttp_server_inbounds)" || return 1
        inbounds_json="$(jq -nc --argjson a "$inbounds_json" --argjson b "$frag_json" '$a + $b')" || return 1
    fi

    if [[ "$(state_get_raw 'if .protocols.hysteria2.enabled == false then "false" else "true" end')" == "true" ]]; then
        if [[ ! -f "${proto_dir}/hysteria2.sh" ]]; then
            log_err "Не найден модуль ${proto_dir}/hysteria2.sh."
            return 1
        fi
        # shellcheck disable=SC1090
        [[ -n "${_AUTOXRAY_PROTO_HYSTERIA2_LOADED:-}" ]] || source "${proto_dir}/hysteria2.sh"
        frag_json="$(proto_hysteria2_server_inbounds)" || return 1
        inbounds_json="$(jq -nc --argjson a "$inbounds_json" --argjson b "$frag_json" '$a + $b')" || return 1
    fi

    # Опциональный хук Stage 4: VLESS REALITY
    if [[ -f "${proto_dir}/vless_reality.sh" && "$reality_enabled" == "true" ]]; then
        # shellcheck disable=SC1090
        [[ -n "${_AUTOXRAY_PROTO_VLESS_REALITY_LOADED:-}" ]] || source "${proto_dir}/vless_reality.sh"
        if declare -f proto_vless_reality_server_inbounds >/dev/null 2>&1; then
            frag_json="$(proto_vless_reality_server_inbounds)" || return 1
            inbounds_json="$(jq -nc --argjson a "$inbounds_json" --argjson b "$frag_json" '$a + $b')" || return 1
        fi
    fi

    # socks5:10443 строго только при включённом TeleMT
    frag_json="$(_xray_build_telemt_inbound_json "socks5")" || return 1
    inbounds_json="$(jq -nc --argjson a "$inbounds_json" --argjson b "$frag_json" '$a + $b')" || return 1

    # Проверка, что есть хотя бы один inbound
    local inbound_count
    inbound_count="$(printf '%s' "$inbounds_json" | jq 'length')"
    if [[ "${inbound_count:-0}" -eq 0 ]]; then
        log_err "Не сформирован ни один inbound для Xray!"
        return 1
    fi

    # Опциональный WARP outbound (только при addons.warp.enabled == true)
    local warp_enabled warp_type warp_domains_json outbounds_json warp_outbound="null" warp_rule="null"
    warp_enabled="$(state_get_raw 'if .addons.warp.enabled == true then "true" else "false" end')"
    warp_type="$(state_get_raw 'if (.addons.warp.type // "") != "" then .addons.warp.type else "wireguard" end')"
    warp_domains_json="$(state_get '.addons.warp.domains // ["geosite:openai","geosite:anthropic","geosite:google-gemini"]')"

    if [[ "$warp_enabled" == "true" ]]; then
        local wg_priv wg_v4 wg_v6 wg_peer_pub wg_endpoint wg_reserved_json
        wg_priv="$(state_get_raw '.addons.warp.wg.private_key // ""')"
        wg_v4="$(state_get_raw '.addons.warp.wg.v4_address // ""')"
        wg_v6="$(state_get_raw '.addons.warp.wg.v6_address // ""')"
        wg_peer_pub="$(state_get_raw 'if (.addons.warp.wg.peer_public_key // "") != "" then .addons.warp.wg.peer_public_key else "bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo=" end')"
        wg_endpoint="$(state_get_raw 'if (.addons.warp.wg.endpoint // "") != "" then .addons.warp.wg.endpoint else "engage.cloudflareclient.com:2408" end')"
        wg_reserved_json="$(state_get '.addons.warp.wg.reserved // []')"

        if [[ "$warp_type" == "wireguard" && -n "$wg_priv" && -n "$wg_v4" ]]; then
            [[ "$wg_v4" == */* ]] || wg_v4="${wg_v4}/32"
            if [[ -n "$wg_v6" && "$wg_v6" != */* ]]; then
                wg_v6="${wg_v6}/128"
            fi
            warp_outbound="$(jq -nc \
                --arg priv "$wg_priv" \
                --arg v4 "$wg_v4" \
                --arg v6 "$wg_v6" \
                --arg pub "$wg_peer_pub" \
                --arg ep "$wg_endpoint" \
                --argjson res "$wg_reserved_json" \
                '{
                    tag: "warp",
                    protocol: "wireguard",
                    settings: (
                        {
                            secretKey: $priv,
                            address: ([$v4] + (if $v6 != "" then [$v6] else [] end)),
                            peers: [
                                {
                                    publicKey: $pub,
                                    endpoint: $ep
                                }
                            ],
                            mtu: 1280
                        }
                        + (if ($res | type == "array") and (($res | length) > 0) then { reserved: $res } else {} end)
                    )
                }')"
        else
            warp_outbound='{"tag":"warp","protocol":"socks","settings":{"address":"127.0.0.1","port":40000},"targetStrategy":"ForceIPv4v6"}'
        fi

        if [[ "$(printf '%s' "$warp_domains_json" | jq 'length')" -gt 0 ]]; then
            warp_rule="$(jq -nc --argjson d "$warp_domains_json" '{ domain: $d, outboundTag: "warp" }')"
        fi
    fi

    outbounds_json="$(jq -nc --argjson warp "$warp_outbound" '
        [
            {
                tag: "direct",
                protocol: "freedom",
                settings: {},
                streamSettings: {
                    sockopt: { domainStrategy: "ForceIPv4" }
                }
            },
            {
                tag: "block",
                protocol: "blackhole"
            }
        ] + (if $warp != null then [$warp] else [] end)
    ')"

    # Сборка полного server config.json (без блокировки ifconfig.me / ipify.org / checkip / 2ip.io!)
    jq -n \
        --argjson inbounds "$inbounds_json" \
        --argjson outbounds "$outbounds_json" \
        --argjson warp_rule "$warp_rule" \
        '{
            log: {
                dnsLog: false,
                access: "none",
                error: "/var/log/xray/error.log",
                loglevel: "warning"
            },
            dns: {
                servers: [
                    "https+local://8.8.4.4/dns-query",
                    "https+local://8.8.8.8/dns-query",
                    "https+local://1.1.1.1/dns-query",
                    "localhost"
                ],
                queryStrategy: "UseIPv4"
            },
            inbounds: $inbounds,
            outbounds: $outbounds,
            routing: {
                domainStrategy: "IPIfNonMatch",
                rules: (
                    [
                        { ip: ["geoip:private"], outboundTag: "block" },
                        { port: "25, 135, 137-139, 445", outboundTag: "block" },
                        { protocol: ["bittorrent"], outboundTag: "block" },
                        { domain: ["geosite:category-ads", "geosite:private"], outboundTag: "block" },
                        { domain: ["domain:habr.com", "geosite:canva"], outboundTag: "direct" }
                    ]
                    + (if $warp_rule != null then [$warp_rule] else [] end)
                    + [
                        {
                            domain: [
                                "domain:vk.com",
                                "domain:vk.company",
                                "domain:mradx.net",
                                "domain:userapi.com",
                                "domain:vk-cdn.net",
                                "domain:vkuservideo.net",
                                "domain:vkuservideo.com",
                                "domain:ru",
                                "domain:su",
                                "domain:xn--p1ai",
                                "geosite:yandex",
                                "geosite:vk",
                                "geosite:category-ru"
                            ],
                            outboundTag: "block"
                        },
                        { ip: ["geoip:ru"], outboundTag: "block" }
                    ]
                )
            }
        }'
}

# Сборка config.json моста RU -> EU (mode == "bridge-xray")
_xray_build_bridge_config() {
    local node_count user_count path_xhttp xhttp_dec
    node_count="$(state_bridge_count)"
    user_count="$(state_user_count)"
    path_xhttp="$(state_get_raw '.protocols.vless_xhttp.path // ""')"
    path_xhttp="${path_xhttp#/}"
    xhttp_dec="$(state_get_raw '.protocols.vless_xhttp.decryption // "none"')"
    [[ -n "$xhttp_dec" ]] || xhttp_dec="none"

    if (( node_count == 0 )); then
        log_err "В state.json нет ни одной ноды bridge_nodes для режима bridge-xray!"
        return 1
    fi
    if (( user_count == 0 )); then
        log_err "В state.json нет ни одного пользователя для режима bridge-xray!"
        return 1
    fi
    if [[ -z "$path_xhttp" ]]; then
        log_err "Путь protocols.vless_xhttp.path пуст для режима bridge-xray!"
        return 1
    fi

    # Клиенты с базовым UUID (3-я группа байт = 0000 для vlessRoute)
    local vision_clients="[]" xhttp_clients="[]" i u_uuid g1 g2 g4 g5 base_uuid
    for (( i=0; i<user_count; i++ )); do
        u_uuid="$(state_user_get "$i" "uuid")"
        [[ -n "$u_uuid" ]] || continue
        g1="${u_uuid:0:8}"
        g2="${u_uuid:9:4}"
        g4="${u_uuid:19:4}"
        g5="${u_uuid:24:12}"
        base_uuid="${g1}-${g2}-0000-${g4}-${g5}"

        vision_clients="$(jq -nc --argjson a "$vision_clients" --arg id "$base_uuid" \
            '$a + [{ id: $id, flow: "xtls-rprx-vision" }]')"
        xhttp_clients="$(jq -nc --argjson a "$xhttp_clients" --arg id "$base_uuid" \
            '$a + [{ id: $id }]')"
    done
    vision_clients="$(printf '%s' "$vision_clients" | jq -c 'unique_by(.id)')"
    xhttp_clients="$(printf '%s' "$xhttp_clients" | jq -c 'unique_by(.id)')"

    # Outbounds нод + правила vlessRoute
    local proxy_outbounds="[]" vless_route_rules="[]" node_json node_ob route_id
    for (( i=0; i<node_count; i++ )); do
        route_id=$((i + 1))
        node_json="$(state_get ".bridge_nodes[${i}]")"
        node_ob="$(xray_build_vless_bridge_outbound "$node_json" "proxy-${i}")" || return 1

        proxy_outbounds="$(jq -nc --argjson a "$proxy_outbounds" --argjson ob "$node_ob" '$a + [$ob]')"
        vless_route_rules="$(jq -nc --argjson a "$vless_route_rules" --arg rid "$route_id" --arg tag "proxy-${i}" \
            '$a + [{ vlessRoute: $rid, outboundTag: $tag }]')"
    done

    local outbounds_json
    outbounds_json="$(jq -nc --argjson proxies "$proxy_outbounds" '
        $proxies + [
            {
                tag: "direct",
                protocol: "freedom",
                settings: {},
                streamSettings: { sockopt: { domainStrategy: "ForceIPv4" } }
            },
            {
                tag: "block",
                protocol: "blackhole"
            }
        ]
    ')"

    # Inbounds (слушаем 127.0.0.1:1443 за Nginx stream и 127.0.0.1:3333 для XHTTP)
    local telemt_inbounds telemt_rule="null"
    telemt_inbounds="$(_xray_build_telemt_inbound_json "RUsocks5")" || return 1
    if [[ "$(printf '%s' "$telemt_inbounds" | jq 'length')" -gt 0 ]]; then
        telemt_rule='{"inboundTag":["RUsocks5"],"balancerTag":"Super_Balancer"}'
    fi

    local cert_full="${AUTOXRAY_CERT_DIR}/fullchain.pem"
    local cert_key="${AUTOXRAY_CERT_DIR}/privkey.pem"

    local inbounds_json
    inbounds_json="$(jq -nc \
        --argjson v_clients "$vision_clients" \
        --argjson x_clients "$xhttp_clients" \
        --arg x_path "/${path_xhttp}" \
        --arg x_dec "$xhttp_dec" \
        --arg cert_full "$cert_full" \
        --arg cert_key "$cert_key" \
        --argjson telemt "$telemt_inbounds" \
        '[
            {
                tag: "RUbrEUtlsVISION",
                port: 1443,
                listen: "127.0.0.1",
                protocol: "vless",
                settings: {
                    clients: $v_clients,
                    decryption: "none",
                    fallbacks: [
                        { dest: "/dev/shm/nginx.sock", xver: 2 }
                    ]
                },
                streamSettings: {
                    network: "raw",
                    security: "tls",
                    sockopt: {
                        acceptProxyProtocol: true
                    },
                    tlsSettings: {
                        certificates: [
                            { certificateFile: $cert_full, keyFile: $cert_key }
                        ],
                        minVersion: "1.2",
                        cipherSuites: "TLS_ECDHE_ECDSA_WITH_CHACHA20_POLY1305_SHA256:TLS_ECDHE_RSA_WITH_CHACHA20_POLY1305_SHA256:TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384:TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384:TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256:TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256",
                        alpn: ["h2", "http/1.1"]
                    }
                },
                sniffing: {
                    enabled: true,
                    destOverride: ["http", "tls", "quic"]
                }
            },
            {
                tag: "RUbrEUxhttpTLS",
                port: 3333,
                listen: "127.0.0.1",
                protocol: "vless",
                settings: {
                    clients: $x_clients,
                    decryption: $x_dec
                },
                streamSettings: {
                    network: "xhttp",
                    xhttpSettings: {
                        mode: "auto",
                        path: $x_path
                    },
                    security: "none",
                    sockopt: {
                        acceptProxyProtocol: false,
                        trustedXForwardedFor: ["X-Real-IP"]
                    }
                },
                sniffing: {
                    enabled: true,
                    destOverride: ["http", "tls", "quic"]
                }
            }
        ] + $telemt')"

    jq -n \
        --argjson inbounds "$inbounds_json" \
        --argjson outbounds "$outbounds_json" \
        --argjson vless_rules "$vless_route_rules" \
        --argjson telemt_rule "$telemt_rule" \
        --argjson expected "$node_count" \
        '{
            log: {
                dnsLog: false,
                access: "none",
                error: "/var/log/xray/error.log",
                loglevel: "warning"
            },
            burstObservatory: {
                pingConfig: {
                    timeout: "3s",
                    interval: "40s",
                    sampling: 1,
                    destination: "https://www.gstatic.com/generate_204",
                    connectivity: ""
                },
                subjectSelector: ["proxy"]
            },
            dns: {
                servers: [
                    {
                        address: "https+local://77.88.8.8/dns-query",
                        domains: [
                            "geosite:category-ru",
                            "geosite:yandex",
                            "geosite:vk",
                            "domain:ru",
                            "domain:su",
                            "domain:xn--p1ai"
                        ],
                        skipFallback: true
                    },
                    "https://8.8.4.4/dns-query",
                    "https://8.8.8.8/dns-query",
                    "https://1.1.1.1/dns-query"
                ],
                queryStrategy: "UseIPv4"
            },
            inbounds: $inbounds,
            outbounds: $outbounds,
            routing: {
                domainMatcher: "hybrid",
                domainStrategy: "IPIfNonMatch",
                balancers: [
                    {
                        tag: "Super_Balancer",
                        selector: ["proxy"],
                        strategy: {
                            type: "leastLoad",
                            settings: {
                                maxRTT: "1s",
                                expected: $expected,
                                baselines: ["1s"],
                                tolerance: 0.01
                            }
                        },
                        fallbackTag: "block"
                    }
                ],
                rules: (
                    [
                        { ip: ["geoip:private"], outboundTag: "block" },
                        { port: "25, 135, 137-139, 445", outboundTag: "block" },
                        { protocol: ["bittorrent"], outboundTag: "block" },
                        { domain: ["geosite:category-ads", "geosite:private"], outboundTag: "block" },
                        {
                            domain: [
                                "domain:testipv6.net",
                                "domain:ru",
                                "domain:su",
                                "domain:xn--p1ai",
                                "geosite:apple",
                                "geosite:apple-pki",
                                "geosite:yandex",
                                "geosite:vk",
                                "geosite:category-ru"
                            ],
                            outboundTag: "direct"
                        },
                        { ip: ["geoip:ru"], outboundTag: "direct" }
                    ]
                    + $vless_rules
                    + (if $telemt_rule != null then [$telemt_rule] else [] end)
                    + [
                        { network: "tcp,udp", balancerTag: "Super_Balancer" }
                    ]
                )
            }
        }'
}

# Генерация, валидация (jq empty + xray run -test) и безопасное применение config.json
xray_generate_and_apply() {
    local mode
    mode="$(state_get_raw '.mode // "server"')"

    local tmp_cfg
    tmp_cfg="$(mktemp)"

    case "$mode" in
        server)
            if ! _xray_build_server_config > "$tmp_cfg"; then
                rm -f "$tmp_cfg"
                log_err "Ошибка сборки server config.json для Xray."
                return 1
            fi
            ;;
        bridge-xray)
            if ! _xray_build_bridge_config > "$tmp_cfg"; then
                rm -f "$tmp_cfg"
                log_err "Ошибка сборки bridge-xray config.json для Xray."
                return 1
            fi
            ;;
        *)
            rm -f "$tmp_cfg"
            log_err "xray_generate_and_apply: неподдерживаемый режим '${mode}'."
            return 1
            ;;
    esac

    if ! validate_json_file "$tmp_cfg"; then
        rm -f "$tmp_cfg"
        log_err "Сгенерированный config.json не прошёл проверку jq empty!"
        return 1
    fi

    _xray_ensure_runtime_perms || return 1

    ensure_dir "$(dirname "$XRAY_CONFIG_FILE")" 755 root:root

    local cfg_owner="root:root"
    local cfg_mode="640"
    if getent group "$AUTOXRAY_CERT_GROUP" >/dev/null 2>&1; then
        cfg_owner="root:${AUTOXRAY_CERT_GROUP}"
    else
        cfg_mode="600"
    fi

    if ! safe_apply_and_restart xray "$XRAY_CONFIG_FILE" "$tmp_cfg" validate_xray_config "$cfg_mode" "$cfg_owner"; then
        rm -f "$tmp_cfg"
        log_err "Не удалось применить конфигурацию Xray (выполнен откат)."
        return 1
    fi

    rm -f "$tmp_cfg"
    log_ok "Конфигурация Xray (${mode}) успешно применена."
    return 0
}
