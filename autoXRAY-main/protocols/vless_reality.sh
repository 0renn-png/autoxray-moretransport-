#!/bin/bash
# AutoXray v2 — Protocol module: VLESS + REALITY (Vision + XHTTP + optional ML-DSA-65)

[[ -n "${_AUTOXRAY_PROTO_VLESS_REALITY_LOADED:-}" ]] && return 0
_AUTOXRAY_PROTO_VLESS_REALITY_LOADED=1

proto_vless_reality_init_secrets() {
    local priv pub sid xhttp_path enabled mode local_target sni target m_seed m_verify

    priv="$(state_get_raw '.protocols.vless_reality.private_key // empty')"
    pub="$(state_get_raw '.protocols.vless_reality.public_key // empty')"
    sid="$(state_get_raw '.protocols.vless_reality.short_id // empty')"
    xhttp_path="$(state_get_raw '.protocols.vless_reality.xhttp_path // empty')"
    enabled="$(state_get_raw 'if .protocols.vless_reality.enabled == null then "" else (.protocols.vless_reality.enabled | tostring) end')"
    mode="$(state_get_raw '.protocols.vless_reality.mode // empty')"
    local_target="$(state_get_raw 'if .protocols.vless_reality.local_target == null then "" else (.protocols.vless_reality.local_target | tostring) end')"
    sni="$(state_get_raw 'if .protocols.vless_reality.sni == null then "__UNSET__" else .protocols.vless_reality.sni end')"
    target="$(state_get_raw 'if .protocols.vless_reality.target == null then "__UNSET__" else .protocols.vless_reality.target end')"
    m_seed="$(state_get_raw 'if .protocols.vless_reality.mldsa65_seed == null then "__UNSET__" else .protocols.vless_reality.mldsa65_seed end')"
    m_verify="$(state_get_raw 'if .protocols.vless_reality.mldsa65_verify == null then "__UNSET__" else .protocols.vless_reality.mldsa65_verify end')"

    if [[ -z "$priv" || -z "$pub" ]]; then
        if ! command -v xray >/dev/null 2>&1; then
            log_err "Команда xray не найдена — невозможно сгенерировать ключи REALITY x25519."
            return 1
        fi
        local raw_keys
        raw_keys="$(xray x25519 2>&1)" || {
            log_err "Ошибка выполнения xray x25519: ${raw_keys}"
            return 1
        }
        # Поддерживаем все форматы вывода Xray:
        # старый (Private key / Public key), v25+ (PrivateKey / Password) и v26+ (PrivateKey / Password (PublicKey))
        # Используем tolower($0) и [^:]*: для совместимости с mawk в Debian
        priv="$(printf '%s\n' "$raw_keys" | awk '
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
        pub="$(printf '%s\n' "$raw_keys" | awk '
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
        if [[ -z "$priv" || -z "$pub" ]]; then
            log_err "Не удалось распарсить пару ключей из вывода xray x25519:"
            log_err "$raw_keys"
            return 1
        fi
        state_set '.protocols.vless_reality.private_key = $priv | .protocols.vless_reality.public_key = $pub' \
            --arg priv "$priv" --arg pub "$pub"
        log_info "Сгенерирована пара ключей x25519 для VLESS REALITY."
    fi

    if [[ -z "$sid" ]]; then
        sid="$(gen_random_str 16 '0-9a-f')"
        state_set '.protocols.vless_reality.short_id = $sid' --arg sid "$sid"
    fi

    if [[ -z "$xhttp_path" ]]; then
        xhttp_path="$(gen_random_str 6 'a-z0-9')"
        state_set '.protocols.vless_reality.xhttp_path = $p' --arg p "$xhttp_path"
    fi

    [[ -z "$enabled" ]] && state_set '.protocols.vless_reality.enabled = false'
    [[ -z "$mode" ]] && state_set '.protocols.vless_reality.mode = "dual_sni"'
    [[ -z "$local_target" ]] && state_set '.protocols.vless_reality.local_target = true'
    [[ "$sni" == "__UNSET__" ]] && state_set '.protocols.vless_reality.sni = ""'
    [[ "$target" == "__UNSET__" ]] && state_set '.protocols.vless_reality.target = ""'
    [[ "$m_seed" == "__UNSET__" ]] && state_set '.protocols.vless_reality.mldsa65_seed = ""'
    [[ "$m_verify" == "__UNSET__" ]] && state_set '.protocols.vless_reality.mldsa65_verify = ""'
    return 0
}

