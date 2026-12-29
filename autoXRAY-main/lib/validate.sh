#!/bin/bash
# Атомарная запись файлов, резервное копирование, валидация конфигов и автооткат

[[ -n "${_AUTOXRAY_VALIDATE_LOADED:-}" ]] && return 0
_AUTOXRAY_VALIDATE_LOADED=1

_AUTOXRAY_VALIDATE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${_AUTOXRAY_VALIDATE_DIR}/common.sh"

backup_file() {
    local src="$1"
    if [[ -z "$src" || ! -f "$src" ]]; then
        return 0
    fi

    ensure_dir "$AUTOXRAY_BACKUP_DIR" "700" || return 1

    local base ts backup_path
    base="$(basename "$src")"
    ts="$(date '+%Y%m%d_%H%M%S')"
    backup_path="${AUTOXRAY_BACKUP_DIR}/${base}.${ts}.$$.bak"

    if cp -p "$src" "$backup_path"; then
        _autoxray_log_file "BACKUP" "$src -> $backup_path"
        printf '%s\n' "$backup_path"
        return 0
    fi

    log_err "Не удалось создать резервную копию файла: ${src}"
    return 1
}

atomic_write() {
    local target="$1"
    local tmp_file="$2"
    local mode="${3:-}"
    local owner="${4:-}"

    if [[ -z "$target" || -z "$tmp_file" || ! -e "$tmp_file" ]]; then
        log_err "atomic_write: неверные аргументы (target='${target}', tmp='${tmp_file}')."
        return 1
    fi

    local target_dir
    target_dir="$(dirname "$target")"
    ensure_dir "$target_dir" || return 1

    local stage_tmp
    stage_tmp="$(mktemp "${target_dir}/.autoxray.tmp.XXXXXX")" || {
        log_err "atomic_write: не удалось создать временный файл в ${target_dir}."
        return 1
    }

    if ! cp "$tmp_file" "$stage_tmp"; then
        rm -f "$stage_tmp"
        log_err "atomic_write: ошибка копирования ${tmp_file} -> ${stage_tmp}."
        return 1
    fi

    if [[ -n "$owner" ]]; then
        if ! chown "$owner" "$stage_tmp"; then
            rm -f "$stage_tmp"
            log_err "atomic_write: ошибка chown ${owner} ${stage_tmp}."
            return 1
        fi
    fi

    if [[ -n "$mode" ]]; then
        if ! chmod "$mode" "$stage_tmp"; then
            rm -f "$stage_tmp"
            log_err "atomic_write: ошибка chmod ${mode} ${stage_tmp}."
            return 1
        fi
    fi

    if ! mv -f "$stage_tmp" "$target"; then
        rm -f "$stage_tmp"
        log_err "atomic_write: ошибка перемещения ${stage_tmp} -> ${target}."
        return 1
    fi

    if [[ "$tmp_file" != "$target" ]]; then
        rm -f "$tmp_file" 2>/dev/null || true
    fi

    return 0
}

validate_json_file() {
    local file="$1"
    if [[ -z "$file" || ! -s "$file" ]]; then
        log_err "JSON-файл отсутствует или пуст: ${file}"
        return 1
    fi
    if ! command -v jq >/dev/null 2>&1; then
        log_err "Утилита jq не установлена — невозможна проверка JSON."
        return 1
    fi
    if ! jq empty "$file" >/dev/null 2>&1; then
        log_err "Ошибка синтаксиса JSON в файле: ${file}"
        jq empty "$file" 2>&1 | head -n 5 >&2 || true
        return 1
    fi
    return 0
}

validate_nginx_config() {
    if ! command -v nginx >/dev/null 2>&1; then
        log_err "Nginx не установлен — невозможна проверка конфигурации."
        return 1
    fi
    if ! nginx -t >> "$AUTOXRAY_INSTALL_LOG" 2>&1; then
        log_err "Ошибка конфигурации Nginx (nginx -t):"
        nginx -t 2>&1 | tail -n 10 >&2 || true
        return 1
    fi
    return 0
}

validate_caddy_config() {
    if ! command -v caddy >/dev/null 2>&1; then
        log_err "Caddy не установлен — невозможна проверка конфигурации."
        return 1
    fi
    if [[ ! -s "$CADDY_CONF" ]]; then
        log_err "Файл Caddyfile отсутствует или пуст: ${CADDY_CONF}"
        return 1
    fi
    if ! caddy validate --config "$CADDY_CONF" >> "$AUTOXRAY_INSTALL_LOG" 2>&1; then
        log_err "Ошибка конфигурации Caddy (caddy validate):"
        caddy validate --config "$CADDY_CONF" 2>&1 | tail -n 10 >&2 || true
        return 1
    fi
    return 0
}

