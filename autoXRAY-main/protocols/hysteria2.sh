#!/bin/bash
# AutoXray v2 — Protocol module: Hysteria2 (pure QUIC, ALPN h3, BBR)

[[ -n "${_AUTOXRAY_PROTO_HYSTERIA2_LOADED:-}" ]] && return 0
_AUTOXRAY_PROTO_HYSTERIA2_LOADED=1

proto_hysteria2_init_secrets() {
    local count idx auth
    count="$(state_user_count)"
    for (( idx=0; idx<count; idx++ )); do
        auth="$(state_user_get "$idx" hy2_auth)"
        if [[ -z "$auth" || ${#auth} -lt 32 ]]; then
            auth="$(gen_hy2_password)"
            state_set '.users[$i].hy2_auth = $pw' --argjson i "$idx" --arg pw "$auth"
            log_info "Сгенерирован пароль Hysteria2 (32 симв.) для пользователя #${idx}."
        fi
    done

    local enabled
    enabled="$(state_get_raw 'if .protocols.hysteria2.enabled == null then "" else (.protocols.hysteria2.enabled | tostring) end')"
    if [[ -z "$enabled" ]]; then
        state_set '.protocols.hysteria2.enabled = true'
    fi
}

proto_hysteria2_server_inbounds() {
    local domain clients_json cert_file key_file
    domain="$(state_get_raw '.domain')"
    clients_json="$(state_get '[.users[] | {auth: .hy2_auth}]')"
    cert_file="${AUTOXRAY_CERT_DIR}/fullchain.pem"
    key_file="${AUTOXRAY_CERT_DIR}/privkey.pem"

    jq -n \
        --arg domain "$domain" \
        --arg cert "$cert_file" \
        --arg key "$key_file" \
        --argjson clients "$clients_json" \
        '[
          {
            "tag": "Hysteria2",
            "port": 443,
            "listen": "0.0.0.0",
            "protocol": "hysteria",
            "settings": {
              "version": 2,
              "clients": $clients
            },
            "streamSettings": {
              "network": "hysteria",
              "security": "tls",
              "tlsSettings": {
                "serverName": $domain,
                "alpn": [
                  "h3"
                ],
                "certificates": [
                  {
                    "certificateFile": $cert,
                    "keyFile": $key
                  }
                ]
              },
              "hysteriaSettings": {
                "version": 2
              },
              "finalmask": {
                "quicParams": {
                  "congestion": "bbr"
                }
              }
            },
            "sniffing": {
              "enabled": true,
              "destOverride": [
                "http",
                "tls",
                "quic"
              ]
            }
          }
        ]'
}

proto_hysteria2_client_outbounds() {
    local user_idx="${1:-0}"
    local domain fp hy2_auth geo_tag

    domain="$(state_get_raw '.domain')"
    fp="$(state_get_raw '.fingerprint // "firefox"')"
    hy2_auth="$(state_user_get "$user_idx" hy2_auth)"
    geo_tag="$(state_get_server_tag)"

    jq -n \
        --arg domain "$domain" \
        --arg fp "$fp" \
        --arg auth "$hy2_auth" \
        --arg geo "$geo_tag" \
        '[
          {
            "remark": ($geo + " | Hysteria2 (UDP/BBR)"),
            "outbound": {
              "tag": "proxy",
              "protocol": "hysteria",
              "settings": {
                "address": $domain,
                "port": 443,
                "version": 2
              },
              "streamSettings": {
                "network": "hysteria",
                "security": "tls",
                "tlsSettings": {
                  "serverName": $domain,
                  "alpn": [
                    "h3"
                  ],
                  "fingerprint": $fp
                },
                "hysteriaSettings": {
                  "version": 2,
                  "auth": $auth
                },
                "finalmask": {
                  "quicParams": {
                    "congestion": "bbr"
                  }
                }
              }
            }
          }
        ]'
}

proto_hysteria2_client_uris() {
    local user_idx="${1:-0}"
    local domain hy2_auth auth_enc sni_enc remark_enc uri geo_tag

    domain="$(state_get_raw '.domain')"
    hy2_auth="$(state_user_get "$user_idx" hy2_auth)"
    geo_tag="$(state_get_server_tag)"

    auth_enc="$(urlencode "$hy2_auth")"
    sni_enc="$(urlencode "$domain")"
    remark_enc="$(urlencode "${geo_tag} | Hysteria2 (UDP/BBR)")"

    uri="hy2://${auth_enc}@${domain}:443/?sni=${sni_enc}&alpn=h3#${remark_enc}"

    printf '%s|%s|%s|%s\n' \
        "Hysteria2 (UDP/BBR)" \
        "UDP/BBR" \
        "Быстрый QUIC-канал на UDP 443 (работает там, где не ограничен QUIC)" \
        "$uri"
}