proto_vless_reality_check_sni() {
    local sni="${1:-}"
    sni="${sni#https://}"
    sni="${sni#http://}"
    sni="${sni%%/*}"
    sni="${sni%%:*}"
    sni="${sni,,}"

    if [[ -z "$sni" ]]; then
        log_err "SNI не может быть пустым." >&2
        return 1
    fi

    local bad
    for bad in microsoft.com google.com apple.com yahoo.com cloudflare.com github.com amazon.com; do
        if [[ "$sni" == "$bad" || "$sni" == *."$bad" ]]; then
            log_warn "ВНИМАНИЕ: '${sni}' входит в список шаблонных доменов под повышенным вниманием ТСПУ! Рекомендуется 2-й поддомен ClouDNS или редкий SNI из вашей AS." >&2
            break
        fi
    done

    local my_ip="" resolved_ips="" is_local="false"
    if declare -F get_public_ipv4 >/dev/null 2>&1; then
        my_ip="$(get_public_ipv4 2>/dev/null || true)"
    fi

    if command -v dig >/dev/null 2>&1; then
        resolved_ips="$(dig +short A "$sni" 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' || true)"
    elif command -v getent >/dev/null 2>&1; then
        resolved_ips="$(getent ahostsv4 "$sni" 2>/dev/null | awk '{print $1}' | sort -u || true)"
    fi

    if [[ -n "$my_ip" && -n "$resolved_ips" ]]; then
        while IFS= read -r ip; do
            if [[ "$ip" == "$my_ip" ]]; then
                is_local="true"
                break
            fi
        done <<< "$resolved_ips"
    fi

    if [[ "$is_local" == "true" ]]; then
        log_ok "SNI '${sni}' указывает на IP этого сервера (${my_ip}) — локальный режим (self-steal / 2-я A-запись)." >&2
        printf 'local\n'
        return 0
    fi

    log_info "Проверка TLS 1.3 и ALPN h2 для внешнего SNI '${sni}'..." >&2
    if command -v openssl >/dev/null 2>&1; then
        local probe_out=""
        if command -v timeout >/dev/null 2>&1; then
            probe_out="$(timeout 8 openssl s_client -connect "${sni}:443" -servername "$sni" -tls1_3 -alpn h2 </dev/null 2>&1 || true)"
        else
            probe_out="$(openssl s_client -connect "${sni}:443" -servername "$sni" -tls1_3 -alpn h2 </dev/null 2>&1 || true)"
        fi
        if printf '%s' "$probe_out" | grep -qiE 'TLSv1\.3' && printf '%s' "$probe_out" | grep -qiE 'ALPN protocol:[[:space:]]*h2'; then
            log_ok "Внешний SNI '${sni}' поддерживает TLS 1.3 и ALPN h2." >&2
        else
            log_warn "Внешний SNI '${sni}' не подтвердил TLS 1.3 + ALPN h2! Проверьте доступность домена перед использованием." >&2
        fi
    else
        log_warn "openssl не найден — проверка TLS 1.3 для '${sni}' пропущена." >&2
    fi

    printf 'external\n'
    return 0
}

