#!/bin/bash
# Compatibility wrapper for legacy bridgeTLSxhttp.sh -> AutoXray v2 (bridge-xray).

set -o pipefail

if [[ -z "${1:-}" ]]; then
    echo "Использование: $0 <domain> \"vless://...\" [\"vless://...\"]" >&2
    exit 1
fi

DOMAIN="$1"
shift

if (($# == 0)); then
    echo "Ошибка: укажите хотя бы одну vless:// ссылку." >&2
    exit 1
fi

echo "⚠ Примечание: bridgeTLSxhttp.sh теперь использует новый модульный AutoXray v2 (команда 'autoxray')." >&2

umask 077
tmp_vless="$(mktemp)"
tmp_installer=""
chmod 600 "$tmp_vless"
trap 'rm -f "$tmp_vless" ${tmp_installer:+"$tmp_installer"}' EXIT

for uri in "$@"; do
    printf '%s\n' "$uri" >> "$tmp_vless"
done

SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || printf '%s' "${BASH_SOURCE[0]}")")" && pwd)"
fi

if [[ -n "$SCRIPT_DIR" && -f "${SCRIPT_DIR}/install.sh" ]]; then
    bash "${SCRIPT_DIR}/install.sh" --mode bridge-xray --domain "$DOMAIN" --vless-file "$tmp_vless"
elif [[ -f "/opt/autoxray/install.sh" ]]; then
    bash "/opt/autoxray/install.sh" --mode bridge-xray --domain "$DOMAIN" --vless-file "$tmp_vless"
else
    tmp_installer="$(mktemp)"
    chmod 600 "$tmp_installer"
    if ! curl -fsSL "https://raw.githubusercontent.com/0renn-png/autoxray-moretransport-/main/autoXRAY-main/install.sh" -o "$tmp_installer"; then
        echo "❌ Не удалось загрузить install.sh с GitHub." >&2
        exit 1
    fi
    bash "$tmp_installer" --mode bridge-xray --domain "$DOMAIN" --vless-file "$tmp_vless"
fi
