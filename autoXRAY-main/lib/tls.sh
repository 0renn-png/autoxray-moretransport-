#!/bin/bash
# Управление TLS-сертификатами (acme.sh, Let's Encrypt -> ZeroSSL, группа autoxray-cert, privkey 640)

[[ -n "${_AUTOXRAY_TLS_LOADED:-}" ]] && return 0
_AUTOXRAY_TLS_LOADED=1

_AUTOXRAY_TLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${_AUTOXRAY_TLS_DIR}/common.sh"
# shellcheck source=lib/validate.sh
source "${_AUTOXRAY_TLS_DIR}/validate.sh"

tls_setup_cert_group() {
    if ! getent group "$AUTOXRAY_CERT_GROUP" >/dev/null 2>&1; then
        if command -v groupadd >/dev/null 2>&1; then
            groupadd -r "$AUTOXRAY_CERT_GROUP" || {
                log_err "Не удалось создать группу ${AUTOXRAY_CERT_GROUP}."
                return 1
            }
        else
            log_err "Утилита groupadd недоступна."
            return 1
        fi
    fi

    local parent_dir
    parent_dir="$(dirname "$AUTOXRAY_CERT_DIR")"
    if [[ ! -d "$parent_dir" ]]; then
        ensure_dir "$parent_dir" "755" "root:root" || return 1
    else
        # Гарантируем право входа (execute) для участников группы autoxray-cert
        local parent_mode
        parent_mode="$(stat -c '%a' "$parent_dir" 2>/dev/null || echo '755')"
        if [[ "$parent_mode" == "700" ]]; then
            chmod 755 "$parent_dir" 2>/dev/null || true
        fi
    fi

    ensure_dir "$AUTOXRAY_CERT_DIR" "750" "root:${AUTOXRAY_CERT_GROUP}" || return 1
    return 0
}

tls_add_user_to_cert_group() {
    local username="$1"
    [[ -n "$username" ]] || return 1

    tls_setup_cert_group || return 1

    if id "$username" >/dev/null 2>&1; then
        usermod -aG "$AUTOXRAY_CERT_GROUP" "$username" || {
            log_warn "Не удалось добавить пользователя '${username}' в группу ${AUTOXRAY_CERT_GROUP}."
            return 1
        }
        _autoxray_log_file "TLS" "Added user ${username} to group ${AUTOXRAY_CERT_GROUP}"
    fi
    return 0
}

_tls_enforce_cert_perms() {
    local cert_dir="${1:-$AUTOXRAY_CERT_DIR}"
    local fullchain="${cert_dir}/fullchain.pem"
    local privkey="${cert_dir}/privkey.pem"

    tls_setup_cert_group || return 1
    ensure_dir "$cert_dir" "750" "root:${AUTOXRAY_CERT_GROUP}" || return 1
    if [[ -f "$fullchain" ]]; then
        chown "root:${AUTOXRAY_CERT_GROUP}" "$fullchain"
        chmod 644 "$fullchain"
    fi
    if [[ -f "$privkey" ]]; then
        chown "root:${AUTOXRAY_CERT_GROUP}" "$privkey"
        chmod 640 "$privkey"
    fi
    return 0
}

_tls_ensure_account_email() {
    local email="$1"
    local acme_home="${HOME:-/root}"
    local acc_conf="${acme_home}/.acme.sh/account.conf"

    [[ -n "$email" ]] || return 0
    [[ "$email" == *@example.com ]] && return 0

    if [[ -f "$acc_conf" ]]; then
        if grep -qE "ACCOUNT_EMAIL=.*example\.com" "$acc_conf" 2>/dev/null; then
            sed -i "s|^ACCOUNT_EMAIL=.*|ACCOUNT_EMAIL='${email}'|" "$acc_conf"
            rm -f "${acme_home}/.acme.sh/ca/acme-v02.api.letsencrypt.org/directory/account.json" 2>/dev/null || true
        elif ! grep -q "^ACCOUNT_EMAIL=" "$acc_conf" 2>/dev/null; then
            printf "ACCOUNT_EMAIL='%s'\n" "$email" >> "$acc_conf"
        elif grep -qE "^ACCOUNT_EMAIL=['\"]?['\"]?$" "$acc_conf" 2>/dev/null; then
            sed -i "s|^ACCOUNT_EMAIL=.*|ACCOUNT_EMAIL='${email}'|" "$acc_conf"
        fi
    fi
    return 0
}