proto_vless_reality_configure() {
    local mode="${1:-dual_sni}"
    local sni="${2:-}"
    local enable_mldsa65="${3:-false}"
    local domain

    domain="$(state_get_raw '.domain')"
    proto_vless_reality_init_secrets || return 1

    sni="${sni#https://}"
    sni="${sni#http://}"
    sni="${sni%%/*}"
    sni="${sni%%:*}"
    sni="${sni,,}"

    local m_seed="" m_verify=""
    case "$enable_mldsa65" in
        true|on|enable|1|yes|y|Y)
            if ! command -v xray >/dev/null 2>&1; then
                log_err "Команда xray не найдена — невозможно сгенерировать ключи ML-DSA-65."
                return 1
            fi
            local raw_pq
            raw_pq="$(xray mldsa65 2>&1)" || {
                log_err "Ошибка выполнения xray mldsa65: ${raw_pq}"
                return 1
            }
            m_seed="$(printf '%s\n' "$raw_pq" | awk '
                {
                    low = tolower($0)
                    if (low ~ /^[ \t]*seed[^:]*:/) {
                        val = $0
                        sub(/^[^:]*:[ \t]*/, "", val)
                        gsub(/[ \t\r]+$/, "", val)
                        print val
                        exit
                    }
                }
            ')"
            m_verify="$(printf '%s\n' "$raw_pq" | awk '
                {
                    low = tolower($0)
                    if (low ~ /^[ \t]*verify[^:]*:/) {
                        val = $0
                        sub(/^[^:]*:[ \t]*/, "", val)
                        gsub(/[ \t\r]+$/, "", val)
                        print val
                        exit
                    }
                }
            ')"
            if [[ -z "$m_seed" || -z "$m_verify" ]]; then
                log_err "Не удалось извлечь Seed/Verify из вывода xray mldsa65:"
                log_err "$raw_pq"
                return 1
            fi
            log_ok "Сгенерирована постквантовая подпись ML-DSA-65 для VLESS REALITY."
            ;;
        *)
            m_seed=""
            m_verify=""
            ;;
    esac

    local local_target="true" target=""
    case "$mode" in
        self_steal)
            [[ -z "$sni" ]] && sni="$domain"
            if [[ -z "$sni" ]]; then
                log_err "Домен не задан для режима self_steal."
                return 1
            fi
            local_target="true"
            target="127.0.0.1:9443"
            log_info "REALITY настроен в режиме self_steal на домене ${sni} (target ${target})."
            ;;
        dual_sni)
            if [[ -z "$sni" ]]; then
                log_err "Укажите SNI для режима dual_sni."
                return 1
            fi
            local sni_kind
            sni_kind="$(proto_vless_reality_check_sni "$sni")" || return 1
            if [[ "$sni_kind" == "local" ]]; then
                local_target="true"
                target="127.0.0.1:9443"
                if declare -F tls_issue_cert_for_domain >/dev/null 2>&1; then
                    tls_issue_cert_for_domain "$sni" "${AUTOXRAY_CERT_DIR}/reality" || {
                        log_err "Не удалось выпустить TLS-сертификат для 2-го домена REALITY (${sni})."
                        return 1
                    }
                else
                    log_warn "tls_issue_cert_for_domain недоступна — убедитесь, что сертификат в ${AUTOXRAY_CERT_DIR}/reality существует."
                fi
                if declare -F decoy_generate >/dev/null 2>&1; then
                    mkdir -p "/var/www/${sni}"
                    decoy_generate "/var/www/${sni}"
                fi
            else
                local_target="false"
                target="${sni}:443"
            fi
            log_info "REALITY настроен в режиме dual_sni (${sni}, local_target=${local_target}, target=${target})."
            ;;
        *)
            log_err "Неизвестный режим REALITY: ${mode} (ожидается dual_sni или self_steal)."
            return 1
            ;;
    esac

    state_set '
        .protocols.vless_reality.enabled = true
        | .protocols.vless_reality.mode = $mode
        | .protocols.vless_reality.sni = $sni
        | .protocols.vless_reality.target = $target
        | .protocols.vless_reality.local_target = $lt
        | .protocols.vless_reality.mldsa65_seed = $ms
        | .protocols.vless_reality.mldsa65_verify = $mv
    ' \
        --arg mode "$mode" \
        --arg sni "$sni" \
        --arg target "$target" \
        --argjson lt "$local_target" \
        --arg ms "$m_seed" \
        --arg mv "$m_verify"

    log_ok "VLESS REALITY активирован (${mode}, SNI: ${sni})."
}

proto_vless_reality_disable() {
    state_set '.protocols.vless_reality.enabled = false'
    log_ok "VLESS REALITY выключен."
}