validate_xray_config() {
    local cfg="${1:-$XRAY_CONFIG_FILE}"
    validate_json_file "$cfg" || return 1

    if ! command -v xray >/dev/null 2>&1; then
        log_err "Xray не установлен — невозможна проверка конфигурации."
        return 1
    fi
    local test_rc=0
    xray run -test -c "$cfg" >> "$AUTOXRAY_INSTALL_LOG" 2>&1 || test_rc=$?

    # Возвращаем владельца /var/log/xray/error.log пользователю директории (защита после xray run -test от root)
    if [[ -d /var/log/xray && -f /var/log/xray/error.log ]]; then
        local log_owner
        log_owner="$(stat -c '%U:%G' /var/log/xray 2>/dev/null || true)"
        if [[ -n "$log_owner" && "$log_owner" != "root:root" ]]; then
            chown "$log_owner" /var/log/xray/error.log 2>/dev/null || true
        fi
    fi

    if (( test_rc != 0 )); then
        log_err "Ошибка конфигурации Xray (xray run -test -c ${cfg}):"
        xray run -test -c "$cfg" 2>&1 | tail -n 15 >&2 || true
        return 1
    fi
    return 0
}

_autoxray_restore_backup() {
    local target="$1"
    local had_old="$2"
    local backup_path="$3"

    if [[ "$had_old" == "true" && -n "$backup_path" && -f "$backup_path" ]]; then
        cp -p "$backup_path" "$target" 2>/dev/null || cp -f "$backup_path" "$target" 2>/dev/null || true
        log_warn "Восстановлена предыдущая версия ${target} из ${backup_path}."
    elif [[ "$had_old" == "false" ]]; then
        rm -f "$target" 2>/dev/null || true
        log_warn "Удалён новый невалидный файл ${target}."
    fi
}

safe_apply_and_restart() {
    local service="$1"
    local target_path="$2"
    local tmp_file="$3"
    local validator_fn="$4"
    local mode="${5:-}"
    local owner="${6:-}"

    if [[ -z "$target_path" || -z "$tmp_file" || ! -e "$tmp_file" ]]; then
        log_err "safe_apply_and_restart: некорректные аргументы."
        return 1
    fi

    local had_old="false"
    local backup_path=""
    if [[ -f "$target_path" ]]; then
        had_old="true"
        backup_path="$(backup_file "$target_path")" || {
            log_warn "Не удалось сделать бэкап ${target_path}, продолжаем с осторожностью."
        }
    fi

    if ! atomic_write "$target_path" "$tmp_file" "$mode" "$owner"; then
        return 1
    fi

    if [[ -n "$validator_fn" ]]; then
        if ! "$validator_fn"; then
            log_err "Валидация (${validator_fn}) не пройдена для ${target_path} — выполняется откат."
            _autoxray_restore_backup "$target_path" "$had_old" "$backup_path"
            return 1
        fi
    fi

    if [[ -n "$service" ]]; then
        if ! systemctl restart "$service" >> "$AUTOXRAY_INSTALL_LOG" 2>&1; then
            log_err "Служба ${service} не перезапустилась после применения ${target_path} — выполняется откат."
            if command -v journalctl >/dev/null 2>&1; then
                echo -e "${DIM}--- Последние 20 строк journalctl -u ${service} ---${NC}" >&2
                journalctl -u "$service" --no-pager -n 20 >&2 || true
                echo -e "${DIM}-------------------------------------------------${NC}" >&2
            fi
            _autoxray_restore_backup "$target_path" "$had_old" "$backup_path"
            systemctl restart "$service" >/dev/null 2>&1 || true
            return 1
        fi
        sleep 1
        if ! systemctl is-active --quiet "$service"; then
            log_err "Служба ${service} не запустилась после применения ${target_path} — выполняется откат."
            if command -v journalctl >/dev/null 2>&1; then
                echo -e "${DIM}--- Последние 20 строк journalctl -u ${service} ---${NC}" >&2
                journalctl -u "$service" --no-pager -n 20 >&2 || true
                echo -e "${DIM}-------------------------------------------------${NC}" >&2
            fi
            _autoxray_restore_backup "$target_path" "$had_old" "$backup_path"
            systemctl restart "$service" >/dev/null 2>&1 || true
            return 1
        fi
    fi

    return 0
}