tls_install_acme() {
    local email="${1:-}"
    local acme_home="${HOME:-/root}"
    export HOME="$acme_home"
    local acme_bin="${HOME}/.acme.sh/acme.sh"

    if [[ -x "$acme_bin" ]]; then
        [[ -n "$email" ]] && _tls_ensure_account_email "$email"
        return 0
    fi

    if [[ -z "$email" || "$email" == *@example.com ]]; then
        log_err "tls_install_acme: не задан корректный email (домен example.com запрещён Let's Encrypt)."
        return 1
    fi

    log_info "Установка acme.sh..."
    if curl -fsSL --connect-timeout 10 https://raw.githubusercontent.com/acmesh-official/acme.sh/master/acme.sh \
        | sh -s -- --install-online -m "$email" >> "$AUTOXRAY_INSTALL_LOG" 2>&1; then
        :
    fi

    if [[ ! -x "$acme_bin" ]]; then
        log_warn "Повторная попытка установки acme.sh через get.acme.sh..."
        curl -fsSL --connect-timeout 10 https://get.acme.sh \
            | sh -s "email=${email}" >> "$AUTOXRAY_INSTALL_LOG" 2>&1 || true
    fi

    if [[ ! -x "$acme_bin" ]]; then
        log_err "Не удалось установить acme.sh! Проверьте доступ в интернет и лог: ${AUTOXRAY_INSTALL_LOG}"
        return 1
    fi

    _tls_ensure_account_email "$email"
    log_ok "acme.sh успешно установлен."
    return 0
}