proto_vless_reality_server_inbounds() {
    local mode sni target local_target priv sid xhttp_path m_seed
    local clients_vision clients_xhttp use_xver2="false"

    mode="$(state_get_raw '.protocols.vless_reality.mode // "dual_sni"')"
    sni="$(state_get_raw '.protocols.vless_reality.sni // empty')"
    target="$(state_get_raw '.protocols.vless_reality.target // empty')"
    local_target="$(state_get_raw 'if .protocols.vless_reality.local_target == false then "false" else "true" end')"
    priv="$(state_get_raw '.protocols.vless_reality.private_key // empty')"
    sid="$(state_get_raw '.protocols.vless_reality.short_id // empty')"
    xhttp_path="$(state_get_raw '.protocols.vless_reality.xhttp_path // empty')"
    xhttp_path="${xhttp_path#/}"
    m_seed="$(state_get_raw '.protocols.vless_reality.mldsa65_seed // empty')"

    if [[ -z "$target" ]]; then
        if [[ "$mode" == "self_steal" || "$local_target" == "true" ]]; then
            target="127.0.0.1:9443"
        else
            target="${sni}:443"
        fi
    fi

    if [[ "$mode" == "self_steal" || "$local_target" == "true" ]]; then
        use_xver2="true"
    fi

    clients_vision="$(state_get '[.users[] | {id: .uuid, flow: "xtls-rprx-vision"}]')"
    clients_xhttp="$(state_get '[.users[] | {id: .uuid}]')"

    jq -n \
        --arg sni "$sni" \
        --arg target "$target" \
        --arg priv "$priv" \
        --arg sid "$sid" \
        --arg path "/${xhttp_path}" \
        --arg m_seed "$m_seed" \
        --argjson xver2 "$use_xver2" \
        --argjson clients_vision "$clients_vision" \
        --argjson clients_xhttp "$clients_xhttp" \
        '[
          {
            "tag": "vsRAWrealityVISION",
            "port": 2443,
            "listen": "127.0.0.1",
            "protocol": "vless",
            "settings": {
              "clients": $clients_vision,
              "decryption": "none",
              "fallbacks": [
                {
                  "dest": "127.0.0.1:2444",
                  "xver": 2
                }
              ]
            },
            "streamSettings": {
              "network": "raw",
              "security": "reality",
              "sockopt": {
                "acceptProxyProtocol": true
              },
              "realitySettings": (
                {
                  "show": false,
                  "target": $target,
                  "xver": (if $xver2 then 2 else 0 end),
                  "serverNames": [
                    $sni
                  ],
                  "privateKey": $priv,
                  "shortIds": [
                    $sid
                  ]
                } + (if $m_seed != "" then {"mldsa65Seed": $m_seed} else {} end)
              )
            },
            "sniffing": {
              "enabled": true,
              "destOverride": [
                "http",
                "tls",
                "quic"
              ]
            }
          },
          {
            "tag": "vsXHTTPreality",
            "port": 2444,
            "listen": "127.0.0.1",
            "protocol": "vless",
            "settings": {
              "clients": $clients_xhttp,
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
                "acceptProxyProtocol": true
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

proto_vless_reality_client_outbounds() {
    local user_idx="${1:-0}"
    local domain uuid fp mode sni local_target pub sid xhttp_path m_verify connect_addr geo_tag

    domain="$(state_get_raw '.domain')"
    uuid="$(state_user_get "$user_idx" uuid)"
    fp="$(state_get_raw '.fingerprint // "firefox"')"
    geo_tag="$(state_get_server_tag)"
    mode="$(state_get_raw '.protocols.vless_reality.mode // "dual_sni"')"
    sni="$(state_get_raw '.protocols.vless_reality.sni // empty')"
    local_target="$(state_get_raw 'if .protocols.vless_reality.local_target == false then "false" else "true" end')"
    pub="$(state_get_raw '.protocols.vless_reality.public_key // empty')"
    sid="$(state_get_raw '.protocols.vless_reality.short_id // empty')"
    xhttp_path="$(state_get_raw '.protocols.vless_reality.xhttp_path // empty')"
    xhttp_path="${xhttp_path#/}"
    m_verify="$(state_get_raw '.protocols.vless_reality.mldsa65_verify // empty')"

    if [[ "$local_target" == "true" || "$mode" == "self_steal" ]]; then
        connect_addr="${sni:-$domain}"
    else
        connect_addr="$domain"
    fi

    jq -n \
        --arg addr "$connect_addr" \
        --arg sni "${sni:-$domain}" \
        --arg uuid "$uuid" \
        --arg fp "$fp" \
        --arg geo "$geo_tag" \
        --arg pbk "$pub" \
        --arg sid "$sid" \
        --arg path "/${xhttp_path}" \
        --arg pqv "$m_verify" \
        '
        (
          {
            "serverName": $sni,
            "fingerprint": $fp,
            "publicKey": $pbk,
            "shortId": $sid,
            "spiderX": "/"
          } + (if $pqv != "" then {"mldsa65Verify": $pqv} else {} end)
        ) as $rs |
        [
          {
            "remark": ($geo + " | VLESS REALITY Vision"),
            "outbound": {
              "tag": "proxy",
              "protocol": "vless",
              "settings": {
                "address": $addr,
                "port": 443,
                "id": $uuid,
                "encryption": "none",
                "flow": "xtls-rprx-vision"
              },
              "streamSettings": {
                "network": "raw",
                "security": "reality",
                "realitySettings": $rs
              }
            }
          },
          {
            "remark": ($geo + " | VLESS REALITY XHTTP"),
            "outbound": {
              "tag": "proxy",
              "protocol": "vless",
              "settings": {
                "address": $addr,
                "port": 443,
                "id": $uuid,
                "encryption": "none"
              },
              "streamSettings": {
                "network": "xhttp",
                "xhttpSettings": {
                  "mode": "auto",
                  "path": $path
                },
                "security": "reality",
                "realitySettings": $rs
              }
            }
          }
        ]
        '
}

proto_vless_reality_client_uris() {
    local user_idx="${1:-0}"
    local domain uuid fp mode sni local_target pub sid xhttp_path m_verify connect_addr geo_tag
    local sni_enc fp_enc pbk_enc sid_enc path_enc pqv_param rem_v rem_x uri_v uri_x pq_note=""

    domain="$(state_get_raw '.domain')"
    uuid="$(state_user_get "$user_idx" uuid)"
    fp="$(state_get_raw '.fingerprint // "firefox"')"
    geo_tag="$(state_get_server_tag)"
    mode="$(state_get_raw '.protocols.vless_reality.mode // "dual_sni"')"
    sni="$(state_get_raw '.protocols.vless_reality.sni // empty')"
    local_target="$(state_get_raw 'if .protocols.vless_reality.local_target == false then "false" else "true" end')"
    pub="$(state_get_raw '.protocols.vless_reality.public_key // empty')"
    sid="$(state_get_raw '.protocols.vless_reality.short_id // empty')"
    xhttp_path="$(state_get_raw '.protocols.vless_reality.xhttp_path // empty')"
    xhttp_path="${xhttp_path#/}"
    m_verify="$(state_get_raw '.protocols.vless_reality.mldsa65_verify // empty')"

    if [[ "$local_target" == "true" || "$mode" == "self_steal" ]]; then
        connect_addr="${sni:-$domain}"
    else
        connect_addr="$domain"
    fi

    sni_enc="$(urlencode "${sni:-$domain}")"
    fp_enc="$(urlencode "$fp")"
    pbk_enc="$(urlencode "$pub")"
    sid_enc="$(urlencode "$sid")"
    path_enc="$(urlencode "/${xhttp_path}")"

    pqv_param=""
    if [[ -n "$m_verify" ]]; then
        pqv_param="&pqv=$(urlencode "$m_verify")"
        pq_note=" + ML-DSA-65"
    fi

    rem_v="$(urlencode "${geo_tag} | VLESS REALITY Vision")"
    rem_x="$(urlencode "${geo_tag} | VLESS REALITY XHTTP")"

    uri_v="vless://${uuid}@${connect_addr}:443?encryption=none&security=reality&sni=${sni_enc}&fp=${fp_enc}&pbk=${pbk_enc}&sid=${sid_enc}&spx=%2F&type=tcp&flow=xtls-rprx-vision${pqv_param}#${rem_v}"
    uri_x="vless://${uuid}@${connect_addr}:443?encryption=none&security=reality&sni=${sni_enc}&fp=${fp_enc}&pbk=${pbk_enc}&sid=${sid_enc}&spx=%2F&type=xhttp&mode=auto&path=${path_enc}${pqv_param}#${rem_x}"

    printf '%s|%s|%s|%s\n' \
        "VLESS REALITY Vision${pq_note}" \
        "REALITY Vision" \
        "Маскировка TLS 1.3 REALITY + Vision на порту 443 TCP${pq_note}" \
        "$uri_v"
    printf '%s|%s|%s|%s\n' \
        "VLESS REALITY XHTTP${pq_note}" \
        "REALITY XHTTP" \
        "Маскировка TLS 1.3 REALITY + XHTTP (mode: auto)${pq_note}" \
        "$uri_x"
}
