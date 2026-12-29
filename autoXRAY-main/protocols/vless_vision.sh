#!/bin/bash
# AutoXray v2 — Protocol module: VLESS + RAW + TLS + Vision (+ optional Fragment profile)

[[ -n "${_AUTOXRAY_PROTO_VLESS_VISION_LOADED:-}" ]] && return 0
_AUTOXRAY_PROTO_VLESS_VISION_LOADED=1

proto_vless_vision_init_secrets() {
    local enabled frag
    enabled="$(state_get_raw 'if .protocols.vless_vision.enabled == null then "" else (.protocols.vless_vision.enabled | tostring) end')"
    frag="$(state_get_raw 'if .protocols.vless_vision.fragment_profile == null then "" else (.protocols.vless_vision.fragment_profile | tostring) end')"

    if [[ -z "$enabled" ]]; then
        state_set '.protocols.vless_vision.enabled = true'
    fi
    if [[ -z "$frag" ]]; then
        state_set '.protocols.vless_vision.fragment_profile = true'
    fi
}

proto_vless_vision_server_inbounds() {
    local clients_json cert_file key_file cipher_suites
    clients_json="$(state_get '[.users[] | {id: .uuid, flow: "xtls-rprx-vision"}]')"
    cert_file="${AUTOXRAY_CERT_DIR}/fullchain.pem"
    key_file="${AUTOXRAY_CERT_DIR}/privkey.pem"
    cipher_suites="TLS_ECDHE_ECDSA_WITH_CHACHA20_POLY1305_SHA256:TLS_ECDHE_RSA_WITH_CHACHA20_POLY1305_SHA256:TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384:TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384:TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256:TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256"

    jq -n \
        --arg cert "$cert_file" \
        --arg key "$key_file" \
        --arg ciphers "$cipher_suites" \
        --argjson clients "$clients_json" \
        '[
          {
            "tag": "vsRAWtlsVISION",
            "port": 1443,
            "listen": "127.0.0.1",
            "protocol": "vless",
            "settings": {
              "clients": $clients,
              "decryption": "none",
              "fallbacks": [
                {
                  "dest": "/dev/shm/nginx.sock",
                  "xver": 2
                }
              ]
            },
            "streamSettings": {
              "network": "raw",
              "security": "tls",
              "sockopt": {
                "acceptProxyProtocol": true
              },
              "tlsSettings": {
                "certificates": [
                  {
                    "certificateFile": $cert,
                    "keyFile": $key
                  }
                ],
                "minVersion": "1.2",
                "cipherSuites": $ciphers,
                "alpn": [
                  "h2",
                  "http/1.1"
                ]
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

proto_vless_vision_client_outbounds() {
    local user_idx="${1:-0}"
    local domain uuid fp frag_enabled geo_tag

    domain="$(state_get_raw '.domain')"
    uuid="$(state_user_get "$user_idx" uuid)"
    fp="$(state_get_raw '.fingerprint // "firefox"')"
    geo_tag="$(state_get_server_tag)"
    frag_enabled="$(state_get_raw 'if .protocols.vless_vision.fragment_profile == true then "true" else "false" end')"

    jq -n \
        --arg domain "$domain" \
        --arg uuid "$uuid" \
        --arg fp "$fp" \
        --arg geo "$geo_tag" \
        --argjson frag "$frag_enabled" \
        '
        [
          {
            "remark": ($geo + " | VLESS RAW TLS VISION"),
            "outbound": {
              "tag": "proxy",
              "protocol": "vless",
              "settings": {
                "address": $domain,
                "port": 443,
                "id": $uuid,
                "encryption": "none",
                "flow": "xtls-rprx-vision"
              },
              "streamSettings": {
                "network": "raw",
                "security": "tls",
                "tlsSettings": {
                  "serverName": $domain,
                  "fingerprint": $fp
                }
              }
            }
          }
        ] + (if $frag then [
          {
            "remark": ($geo + " | VLESS RAW TLS VISION (Fragment)"),
            "outbound": {
              "tag": "proxy",
              "protocol": "vless",
              "settings": {
                "address": $domain,
                "port": 443,
                "id": $uuid,
                "encryption": "none",
                "flow": "xtls-rprx-vision"
              },
              "streamSettings": {
                "network": "raw",
                "security": "tls",
                "tlsSettings": {
                  "serverName": $domain,
                  "fingerprint": $fp
                },
                "sockopt": {
                  "dialerProxy": "fragment"
                }
              }
            },
            "extra_outbound": {
              "tag": "fragment",
              "protocol": "freedom",
              "settings": {
                "fragment": {
                  "packets": "tlshello",
                  "length": "10-30",
                  "interval": "10-20"
                }
              }
            }
          }
        ] else [] end)
        '
}

proto_vless_vision_client_uris() {
    local user_idx="${1:-0}"
    local domain uuid fp sni_enc fp_enc remark_enc uri geo_tag

    domain="$(state_get_raw '.domain')"
    uuid="$(state_user_get "$user_idx" uuid)"
    fp="$(state_get_raw '.fingerprint // "firefox"')"
    geo_tag="$(state_get_server_tag)"

    sni_enc="$(urlencode "$domain")"
    fp_enc="$(urlencode "$fp")"
    remark_enc="$(urlencode "${geo_tag} | VLESS RAW TLS VISION")"

    uri="vless://${uuid}@${domain}:443?encryption=none&security=tls&sni=${sni_enc}&fp=${fp_enc}&type=tcp&flow=xtls-rprx-vision#${remark_enc}"

    printf '%s|%s|%s|%s\n' \
        "VLESS RAW TLS VISION" \
        "TCP 443" \
        "Минимальная задержка на ШПД (доп. профиль Fragment доступен в JSON-подписке)" \
        "$uri"
}
