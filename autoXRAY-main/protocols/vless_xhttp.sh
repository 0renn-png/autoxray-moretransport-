#!/bin/bash
# AutoXray v2 — Protocol module: VLESS + XHTTP + TLS (+ parallel PQ VLESS Encryption)

[[ -n "${_AUTOXRAY_PROTO_VLESS_XHTTP_LOADED:-}" ]] && return 0
_AUTOXRAY_PROTO_VLESS_XHTTP_LOADED=1

proto_vless_xhttp_init_secrets() {
    local current_path enc_path current_enc current_dec enc_enabled enabled
    current_path="$(state_get_raw '.protocols.vless_xhttp.path // empty')"
    enc_path="$(state_get_raw '.protocols.vless_xhttp.enc_path // empty')"
    current_enc="$(state_get_raw '.protocols.vless_xhttp.encryption // empty')"
    current_dec="$(state_get_raw '.protocols.vless_xhttp.decryption // empty')"
    enc_enabled="$(state_get_raw 'if .protocols.vless_xhttp.enc_enabled == null then "" else (.protocols.vless_xhttp.enc_enabled | tostring) end')"
    enabled="$(state_get_raw 'if .protocols.vless_xhttp.enabled == null then "" else (.protocols.vless_xhttp.enabled | tostring) end')"

    if [[ -z "$current_path" ]]; then
        current_path="$(gen_random_str 6 'a-z0-9')"
        state_set '.protocols.vless_xhttp.path = $p' --arg p "$current_path"
        log_info "Сгенерирован путь XHTTP: /${current_path}"
    fi

    if [[ -z "$enc_path" || "$enc_path" == "$current_path" ]]; then
        enc_path="$(gen_random_str 6 'a-z0-9')"
        while [[ "$enc_path" == "$current_path" ]]; do
            enc_path="$(gen_random_str 6 'a-z0-9')"
        done
        state_set '.protocols.vless_xhttp.enc_path = $p' --arg p "$enc_path"
        log_info "Сгенерирован путь XHTTP PQ-Enc: /${enc_path}"
    fi

    if [[ -z "$enc_enabled" ]]; then
        state_set '.protocols.vless_xhttp.enc_enabled = false'
    fi
    if [[ -z "$current_enc" ]]; then
        state_set '.protocols.vless_xhttp.encryption = "none"'
    fi
    if [[ -z "$current_dec" ]]; then
        state_set '.protocols.vless_xhttp.decryption = "none"'
    fi
    if [[ -z "$enabled" ]]; then
        state_set '.protocols.vless_xhttp.enabled = true'
    fi
}

