#!/bin/bash
# AutoXray v2 — Dual-format subscription generator (Base64 .txt, JSON .json, autonomous HTML .html)

[[ -n "${_AUTOXRAY_SUBSCRIPTION_LOADED:-}" ]] && return 0
_AUTOXRAY_SUBSCRIPTION_LOADED=1

_sub_load_protocols() {
    local pdir="${AUTOXRAY_DIR}/protocols"
    [[ -f "${pdir}/vless_xhttp.sh" ]] && source "${pdir}/vless_xhttp.sh"
    [[ -f "${pdir}/vless_vision.sh" ]] && source "${pdir}/vless_vision.sh"
    [[ -f "${pdir}/hysteria2.sh" ]] && source "${pdir}/hysteria2.sh"
    [[ -f "${pdir}/vless_reality.sh" ]] && source "${pdir}/vless_reality.sh"
}

_sub_html_escape() {
    local s="$1"
    s="${s//&/&amp;}"
    s="${s//</&lt;}"
    s="${s//>/&gt;}"
    s="${s//\"/&quot;}"
    s="${s//\'/&#39;}"
    printf '%s' "$s"
}

_sub_badge_class() {
    local badge="$1"
    case "$badge" in
        *PQ-Enc*)        printf 'badge-pq' ;;
        *REALITY*)       printf 'badge-reality' ;;
        *Быстр*)         printf 'badge-fast' ;;
        *Анти-16*)       printf 'badge-anti16k' ;;
        *UDP*|*BBR*)     printf 'badge-udp' ;;
        *Fragment*)      printf 'badge-fragment' ;;
        *Мост*)          printf 'badge-bridge' ;;
        *TCP*|*Vision*)  printf 'badge-tcp' ;;
        *)               printf 'badge-neutral' ;;
    esac
}

