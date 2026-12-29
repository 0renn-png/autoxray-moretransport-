#!/bin/bash
# Compatibility wrapper for legacy autoXRAY2.sh -> AutoXray v2 installer.

set -o pipefail

DOMAIN="${1:-}"
if [[ -z "$DOMAIN" ]]; then
    echo "Использование: $0 <domain>" >&2
    exit 1
fi

echo "⚠ Примечание: autoXRAY2.sh теперь использует новый модульный AutoXray v2 (команда 'autoxray')." >&2

SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || printf '%s' "${BASH_SOURCE[0]}")")" && pwd)"
fi

if [[ -n "$SCRIPT_DIR" && -f "${SCRIPT_DIR}/install.sh" ]]; then
    exec bash "${SCRIPT_DIR}/install.sh" --mode server --domain "$DOMAIN"
elif [[ -f "/opt/autoxray/install.sh" ]]; then
    exec bash "/opt/autoxray/install.sh" --mode server --domain "$DOMAIN"
else
    umask 077
    tmp_installer="$(mktemp)"
    trap 'rm -f "$tmp_installer"' EXIT
    if ! curl -fsSL "https://raw.githubusercontent.com/0renn-png/autoxray-moretransport-/main/autoXRAY-main/install.sh" -o "$tmp_installer"; then
        echo "❌ Не удалось загрузить install.sh с GitHub." >&2
        exit 1
    fi
    bash "$tmp_installer" --mode server --domain "$DOMAIN"
fi