proto_vless_xhttp_toggle_encryption() {
    local action="${1:-}"
    case "$action" in
        on|enable|true)
            if ! command -v xray >/dev/null 2>&1; then
                log_err "Команда xray не найдена — невозможно сгенерировать ключи VLESS Encryption."
                return 1
            fi

            local current_path enc_path raw_out dec_val enc_val
            current_path="$(state_get_raw '.protocols.vless_xhttp.path // empty')"
            enc_path="$(state_get_raw '.protocols.vless_xhttp.enc_path // empty')"

            if [[ -z "$enc_path" || "$enc_path" == "$current_path" ]]; then
                enc_path="$(gen_random_str 6 'a-z0-9')"
                while [[ "$enc_path" == "$current_path" ]]; do
                    enc_path="$(gen_random_str 6 'a-z0-9')"
                done
            fi

            raw_out="$(xray vlessenc 2>&1)" || {
                log_err "Ошибка выполнения xray vlessenc: ${raw_out}"
                return 1
            }

            # Предпочитаем квантово-устойчивый mlkem768x25519plus (tolower для совместимости с mawk в Debian)
            dec_val="$(printf '%s\n' "$raw_out" | awk '
                {
                    low = tolower($0)
                    if (low ~ /decryption/ && low ~ /mlkem768x25519plus/) {
                        if (match(low, /mlkem768x25519plus[^" \t\r]*/)) {
                            print substr($0, RSTART, RLENGTH)
                            exit
                        }
                    }
                }
            ')"
            enc_val="$(printf '%s\n' "$raw_out" | awk '
                {
                    low = tolower($0)
                    if (low ~ /encryption/ && low ~ /mlkem768x25519plus/) {
                        if (match(low, /mlkem768x25519plus[^" \t\r]*/)) {
                            print substr($0, RSTART, RLENGTH)
                            exit
                        }
                    }
                }
            ')"

            if [[ -z "$dec_val" || -z "$enc_val" ]]; then
                log_err "Не удалось извлечь пару ключей mlkem768x25519plus из вывода xray vlessenc."
                return 1
            fi

            state_set '.protocols.vless_xhttp.enc_enabled = true | .protocols.vless_xhttp.enc_path = $p | .protocols.vless_xhttp.decryption = $d | .protocols.vless_xhttp.encryption = $e' \
                --arg p "$enc_path" --arg d "$dec_val" --arg e "$enc_val"
            log_ok "Параллельный VLESS Encryption (mlkem768x25519plus) включён на /${enc_path} (127.0.0.1:3334). Обычный XHTTP на 3333 сохранён."
            ;;
        off|disable|false)
            state_set '.protocols.vless_xhttp.enc_enabled = false | .protocols.vless_xhttp.decryption = "none" | .protocols.vless_xhttp.encryption = "none"'
            log_ok "Параллельный VLESS Encryption выключен (обычный XHTTP продолжает работать)."
            ;;
        *)
            log_err "Использование: proto_vless_xhttp_toggle_encryption <on|off>"
            return 1
            ;;
    esac
}

proto_vless_xhttp_server_inbounds() {
    local path_xhttp enc_path enc_enabled dec clients_json
    path_xhttp="$(state_get_raw '.protocols.vless_xhttp.path // empty')"
    path_xhttp="${path_xhttp#/}"
    enc_path="$(state_get_raw '.protocols.vless_xhttp.enc_path // empty')"
    enc_path="${enc_path#/}"
    enc_enabled="$(state_get_raw 'if .protocols.vless_xhttp.enc_enabled == true then "true" else "false" end')"
    dec="$(state_get_raw '.protocols.vless_xhttp.decryption // "none"')"
    [[ -z "$dec" ]] && dec="none"

    clients_json="$(state_get '[.users[] | {id: .uuid}]')"

    local add_enc="false"
    if [[ "$enc_enabled" == "true" && "$dec" != "none" && -n "$enc_path" ]]; then
        add_enc="true"
    fi

    jq -n \
        --arg path "/${path_xhttp}" \
        --arg enc_path "/${enc_path}" \
        --arg dec "$dec" \
        --argjson add_enc "$add_enc" \
        --argjson clients "$clients_json" \
        '
        [
          {
            "tag": "vsXHTTPtls",
            "port": 3333,
            "listen": "127.0.0.1",
            "protocol": "vless",
            "settings": {
              "clients": $clients,
              "decryption": "none"
            },
            "streamSettings": {
              "network": "xhttp",
              "xhttpSettings": {
                "mode": "auto",
                "path": $path
              },
              "security": "none",
              "sockopt": {
                "acceptProxyProtocol": false,
                "trustedXForwardedFor": [
                  "X-Real-IP"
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
        ] + (if $add_enc then [
          {
            "tag": "vsXHTTPtlsEnc",
            "port": 3334,
            "listen": "127.0.0.1",
            "protocol": "vless",
            "settings": {
              "clients": $clients,
              "decryption": $dec
            },
            "streamSettings": {
              "network": "xhttp",
              "xhttpSettings": {
                "mode": "auto",
                "path": $enc_path
              },
              "security": "none",
              "sockopt": {
                "acceptProxyProtocol": false,
                "trustedXForwardedFor": [
                  "X-Real-IP"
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
        ] else [] end)
        '
}

_proto_vless_xhttp_extra_stream_up() {
    jq -n '{
      "noGRPCHeader": true,
      "xPaddingBytes": "150-400",
      "scMaxEachPostBytes": 500000,
      "scMinPostsIntervalMs": "5-15",
      "scMaxBufferedPosts": 20,
      "scStreamUpServerSecs": "90-180",
      "xmux": {
        "maxConcurrency": "2-4",
        "cMaxReuseTimes": "800-1500",
        "hMaxReusableSecs": "900-1200"
      }
    }'
}

_proto_vless_xhttp_extra_packet_up() {
    jq -n '{
      "noGRPCHeader": true,
      "xPaddingBytes": "100-500",
      "scMaxEachPostBytes": 500000,
      "scMinPostsIntervalMs": "10-30",
      "xmux": {
        "maxConcurrency": "1-2",
        "cMaxReuseTimes": "100-250",
        "hMaxReusableSecs": "60-120"
      }
    }'
}

proto_vless_xhttp_client_outbounds() {
    local user_idx="${1:-0}"
    local domain uuid fp path_xhttp enc_path enc_enabled enc extra_su extra_pu geo_tag

    domain="$(state_get_raw '.domain')"
    uuid="$(state_user_get "$user_idx" uuid)"
    fp="$(state_get_raw '.fingerprint // "firefox"')"
    geo_tag="$(state_get_server_tag)"
    path_xhttp="$(state_get_raw '.protocols.vless_xhttp.path // empty')"
    path_xhttp="${path_xhttp#/}"
    enc_path="$(state_get_raw '.protocols.vless_xhttp.enc_path // empty')"
    enc_path="${enc_path#/}"
    enc_enabled="$(state_get_raw 'if .protocols.vless_xhttp.enc_enabled == true then "true" else "false" end')"
    enc="$(state_get_raw '.protocols.vless_xhttp.encryption // "none"')"
    [[ -z "$enc" ]] && enc="none"

    local add_enc="false"
    if [[ "$enc_enabled" == "true" && "$enc" != "none" && -n "$enc_path" ]]; then
        add_enc="true"
    fi

    extra_su="$(_proto_vless_xhttp_extra_stream_up)"
    extra_pu="$(_proto_vless_xhttp_extra_packet_up)"

    jq -n \
        --arg domain "$domain" \
        --arg uuid "$uuid" \
        --arg fp "$fp" \
        --arg geo "$geo_tag" \
        --arg path "/${path_xhttp}" \
        --arg enc_path "/${enc_path}" \
        --arg enc "$enc" \
        --argjson add_enc "$add_enc" \
        --argjson extra_su "$extra_su" \
        --argjson extra_pu "$extra_pu" \
        '
        [
          {
            "remark": ($geo + " | XHTTP TLS (stream-up)"),
            "outbound": {
              "tag": "proxy",
              "protocol": "vless",
              "settings": {
                "address": $domain,
                "port": 443,
                "id": $uuid,
                "encryption": "none"
              },
              "streamSettings": {
                "network": "xhttp",
                "xhttpSettings": {
                  "mode": "stream-up",
                  "path": $path,
                  "extra": $extra_su
                },
                "security": "tls",
                "tlsSettings": {
                  "serverName": $domain,
                  "alpn": [
                    "h2"
                  ],
                  "fingerprint": $fp
                }
              }
            }
          },
          {
            "remark": ($geo + " | XHTTP TLS (packet-up)"),
            "outbound": {
              "tag": "proxy",
              "protocol": "vless",
              "settings": {
                "address": $domain,
                "port": 443,
                "id": $uuid,
                "encryption": "none"
              },
              "streamSettings": {
                "network": "xhttp",
                "xhttpSettings": {
                  "mode": "packet-up",
                  "path": $path,
                  "extra": $extra_pu
                },
                "security": "tls",
                "tlsSettings": {
                  "serverName": $domain,
                  "alpn": [
                    "h2"
                  ],
                  "fingerprint": $fp
                }
              }
            }
          }
        ] + (if $add_enc then [
          {
            "remark": ($geo + " | VLESS XHTTP PQ-Enc (stream-up)"),
            "outbound": {
              "tag": "proxy",
              "protocol": "vless",
              "settings": {
                "address": $domain,
                "port": 443,
                "id": $uuid,
                "encryption": $enc
              },
              "streamSettings": {
                "network": "xhttp",
                "xhttpSettings": {
                  "mode": "stream-up",
                  "path": $enc_path,
                  "extra": $extra_su
                },
                "security": "tls",
                "tlsSettings": {
                  "serverName": $domain,
                  "alpn": [
                    "h2"
                  ],
                  "fingerprint": $fp
                }
              }
            }
          },
          {
            "remark": ($geo + " | VLESS XHTTP PQ-Enc (packet-up)"),
            "outbound": {
              "tag": "proxy",
              "protocol": "vless",
              "settings": {
                "address": $domain,
                "port": 443,
                "id": $uuid,
                "encryption": $enc
              },
              "streamSettings": {
                "network": "xhttp",
                "xhttpSettings": {
                  "mode": "packet-up",
                  "path": $enc_path,
                  "extra": $extra_pu
                },
                "security": "tls",
                "tlsSettings": {
                  "serverName": $domain,
                  "alpn": [
                    "h2"
                  ],
                  "fingerprint": $fp
                }
              }
            }
          }
        ] else [] end)
        '
}

proto_vless_xhttp_client_uris() {
    local user_idx="${1:-0}"
    local domain uuid fp path_xhttp enc_path enc_enabled enc geo_tag
    local path_enc enc_path_enc sni_enc fp_enc enc_param extra_su_enc extra_pu_enc
    local uri_su uri_pu remark_su remark_pu

    domain="$(state_get_raw '.domain')"
    uuid="$(state_user_get "$user_idx" uuid)"
    fp="$(state_get_raw '.fingerprint // "firefox"')"
    geo_tag="$(state_get_server_tag)"
    path_xhttp="$(state_get_raw '.protocols.vless_xhttp.path // empty')"
    path_xhttp="${path_xhttp#/}"
    enc_path="$(state_get_raw '.protocols.vless_xhttp.enc_path // empty')"
    enc_path="${enc_path#/}"
    enc_enabled="$(state_get_raw 'if .protocols.vless_xhttp.enc_enabled == true then "true" else "false" end')"
    enc="$(state_get_raw '.protocols.vless_xhttp.encryption // "none"')"
    [[ -z "$enc" ]] && enc="none"

    path_enc="$(urlencode "/${path_xhttp}")"
    sni_enc="$(urlencode "$domain")"
    fp_enc="$(urlencode "$fp")"

    extra_su_enc="$(urlencode "$(_proto_vless_xhttp_extra_stream_up | jq -c .)")"
    extra_pu_enc="$(urlencode "$(_proto_vless_xhttp_extra_packet_up | jq -c .)")"

    remark_su="$(urlencode "${geo_tag} | VLESS XHTTP TLS stream-up")"
    remark_pu="$(urlencode "${geo_tag} | VLESS XHTTP TLS packet-up")"

    uri_su="vless://${uuid}@${domain}:443?encryption=none&security=tls&sni=${sni_enc}&fp=${fp_enc}&alpn=h2&type=xhttp&mode=stream-up&path=${path_enc}&extra=${extra_su_enc}#${remark_su}"
    uri_pu="vless://${uuid}@${domain}:443?encryption=none&security=tls&sni=${sni_enc}&fp=${fp_enc}&alpn=h2&type=xhttp&mode=packet-up&path=${path_enc}&extra=${extra_pu_enc}#${remark_pu}"

    printf '%s|%s|%s|%s\n' \
        "VLESS XHTTP TLS (stream-up)" \
        "Быстрый" \
        "Максимальная скорость загрузки и отдачи через HTTP/2" \
        "$uri_su"
    printf '%s|%s|%s|%s\n' \
        "VLESS XHTTP TLS (packet-up)" \
        "Анти-16КБ РФ" \
        "Устойчив к лимитам ТСПУ ~16 КБ на длинные потоки" \
        "$uri_pu"

    if [[ "$enc_enabled" == "true" && "$enc" != "none" && -n "$enc_path" ]]; then
        local pq_rem_su pq_rem_pu pq_uri_su pq_uri_pu enc_encoded
        enc_path_enc="$(urlencode "/${enc_path}")"
        enc_encoded="$(urlencode "$enc")"
        pq_rem_su="$(urlencode "${geo_tag} | VLESS XHTTP PQ-Enc stream-up")"
        pq_rem_pu="$(urlencode "${geo_tag} | VLESS XHTTP PQ-Enc packet-up")"

        pq_uri_su="vless://${uuid}@${domain}:443?encryption=${enc_encoded}&security=tls&sni=${sni_enc}&fp=${fp_enc}&alpn=h2&type=xhttp&mode=stream-up&path=${enc_path_enc}&extra=${extra_su_enc}#${pq_rem_su}"
        pq_uri_pu="vless://${uuid}@${domain}:443?encryption=${enc_encoded}&security=tls&sni=${sni_enc}&fp=${fp_enc}&alpn=h2&type=xhttp&mode=packet-up&path=${enc_path_enc}&extra=${extra_pu_enc}#${pq_rem_pu}"

        printf '%s|%s|%s|%s\n' \
            "VLESS XHTTP PQ-Enc (stream-up)" \
            "PQ-Enc Быстрый" \
            "Параллельный канал с постквантовым шифрованием mlkem768x25519plus (stream-up)" \
            "$pq_uri_su"
        printf '%s|%s|%s|%s\n' \
            "VLESS XHTTP PQ-Enc (packet-up)" \
            "PQ-Enc Анти-16КБ" \
            "Параллельный канал PQ-Enc с защитой от лимитов ТСПУ ~16 КБ (packet-up)" \
            "$pq_uri_pu"
    fi
}