_sub_bridge_uuid_for_route() {
    local base_uuid="$1"
    local route_id="$2"
    local hex_route compact g1 g2 g4 g5
    compact="${base_uuid//-/}"
    if [[ ${#compact} -ne 32 ]]; then
        printf '%s' "$base_uuid"
        return 0
    fi
    g1="${compact:0:8}"
    g2="${compact:8:4}"
    g4="${compact:16:4}"
    g5="${compact:20:12}"
    hex_route="$(printf '%04x' "$route_id")"
    printf '%s-%s-%s-%s-%s' "$g1" "$g2" "$hex_route" "$g4" "$g5"
}

_sub_default_extra_stream_up() {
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

_sub_default_extra_packet_up() {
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

_sub_build_direct_node_outbound() {
    local node_json="$1"
    jq -n --argjson n "$node_json" '
      {
        "tag": "proxy",
        "protocol": "vless",
        "settings": (
          {
            "address": $n.address,
            "port": ($n.port | tonumber),
            "id": $n.uuid,
            "encryption": "none"
          } + (if ($n.flow // "") != "" then {"flow": $n.flow} else {} end)
        ),
        "streamSettings": (
          {
            "network": ($n.type // "raw"),
            "security": ($n.security // "tls")
          }
          + (if ($n.type // "raw") == "xhttp" then {
              "xhttpSettings": (
                {
                  "mode": ($n.mode // "stream-up"),
                  "path": (if (($n.path // "/") | startswith("/")) then ($n.path // "/") else "/" + ($n.path // "") end)
                }
                + (if ($n.extra // null) != null then {"extra": $n.extra} else {} end)
              )
            } else {} end)
          + (if ($n.security // "tls") == "tls" then {
              "tlsSettings": {
                "serverName": (if ($n.sni // "") != "" then $n.sni else $n.address end),
                "fingerprint": (if ($n.fp // "") != "" then $n.fp else "firefox" end),
                "alpn": (if (($n.alpn // []) | length) > 0 then $n.alpn else ["h2"] end)
              }
            } else {} end)
        )
      }
    '
}

_sub_load_base_template() {
    local preset="${1:-ru}"
    local tpl_file="${AUTOXRAY_DIR}/templates/routing_ru.json"
    if [[ ! -f "$tpl_file" ]]; then
        log_err "Не найден шаблон маршрутизации: ${tpl_file}"
        return 1
    fi

    jq -c --arg preset "$preset" '
      (.[$preset] // .ru) + {
        "inbounds": .inbounds,
        "outbounds": (.outbounds_tail // [{"tag": "direct", "protocol": "freedom"}, {"tag": "block", "protocol": "blackhole"}])
      }
    ' "$tpl_file"
}

sub_build_user_profile_json() {
    local base_template_json="$1"
    local outbound_json="$2"
    local remark="$3"
    local extra_outbound_json="${4:-}"

    if [[ -n "$extra_outbound_json" && "$extra_outbound_json" != "null" ]]; then
        jq -n \
            --argjson base "$base_template_json" \
            --argjson proxy "$outbound_json" \
            --argjson extra "$extra_outbound_json" \
            --arg remark "$remark" \
            '$base + {
              "outbounds": ([$proxy, $extra] + ($base.outbounds // [{"tag":"direct","protocol":"freedom"},{"tag":"block","protocol":"blackhole"}])),
              "remarks": $remark
            }'
    else
        jq -n \
            --argjson base "$base_template_json" \
            --argjson proxy "$outbound_json" \
            --arg remark "$remark" \
            '$base + {
              "outbounds": ([$proxy] + ($base.outbounds // [{"tag":"direct","protocol":"freedom"},{"tag":"block","protocol":"blackhole"}])),
              "remarks": $remark
            }'
    fi
}

_sub_render_html() {
    local out_file="$1"
    local title="$2"
    local domain="$3"
    local user_name="$4"
    local sub_txt_url="$5"
    local sub_json_url="$6"
    local cards_html="$7"
    local all_links_json="$8"
    local updated_at="$9"

    local tpl_file="${AUTOXRAY_DIR}/templates/subpage.html.tpl"
    if [[ ! -f "$tpl_file" ]]; then
        log_err "Не найден шаблон страницы подписок: ${tpl_file}"
        return 1
    fi

    # Escape </ inside JSON to prevent breaking out of <script>
    local safe_links_json="${all_links_json//<\//<\\/}"

    local tmp_file
    tmp_file="$(mktemp "${out_file}.XXXXXX")"

    if command -v python3 >/dev/null 2>&1; then
        python3 - "$tpl_file" "$tmp_file" \
            "$(_sub_html_escape "$title")" \
            "$(_sub_html_escape "$domain")" \
            "$(_sub_html_escape "$user_name")" \
            "$(_sub_html_escape "$sub_txt_url")" \
            "$(_sub_html_escape "$sub_json_url")" \
            "$cards_html" \
            "$safe_links_json" \
            "$(_sub_html_escape "$updated_at")" <<'PY'
import sys
tpl_path, out_path = sys.argv[1], sys.argv[2]
repl = {
    "__TITLE__": sys.argv[3],
    "__DOMAIN__": sys.argv[4],
    "__USER_NAME__": sys.argv[5],
    "__SUB_TXT_URL__": sys.argv[6],
    "__SUB_JSON_URL__": sys.argv[7],
    "__PROTOCOL_CARDS__": sys.argv[8],
    "__ALL_LINKS_JSON__": sys.argv[9],
    "__UPDATED_AT__": sys.argv[10],
}
with open(tpl_path, "r", encoding="utf-8") as f:
    content = f.read()
for k, v in repl.items():
    content = content.replace(k, v)
with open(out_path, "w", encoding="utf-8", newline="\n") as f:
    f.write(content)
PY
    else
        # Pure awk fallback (safe with arbitrary characters & multiline values via ENVIRON)
        SUB_TITLE="$(_sub_html_escape "$title")" \
        SUB_DOMAIN="$(_sub_html_escape "$domain")" \
        SUB_USER="$(_sub_html_escape "$user_name")" \
        SUB_TXT="$(_sub_html_escape "$sub_txt_url")" \
        SUB_JSON="$(_sub_html_escape "$sub_json_url")" \
        SUB_CARDS="$cards_html" \
        SUB_ALL_JSON="$safe_links_json" \
        SUB_UPDATED="$(_sub_html_escape "$updated_at")" \
        awk '
        function rep(s, pat, val,    pos, out) {
            out = ""
            while ((pos = index(s, pat)) > 0) {
                out = out substr(s, 1, pos - 1) val
                s = substr(s, pos + length(pat))
            }
            return out s
        }
        {
            line = $0
            line = rep(line, "__TITLE__", ENVIRON["SUB_TITLE"])
            line = rep(line, "__DOMAIN__", ENVIRON["SUB_DOMAIN"])
            line = rep(line, "__USER_NAME__", ENVIRON["SUB_USER"])
            line = rep(line, "__SUB_TXT_URL__", ENVIRON["SUB_TXT"])
            line = rep(line, "__SUB_JSON_URL__", ENVIRON["SUB_JSON"])
            line = rep(line, "__PROTOCOL_CARDS__", ENVIRON["SUB_CARDS"])
            line = rep(line, "__ALL_LINKS_JSON__", ENVIRON["SUB_ALL_JSON"])
            line = rep(line, "__UPDATED_AT__", ENVIRON["SUB_UPDATED"])
            print line
        }
        ' "$tpl_file" > "$tmp_file"
    fi

    atomic_write "$out_file" "$tmp_file" 644
}

_sub_append_card() {
    local -n _cards_ref="$1"
    local title="$2"
    local badge="$3"
    local desc="$4"
    local uri="$5"
    local bclass esc_title esc_badge esc_desc esc_uri
    bclass="$(_sub_badge_class "$badge")"
    esc_title="$(_sub_html_escape "$title")"
    esc_badge="$(_sub_html_escape "$badge")"
    esc_desc="$(_sub_html_escape "$desc")"
    esc_uri="$(_sub_html_escape "$uri")"

    _cards_ref+="$(cat <<EOF
    <div class="card proto-card" data-title="${esc_title}">
      <div class="proto-head">
        <div class="proto-title">${esc_title}</div>
        <span class="badge ${bclass}">${esc_badge}</span>
      </div>
      <p class="proto-desc">${esc_desc}</p>
      <div class="code-row">
        <code class="uri-box">${esc_uri}</code>
        <button type="button" class="btn btn-sm" data-action="copy">Копировать</button>
        <button type="button" class="btn btn-sm btn-outline" data-action="qr">QR</button>
      </div>
    </div>
EOF
)"$'\n'
}

_sub_collect_server_user() {
    local user_idx="$1"
    local base_tpl="$2"
    local -n _profiles_json_ref="$3"
    local -n _uris_ref="$4"
    local -n _cards_ref="$5"

    local p_xhttp p_vision p_hy2 p_reality
    p_xhttp="$(state_get_raw 'if .protocols.vless_xhttp.enabled == false then "false" else "true" end')"
    p_vision="$(state_get_raw 'if .protocols.vless_vision.enabled == false then "false" else "true" end')"
    p_hy2="$(state_get_raw 'if .protocols.hysteria2.enabled == false then "false" else "true" end')"
    p_reality="$(state_get_raw 'if .protocols.vless_reality.enabled == true then "true" else "false" end')"

    local mod_list=()
    [[ "$p_xhttp" == "true" ]] && mod_list+=("vless_xhttp")
    [[ "$p_vision" == "true" ]] && mod_list+=("vless_vision")
    [[ "$p_hy2" == "true" ]] && mod_list+=("hysteria2")
    if [[ "$p_reality" == "true" ]] && declare -F proto_vless_reality_client_outbounds >/dev/null 2>&1 && declare -F proto_vless_reality_client_uris >/dev/null 2>&1; then
        mod_list+=("vless_reality")
    fi

    local mod out_arr len j item remark outbound extra_ob prof
    local line title badge desc uri
    for mod in "${mod_list[@]}"; do
        out_arr="$("proto_${mod}_client_outbounds" "$user_idx")"
        len="$(printf '%s' "$out_arr" | jq 'length')"
        for (( j=0; j<len; j++ )); do
            item="$(printf '%s' "$out_arr" | jq -c ".[$j]")"
            remark="$(printf '%s' "$item" | jq -r '.remark')"
            outbound="$(printf '%s' "$item" | jq -c '.outbound')"
            extra_ob="$(printf '%s' "$item" | jq -c '.extra_outbound // empty')"
            prof="$(sub_build_user_profile_json "$base_tpl" "$outbound" "$remark" "$extra_ob")"
            _profiles_json_ref="$(jq -cn --argjson arr "$_profiles_json_ref" --argjson p "$prof" '$arr + [$p]')"
        done

        while IFS= read -r line; do
            [[ -z "$line" ]] && continue
            IFS='|' read -r title badge desc uri <<< "$line"
            [[ -z "$uri" ]] && continue
            _uris_ref+=("$uri")
            _sub_append_card _cards_ref "$title" "$badge" "$desc" "$uri"
        done < <("proto_${mod}_client_uris" "$user_idx")
    done
}

_sub_collect_bridge_xray_user() {
    local user_idx="$1"
    local base_tpl="$2"
    local -n _profiles_json_ref="$3"
    local -n _uris_ref="$4"
    local -n _cards_ref="$5"

    local domain fp path_xhttp raw_uuid base_bridge_uuid node_count enc
    domain="$(state_get_raw '.domain')"
    fp="$(state_get_raw '.fingerprint // "firefox"')"
    path_xhttp="$(state_get_raw '.protocols.vless_xhttp.path // empty')"
    path_xhttp="${path_xhttp#/}"
    enc="$(state_get_raw '.protocols.vless_xhttp.encryption // "none"')"
    [[ -z "$enc" ]] && enc="none"
    raw_uuid="$(state_user_get "$user_idx" uuid)"
    base_bridge_uuid="$(_sub_bridge_uuid_for_route "$raw_uuid" 0)"
    node_count="$(state_bridge_count)"

    local extra_su extra_pu extra_su_enc extra_pu_enc path_enc sni_enc fp_enc enc_param
    extra_su="$(_sub_default_extra_stream_up)"
    extra_pu="$(_sub_default_extra_packet_up)"
    extra_su_enc="$(urlencode "$(printf '%s' "$extra_su" | jq -c .)")"
    extra_pu_enc="$(urlencode "$(printf '%s' "$extra_pu" | jq -c .)")"
    path_enc="$(urlencode "/${path_xhttp}")"
    sni_enc="$(urlencode "$domain")"
    fp_enc="$(urlencode "$fp")"
    enc_param="encryption=$(urlencode "$enc")"

    # Auto-balancer profile when bridge_nodes > 1
    if (( node_count > 1 )); then
        local out_auto prof_auto uri_auto rem_auto
        out_auto="$(jq -n \
            --arg domain "$domain" \
            --arg uuid "$base_bridge_uuid" \
            --arg fp "$fp" \
            --arg path "/${path_xhttp}" \
            --arg enc "$enc" \
            --argjson extra "$extra_su" \
            '{
              "tag": "proxy",
              "protocol": "vless",
              "settings": {"address": $domain, "port": 443, "id": $uuid, "encryption": $enc},
              "streamSettings": {
                "network": "xhttp",
                "security": "tls",
                "tlsSettings": {"serverName": $domain, "alpn": ["h2"], "fingerprint": $fp},
                "xhttpSettings": {"mode": "stream-up", "path": $path, "extra": $extra}
              }
            }')"
        prof_auto="$(sub_build_user_profile_json "$base_tpl" "$out_auto" "🇷🇺 RU>EU Автобалансир")"
        _profiles_json_ref="$(jq -cn --argjson arr "$_profiles_json_ref" --argjson p "$prof_auto" '$arr + [$p]')"

        rem_auto="$(urlencode "🇷🇺 RU>EU Автобалансир")"
        uri_auto="vless://${base_bridge_uuid}@${domain}:443?${enc_param}&security=tls&sni=${sni_enc}&fp=${fp_enc}&alpn=h2&type=xhttp&mode=stream-up&path=${path_enc}&extra=${extra_su_enc}#${rem_auto}"
        _uris_ref+=("$uri_auto")
        _sub_append_card _cards_ref "RU>EU Автобалансир" "Мост" "Автоматический выбор самой быстрой EU-ноды (leastLoad)" "$uri_auto"
    fi

    local i node_json node_name node_uuid node_raw_uri
    local out_x_su out_x_pu out_raw out_dir prof
    local rem_x_su rem_x_pu rem_raw uri_x_su uri_x_pu uri_raw
    for (( i=0; i<node_count; i++ )); do
        node_json="$(state_get ".bridge_nodes[$i]")"
        node_name="$(printf '%s' "$node_json" | jq -r --arg fallback "Node_$((i+1))" 'if (.name // "") != "" then .name else $fallback end')"
        node_raw_uri="$(printf '%s' "$node_json" | jq -r '.raw_uri // ""')"
        node_uuid="$(_sub_bridge_uuid_for_route "$raw_uuid" $((i+1)))"

        out_x_su="$(jq -n \
            --arg domain "$domain" --arg uuid "$node_uuid" --arg fp "$fp" \
            --arg path "/${path_xhttp}" --arg enc "$enc" --argjson extra "$extra_su" \
            '{
              "tag": "proxy",
              "protocol": "vless",
              "settings": {"address": $domain, "port": 443, "id": $uuid, "encryption": $enc},
              "streamSettings": {
                "network": "xhttp",
                "security": "tls",
                "tlsSettings": {"serverName": $domain, "alpn": ["h2"], "fingerprint": $fp},
                "xhttpSettings": {"mode": "stream-up", "path": $path, "extra": $extra}
              }
            }')"
        out_x_pu="$(jq -n \
            --arg domain "$domain" --arg uuid "$node_uuid" --arg fp "$fp" \
            --arg path "/${path_xhttp}" --arg enc "$enc" --argjson extra "$extra_pu" \
            '{
              "tag": "proxy",
              "protocol": "vless",
              "settings": {"address": $domain, "port": 443, "id": $uuid, "encryption": $enc},
              "streamSettings": {
                "network": "xhttp",
                "security": "tls",
                "tlsSettings": {"serverName": $domain, "alpn": ["h2"], "fingerprint": $fp},
                "xhttpSettings": {"mode": "packet-up", "path": $path, "extra": $extra}
              }
            }')"
        out_raw="$(jq -n \
            --arg domain "$domain" --arg uuid "$node_uuid" --arg fp "$fp" \
            '{
              "tag": "proxy",
              "protocol": "vless",
              "settings": {"address": $domain, "port": 443, "id": $uuid, "encryption": "none", "flow": "xtls-rprx-vision"},
              "streamSettings": {
                "network": "raw",
                "security": "tls",
                "tlsSettings": {"serverName": $domain, "fingerprint": $fp}
              }
            }')"
        out_dir="$(_sub_build_direct_node_outbound "$node_json")"

        prof="$(sub_build_user_profile_json "$base_tpl" "$out_x_su" "🇷🇺 RU>EU xhttp (stream-up) | ${node_name}")"
        _profiles_json_ref="$(jq -cn --argjson arr "$_profiles_json_ref" --argjson p "$prof" '$arr + [$p]')"
        prof="$(sub_build_user_profile_json "$base_tpl" "$out_x_pu" "🇷🇺 RU>EU xhttp (packet-up) | ${node_name}")"
        _profiles_json_ref="$(jq -cn --argjson arr "$_profiles_json_ref" --argjson p "$prof" '$arr + [$p]')"
        prof="$(sub_build_user_profile_json "$base_tpl" "$out_raw" "🇷🇺 RU>EU raw | ${node_name}")"
        _profiles_json_ref="$(jq -cn --argjson arr "$_profiles_json_ref" --argjson p "$prof" '$arr + [$p]')"
        prof="$(sub_build_user_profile_json "$base_tpl" "$out_dir" "🇪🇺 Direct EU | ${node_name}")"
        _profiles_json_ref="$(jq -cn --argjson arr "$_profiles_json_ref" --argjson p "$prof" '$arr + [$p]')"

        rem_x_su="$(urlencode "RU>EU_xhttp_su_${node_name}")"
        rem_x_pu="$(urlencode "RU>EU_xhttp_pu_${node_name}")"
        rem_raw="$(urlencode "RU>EU_raw_${node_name}")"

        uri_x_su="vless://${node_uuid}@${domain}:443?${enc_param}&security=tls&sni=${sni_enc}&fp=${fp_enc}&alpn=h2&type=xhttp&mode=stream-up&path=${path_enc}&extra=${extra_su_enc}#${rem_x_su}"
        uri_x_pu="vless://${node_uuid}@${domain}:443?${enc_param}&security=tls&sni=${sni_enc}&fp=${fp_enc}&alpn=h2&type=xhttp&mode=packet-up&path=${path_enc}&extra=${extra_pu_enc}#${rem_x_pu}"
        uri_raw="vless://${node_uuid}@${domain}:443?encryption=none&security=tls&sni=${sni_enc}&fp=${fp_enc}&type=tcp&flow=xtls-rprx-vision#${rem_raw}"

        _uris_ref+=("$uri_x_su")
        _sub_append_card _cards_ref "RU>EU xhttp stream-up (${node_name})" "Мост" "Быстрый XHTTP-маршрут через российский мост к ноде ${node_name}" "$uri_x_su"
        _uris_ref+=("$uri_x_pu")
        _sub_append_card _cards_ref "RU>EU xhttp packet-up (${node_name})" "Анти-16КБ РФ" "Устойчивый к лимитам ТСПУ маршрут через мост к ноде ${node_name}" "$uri_x_pu"
        _uris_ref+=("$uri_raw")
        _sub_append_card _cards_ref "RU>EU raw (${node_name})" "TCP 443" "VLESS RAW TLS Vision через российский мост к ноде ${node_name}" "$uri_raw"
        if [[ -n "$node_raw_uri" ]]; then
            _uris_ref+=("$node_raw_uri")
            _sub_append_card _cards_ref "Direct EU (${node_name})" "Быстрый" "Прямое подключение к зарубежной ноде без моста" "$node_raw_uri"
        fi
    done
}

_sub_collect_bridge_caddy_user() {
    local user_idx="$1"
    local base_tpl="$2"
    local -n _profiles_json_ref="$3"
    local -n _uris_ref="$4"
    local -n _cards_ref="$5"

    local domain node_count
    domain="$(state_get_raw '.domain')"
    node_count="$(state_bridge_count)"

    local -A seen_paths=()
    local i node_json node_name node_uuid node_path node_fp node_extra node_raw_uri
    local bridge_path extra_su extra_pu extra_su_enc extra_pu_enc path_enc sni_enc fp_enc
    local out_x_su out_x_pu out_dir prof rem_su rem_pu uri_su uri_pu

    for (( i=0; i<node_count; i++ )); do
        node_json="$(state_get ".bridge_nodes[$i]")"
        node_name="$(printf '%s' "$node_json" | jq -r --arg fallback "Node_$((i+1))" 'if (.name // "") != "" then .name else $fallback end')"
        node_uuid="$(printf '%s' "$node_json" | jq -r '.uuid')"
        node_path="$(printf '%s' "$node_json" | jq -r '.path // "/"')"
        node_fp="$(printf '%s' "$node_json" | jq -r 'if (.fp // "") != "" then .fp else "firefox" end')"
        node_extra="$(printf '%s' "$node_json" | jq -c '.extra // null')"
        node_raw_uri="$(printf '%s' "$node_json" | jq -r '.raw_uri // ""')"

        [[ "$node_path" == /* ]] || node_path="/${node_path}"
        bridge_path="$node_path"
        if (( node_count > 1 )); then
            if [[ -n "${seen_paths[$node_path]:-}" || "$node_path" == "/" ]]; then
                bridge_path="/n$((i + 1))${node_path%/}"
            fi
            seen_paths["$node_path"]=1
        fi

        if [[ "$node_extra" != "null" && -n "$node_extra" ]]; then
            extra_su="$node_extra"
        else
            extra_su="$(_sub_default_extra_stream_up)"
        fi
        extra_pu="$(_sub_default_extra_packet_up)"

        out_x_su="$(jq -n \
            --arg domain "$domain" --arg uuid "$node_uuid" --arg fp "$node_fp" \
            --arg path "$bridge_path" --argjson extra "$extra_su" \
            '{
              "tag": "proxy",
              "protocol": "vless",
              "settings": {"address": $domain, "port": 443, "id": $uuid, "encryption": "none"},
              "streamSettings": {
                "network": "xhttp",
                "security": "tls",
                "tlsSettings": {"serverName": $domain, "alpn": ["h2"], "fingerprint": $fp},
                "xhttpSettings": {"mode": "stream-up", "path": $path, "extra": $extra}
              }
            }')"
        out_x_pu="$(jq -n \
            --arg domain "$domain" --arg uuid "$node_uuid" --arg fp "$node_fp" \
            --arg path "$bridge_path" --argjson extra "$extra_pu" \
            '{
              "tag": "proxy",
              "protocol": "vless",
              "settings": {"address": $domain, "port": 443, "id": $uuid, "encryption": "none"},
              "streamSettings": {
                "network": "xhttp",
                "security": "tls",
                "tlsSettings": {"serverName": $domain, "alpn": ["h2"], "fingerprint": $fp},
                "xhttpSettings": {"mode": "packet-up", "path": $path, "extra": $extra}
              }
            }')"
        out_dir="$(_sub_build_direct_node_outbound "$node_json")"

        prof="$(sub_build_user_profile_json "$base_tpl" "$out_x_su" "🇷🇺 RU>EU xhttp (stream-up) | ${node_name}")"
        _profiles_json_ref="$(jq -cn --argjson arr "$_profiles_json_ref" --argjson p "$prof" '$arr + [$p]')"
        prof="$(sub_build_user_profile_json "$base_tpl" "$out_x_pu" "🇷🇺 RU>EU xhttp (packet-up) | ${node_name}")"
        _profiles_json_ref="$(jq -cn --argjson arr "$_profiles_json_ref" --argjson p "$prof" '$arr + [$p]')"
        prof="$(sub_build_user_profile_json "$base_tpl" "$out_dir" "🇪🇺 Direct EU | ${node_name}")"
        _profiles_json_ref="$(jq -cn --argjson arr "$_profiles_json_ref" --argjson p "$prof" '$arr + [$p]')"

        path_enc="$(urlencode "$bridge_path")"
        sni_enc="$(urlencode "$domain")"
        fp_enc="$(urlencode "$node_fp")"
        extra_su_enc="$(urlencode "$(printf '%s' "$extra_su" | jq -c .)")"
        extra_pu_enc="$(urlencode "$(printf '%s' "$extra_pu" | jq -c .)")"
        rem_su="$(urlencode "RU>EU_xhttp_su_${node_name}")"
        rem_pu="$(urlencode "RU>EU_xhttp_pu_${node_name}")"

        uri_su="vless://${node_uuid}@${domain}:443?encryption=none&security=tls&sni=${sni_enc}&fp=${fp_enc}&alpn=h2&type=xhttp&mode=stream-up&path=${path_enc}&extra=${extra_su_enc}#${rem_su}"
        uri_pu="vless://${node_uuid}@${domain}:443?encryption=none&security=tls&sni=${sni_enc}&fp=${fp_enc}&alpn=h2&type=xhttp&mode=packet-up&path=${path_enc}&extra=${extra_pu_enc}#${rem_pu}"

        _uris_ref+=("$uri_su")
        _sub_append_card _cards_ref "RU>EU xhttp stream-up (${node_name})" "Мост" "HTTP/2 reverse-proxy мост через Caddy к ноде ${node_name}" "$uri_su"
        _uris_ref+=("$uri_pu")
        _sub_append_card _cards_ref "RU>EU xhttp packet-up (${node_name})" "Анти-16КБ РФ" "Устойчивый к лимитам ТСПУ режим packet-up через Caddy-мост" "$uri_pu"
        if [[ -n "$node_raw_uri" ]]; then
            _uris_ref+=("$node_raw_uri")
            _sub_append_card _cards_ref "Direct EU (${node_name})" "Быстрый" "Прямое подключение к зарубежной ноде без моста" "$node_raw_uri"
        fi
    done
}

sub_build_all() {
    _sub_load_protocols

    local mode domain preset web_path user_count caddy_web_ui updated_at geo_tag
    mode="$(state_get_raw '.mode // "server"')"
    domain="$(state_get_raw '.domain')"
    preset="$(state_get_raw '.routing_preset // "ru"')"
    caddy_web_ui="$(state_get_raw 'if .addons.caddy_web_ui == false then "false" else "true" end')"
    updated_at="$(date '+%Y-%m-%d %H:%M UTC' -u 2>/dev/null || date)"
    geo_tag="$(state_get_server_tag)"

    if [[ -z "$domain" ]]; then
        log_err "Домен не задан в state.json — невозможно собрать подписки."
        return 1
    fi

    web_path="/var/www/${domain}"
    mkdir -p "$web_path"

    local base_tpl
    base_tpl="$(_sub_load_base_template "$preset")" || return 1

    user_count="$(state_user_count)"
    if (( user_count < 1 )); then
        log_err "В state.json нет ни одного пользователя."
        return 1
    fi

    local idx user_name sub_path profiles_json cards_html
    local -a uris=()
    local tmp_json tmp_txt all_links_json joined_uris b64_content page_title

    for (( idx=0; idx<user_count; idx++ )); do
        user_name="$(state_user_get "$idx" name)"
        sub_path="$(state_user_get "$idx" sub_path)"
        if [[ -z "$sub_path" ]]; then
            log_warn "У пользователя #${idx} (${user_name}) пустой sub_path — пропускаю."
            continue
        fi

        profiles_json='[]'
        uris=()
        cards_html=""

        case "$mode" in
            server)
                _sub_collect_server_user "$idx" "$base_tpl" profiles_json uris cards_html
                page_title="AutoXray — ${geo_tag}"
                ;;
            bridge-xray)
                _sub_collect_bridge_xray_user "$idx" "$base_tpl" profiles_json uris cards_html
                page_title="AutoXray — ${geo_tag} Xray-мост"
                ;;
            bridge-caddy)
                _sub_collect_bridge_caddy_user "$idx" "$base_tpl" profiles_json uris cards_html
                page_title="AutoXray — ${geo_tag} Caddy-мост"
                ;;
            *)
                log_err "Неизвестный режим в state.json: ${mode}"
                return 1
                ;;
        esac

        # 1. Write JSON subscription (.json)
        tmp_json="$(mktemp "${web_path}/${sub_path}.json.XXXXXX")"
        printf '%s\n' "$profiles_json" | jq '.' > "$tmp_json"
        if ! validate_json_file "$tmp_json"; then
            rm -f "$tmp_json"
            log_err "Сгенерированный JSON подписки для ${user_name} невалиден!"
            return 1
        fi
        atomic_write "${web_path}/${sub_path}.json" "$tmp_json" 644

        # 2. Write Base64 URI subscription (.txt)
        if (( ${#uris[@]} > 0 )); then
            joined_uris="$(printf '%s\n' "${uris[@]}")"
            joined_uris="${joined_uris%$'\n'}"
            b64_content="$(printf '%s' "$joined_uris" | base64 -w 0 2>/dev/null || printf '%s' "$joined_uris" | base64 | tr -d '\r\n')"
        else
            b64_content=""
        fi
        tmp_txt="$(mktemp "${web_path}/${sub_path}.txt.XXXXXX")"
        printf '%s' "$b64_content" > "$tmp_txt"
        atomic_write "${web_path}/${sub_path}.txt" "$tmp_txt" 644

        # 3. Write autonomous HTML Web UI (.html)
        if [[ "$mode" != "bridge-caddy" || "$caddy_web_ui" == "true" ]]; then
            if (( ${#uris[@]} > 0 )); then
                all_links_json="$(printf '%s\n' "${uris[@]}" | jq -Rsc 'split("\n") | map(select(length > 0))')"
            else
                all_links_json='[]'
            fi
            _sub_render_html \
                "${web_path}/${sub_path}.html" \
                "$page_title" \
                "$domain" \
                "$user_name" \
                "https://${domain}/${sub_path}.txt" \
                "https://${domain}/${sub_path}.json" \
                "$cards_html" \
                "$all_links_json" \
                "$updated_at" || return 1
        fi

        log_ok "Подписки обновлены для пользователя '${user_name}' (${sub_path})."
    done
}

sub_print_user_links() {
    _sub_load_protocols

    local user_idx="${1:-0}"
    local mode domain user_name sub_path caddy_web_ui geo_tag
    mode="$(state_get_raw '.mode // "server"')"
    domain="$(state_get_raw '.domain')"
    user_name="$(state_user_get "$user_idx" name)"
    sub_path="$(state_user_get "$user_idx" sub_path)"
    caddy_web_ui="$(state_get_raw 'if .addons.caddy_web_ui == false then "false" else "true" end')"
    geo_tag="$(state_get_server_tag 2>/dev/null || echo '🌐')"

    if [[ -z "$domain" || -z "$sub_path" ]]; then
        log_err "Не удалось получить домен или sub_path для пользователя #${user_idx}."
        return 1
    fi

    echo ""
    echo -e "${CYAN}╭──────────────────────────────────────────────────────────────╮${NC}"
    echo -e "${CYAN}│${NC}  ${BOLD}Подписки: ${user_name}${NC}  ${DIM}│${NC}  ${mode}  ${DIM}│${NC}  ${BOLD}${geo_tag}${NC}"
    echo -e "${CYAN}╰──────────────────────────────────────────────────────────────╯${NC}"
    echo -e "  ${BOLD}${GRN}1. Base64 URI (.txt)${NC} ${DIM}— универсальная (v2RayTun, v2rayNG, Hiddify, Throne, v2rayN, Karing)${NC}"
    echo -e "     ${CYAN}https://${domain}/${sub_path}.txt${NC}"
    echo ""
    echo -e "  ${BOLD}${YEL}2. JSON (.json)${NC} ${DIM}— только для Happ / Xray (встроенный роутинг и Fragment)${NC}"
    echo -e "     ${CYAN}https://${domain}/${sub_path}.json${NC}"
    if [[ "$mode" != "bridge-caddy" || "$caddy_web_ui" == "true" ]]; then
        echo ""
        echo -e "  ${BOLD}${BLUE}3. Web-страница (.html)${NC} ${DIM}— открыть в БРАУЗЕРЕ (не сканировать в VPN-клиенте)${NC}"
        echo -e "     ${CYAN}https://${domain}/${sub_path}.html${NC}"
    fi

    echo ""
    echo -e "${BOLD}${CYAN}  Отдельные конфигурации${NC}"
    echo -e "${DIM}  ────────────────────────────────────────────────────────────${NC}"
    local base_tpl profiles_json='[]' cards_html=""
    local -a uris=()
    base_tpl="$(_sub_load_base_template "$(state_get_raw '.routing_preset // "ru"')")" || return 1

    case "$mode" in
        server)       _sub_collect_server_user "$user_idx" "$base_tpl" profiles_json uris cards_html ;;
        bridge-xray)  _sub_collect_bridge_xray_user "$user_idx" "$base_tpl" profiles_json uris cards_html ;;
        bridge-caddy) _sub_collect_bridge_caddy_user "$user_idx" "$base_tpl" profiles_json uris cards_html ;;
    esac

    local u label_part
    if (( ${#uris[@]} > 0 )); then
        for u in "${uris[@]}"; do
            label_part="${u##*#}"
            if declare -F urldecode >/dev/null 2>&1 && [[ -n "$label_part" && "$label_part" != "$u" ]]; then
                label_part="$(urldecode "$label_part")"
            else
                label_part="конфигурация"
            fi
            echo -e "  ${GRN}•${NC} ${BOLD}${label_part}${NC}"
            echo -e "    ${DIM}${u}${NC}"
        done
    else
        echo -e "  ${YEL}(нет активных конфигураций)${NC}"
    fi

    local telemt_enabled telemt_secret
    telemt_enabled="$(state_get_raw 'if .addons.telemt.enabled == true then "true" else "false" end')"
    telemt_secret="$(state_get_raw '.addons.telemt.secret // empty')"
    if [[ "$telemt_enabled" == "true" && -n "$telemt_secret" ]]; then
        echo ""
        echo -e "  ${BOLD}${YEL}Telegram Web Proxy:${NC}"
        echo -e "     ${GRN}tg://webproxy?server=${domain}&secret=${telemt_secret}${NC}"
    fi
    echo ""
}