tls_issue_cert() {
    local domain="$1"
    if [[ -z "$domain" ]]; then
        log_err "tls_issue_cert: домен не задан."
        return 1
    fi

    local email="mail@${domain}"
    local fullchain="${AUTOXRAY_CERT_DIR}/fullchain.pem"
    local privkey="${AUTOXRAY_CERT_DIR}/privkey.pem"

    export HOME=/root
    local acme_bin="${HOME}/.acme.sh/acme.sh"

    tls_setup_cert_group || return 1
    tls_install_acme "$email" || return 1
    ensure_dir "/var/www/html" "755" || return 1

    # Проверяем существующий сертификат на соответствие домену и срок >= 7 дней
    if [[ -s "$fullchain" && -s "$privkey" ]]; then
        if openssl x509 -in "$fullchain" -noout -checkhost "$domain" >/dev/null 2>&1 \
           && openssl x509 -in "$fullchain" -noout -checkend 604800 >/dev/null 2>&1; then
            _tls_enforce_cert_perms || return 1
            log_ok "Действующий сертификат для ${domain} уже установлен (права privkey.pem: 640)."
            return 0
        fi
        log_warn "Существующий сертификат не подходит для ${domain} или истекает менее чем через 7 дней — перевыпускаем..."
        rm -f "$fullchain" "$privkey"
    fi

    # Удаляем старые домены из acme.sh, если домен изменился
    local old_conf old_dom
    for old_conf in "${HOME}/.acme.sh"/*/*.conf; do
        [[ -f "$old_conf" ]] || continue
        grep -q "^Le_Domain=" "$old_conf" 2>/dev/null || continue
        old_dom="$(grep -m1 "^Le_Domain=" "$old_conf" | cut -d'=' -f2 | tr -d "'\"")"
        if [[ -n "$old_dom" && "$old_dom" != "$domain" ]]; then
            log_info "Удаляем старый домен ${old_dom} из acme.sh..."
            "$acme_bin" --remove -d "$old_dom" --ecc >/dev/null 2>&1 || true
            "$acme_bin" --remove -d "$old_dom" >/dev/null 2>&1 || true
            rm -rf "${HOME}/.acme.sh/${old_dom}_ecc" "${HOME}/.acme.sh/${old_dom}"
        fi
    done

    _tls_ensure_account_email "$email"
    "$acme_bin" --register-account -m "$email" --server letsencrypt >> "$AUTOXRAY_INSTALL_LOG" 2>&1 || true

    log_info "Выпуск TLS-сертификата для ${domain} (Let's Encrypt -> ZeroSSL, ec-384)..."
    local acme_rc=0
    "$acme_bin" --issue -d "$domain" -w /var/www/html --server letsencrypt --accountemail "$email" --keylength ec-384 \
        >> "$AUTOXRAY_INSTALL_LOG" 2>&1 || acme_rc=$?

    if [[ "$acme_rc" -ne 0 && "$acme_rc" -ne 2 ]]; then
        log_warn "Let's Encrypt не выдал сертификат (код ${acme_rc}), пробуем ZeroSSL..."
        "$acme_bin" --register-account -m "$email" --server zerossl >> "$AUTOXRAY_INSTALL_LOG" 2>&1 || true
        acme_rc=0
        "$acme_bin" --issue -d "$domain" -w /var/www/html --server zerossl --accountemail "$email" --keylength ec-384 \
            >> "$AUTOXRAY_INSTALL_LOG" 2>&1 || acme_rc=$?
    fi

    if [[ "$acme_rc" -ne 0 && "$acme_rc" -ne 2 ]]; then
        log_err "Не удалось выпустить сертификат для ${domain}. Проверьте A/AAAA-записи DNS и доступность порта 80."
        tail -n 15 "$AUTOXRAY_INSTALL_LOG" >&2 2>/dev/null || true
        return 1
    fi

    local reload_cmd
    reload_cmd="chown root:${AUTOXRAY_CERT_GROUP} ${fullchain} ${privkey}; chmod 644 ${fullchain}; chmod 640 ${privkey}; systemctl reload nginx >/dev/null 2>&1 || true; systemctl restart xray >/dev/null 2>&1 || true"

    if ! "$acme_bin" --install-cert -d "$domain" --ecc \
        --fullchain-file "$fullchain" \
        --key-file "$privkey" \
        --reloadcmd "$reload_cmd" >> "$AUTOXRAY_INSTALL_LOG" 2>&1; then
        log_err "Ошибка установки сертификата через acme.sh --install-cert."
        return 1
    fi

    _tls_enforce_cert_perms || return 1

    if [[ ! -s "$fullchain" || ! -s "$privkey" ]]; then
        log_err "Файлы сертификата отсутствуют или пусты после выпуска!"
        return 1
    fi

    log_ok "Сертификат для ${domain} выпущен и установлен (privkey.pem: 640 root:${AUTOXRAY_CERT_GROUP})."
    return 0
}

tls_issue_cert_for_domain() {
    local domain="$1"
    local cert_dir="$2"

    if [[ -z "$domain" || -z "$cert_dir" ]]; then
        log_err "tls_issue_cert_for_domain: требуются домен и директория сертификата."
        return 1
    fi

    local email="mail@${domain}"
    local fullchain="${cert_dir}/fullchain.pem"
    local privkey="${cert_dir}/privkey.pem"

    export HOME=/root
    local acme_bin="${HOME}/.acme.sh/acme.sh"

    tls_setup_cert_group || return 1
    ensure_dir "$cert_dir" "750" "root:${AUTOXRAY_CERT_GROUP}" || return 1
    tls_install_acme "$email" || return 1
    ensure_dir "/var/www/html" "755" || return 1

    # Проверяем существующий сертификат в указанной директории
    if [[ -s "$fullchain" && -s "$privkey" ]]; then
        if openssl x509 -in "$fullchain" -noout -checkhost "$domain" >/dev/null 2>&1 \
           && openssl x509 -in "$fullchain" -noout -checkend 604800 >/dev/null 2>&1; then
            _tls_enforce_cert_perms "$cert_dir" || return 1
            log_ok "Действующий сертификат для ${domain} уже установлен в ${cert_dir} (privkey.pem: 640)."
            return 0
        fi
        log_warn "Сертификат в ${cert_dir} не подходит для ${domain} или скоро истекает — перевыпускаем..."
        rm -f "$fullchain" "$privkey"
    fi

    # ВАЖНО: не удаляем сертификаты основного домена из ~/.acme.sh!
    _tls_ensure_account_email "$email"
    "$acme_bin" --register-account -m "$email" --server letsencrypt >> "$AUTOXRAY_INSTALL_LOG" 2>&1 || true

    log_info "Выпуск дополнительного TLS-сертификата для ${domain} (Let's Encrypt -> ZeroSSL, ec-384)..."
    local acme_rc=0
    "$acme_bin" --issue -d "$domain" -w /var/www/html --server letsencrypt --accountemail "$email" --keylength ec-384 \
        >> "$AUTOXRAY_INSTALL_LOG" 2>&1 || acme_rc=$?

    if [[ "$acme_rc" -ne 0 && "$acme_rc" -ne 2 ]]; then
        log_warn "Let's Encrypt не выдал сертификат для ${domain} (код ${acme_rc}), пробуем ZeroSSL..."
        "$acme_bin" --register-account -m "$email" --server zerossl >> "$AUTOXRAY_INSTALL_LOG" 2>&1 || true
        acme_rc=0
        "$acme_bin" --issue -d "$domain" -w /var/www/html --server zerossl --accountemail "$email" --keylength ec-384 \
            >> "$AUTOXRAY_INSTALL_LOG" 2>&1 || acme_rc=$?
    fi

    if [[ "$acme_rc" -ne 0 && "$acme_rc" -ne 2 ]]; then
        log_err "Не удалось выпустить сертификат для ${domain}. Проверьте A/AAAA-записи DNS и доступность порта 80."
        tail -n 15 "$AUTOXRAY_INSTALL_LOG" >&2 2>/dev/null || true
        return 1
    fi

    local reload_cmd
    reload_cmd="chown root:${AUTOXRAY_CERT_GROUP} ${fullchain} ${privkey}; chmod 644 ${fullchain}; chmod 640 ${privkey}; systemctl reload nginx >/dev/null 2>&1 || true; systemctl restart xray >/dev/null 2>&1 || true"

    if ! "$acme_bin" --install-cert -d "$domain" --ecc \
        --fullchain-file "$fullchain" \
        --key-file "$privkey" \
        --reloadcmd "$reload_cmd" >> "$AUTOXRAY_INSTALL_LOG" 2>&1; then
        log_err "Ошибка установки сертификата для ${domain} через acme.sh --install-cert."
        return 1
    fi

    _tls_enforce_cert_perms "$cert_dir" || return 1

    if [[ ! -s "$fullchain" || ! -s "$privkey" ]]; then
        log_err "Файлы сертификата для ${domain} отсутствуют или пусты в ${cert_dir}!"
        return 1
    fi

    log_ok "Сертификат для ${domain} установлен в ${cert_dir} (privkey.pem: 640 root:${AUTOXRAY_CERT_GROUP})."
    return 0
}

tls_cert_days_left() {
    local cert="${1:-${AUTOXRAY_CERT_DIR}/fullchain.pem}"
    if [[ ! -s "$cert" ]] || ! command -v openssl >/dev/null 2>&1; then
        printf '%s\n' "-1"
        return 0
    fi

    local end_date end_epoch now_epoch
    end_date="$(openssl x509 -in "$cert" -noout -enddate 2>/dev/null | sed 's/^notAfter=//' || true)"
    if [[ -z "$end_date" ]]; then
        printf '%s\n' "-1"
        return 0
    fi

    end_epoch="$(date -d "$end_date" +%s 2>/dev/null || true)"
    now_epoch="$(date +%s 2>/dev/null || true)"
    if [[ -z "$end_epoch" || -z "$now_epoch" ]]; then
        printf '%s\n' "-1"
        return 0
    fi

    printf '%s\n' "$(( (end_epoch - now_epoch) / 86400 ))"
    return 0
}

tls_cert_info() {
    local cert="${1:-${AUTOXRAY_CERT_DIR}/fullchain.pem}"
    if [[ ! -s "$cert" ]]; then
        printf '%s\n' "Сертификат отсутствует"
        return 0
    fi
    if ! command -v openssl >/dev/null 2>&1; then
        printf '%s\n' "openssl недоступен"
        return 0
    fi

    local issuer end_date end_short days issuer_raw
    issuer_raw="$(openssl x509 -in "$cert" -noout -issuer 2>/dev/null || true)"
    issuer="$(printf '%s\n' "$issuer_raw" | sed -n 's/.*O *= *\([^,/]*\).*/\1/p')"
    issuer="${issuer%%$'\n'*}"
    if [[ -z "$issuer" ]]; then
        issuer="$(printf '%s\n' "$issuer_raw" | sed -n 's/.*CN *= *\([^,/]*\).*/\1/p')"
        issuer="${issuer%%$'\n'*}"
    fi
    [[ -n "$issuer" ]] || issuer="Unknown CA"

    end_date="$(openssl x509 -in "$cert" -noout -enddate 2>/dev/null | sed 's/^notAfter=//' || true)"
    end_short="$(date -d "$end_date" '+%Y-%m-%d' 2>/dev/null || echo "$end_date")"
    days="$(tls_cert_days_left "$cert")"

    printf '%s | до %s (%s дн.)\n' "$issuer" "$end_short" "$days"
    return 0
}
