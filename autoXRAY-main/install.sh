#!/bin/bash
# One-line bootstrapper / installer for AutoXray v2.

set -o pipefail

INSTALL_TARGET="/opt/autoxray"
REPO_TARBALL_URL="${AUTOXRAY_REPO_URL:-https://github.com/0renn-png/autoxray-moretransport-/archive/refs/heads/main.tar.gz}"

GRN='\033[1;32m'
RED='\033[1;31m'
YEL='\033[1;33m'
CYAN='\033[1;36m'
NC='\033[0m'

_install_usage() {
    cat <<EOF
AutoXray v2 — Установщик

Использование:
  install.sh [параметры]

Параметры:
  --mode <server|bridge-xray|bridge-caddy>   Режим установки (по умолчанию: server)
  --domain <domain>                          Домен сервера/моста
  --fp <chrome|firefox|safari|ios|android|edge|360|qq>
                                             TLS fingerprint (по умолчанию: firefox)
  --routing <ru|global>                      Пресет маршрутизации (по умолчанию: ru)
  --xray-version <ver|latest>                Версия Xray-core (по умолчанию: pin)
  --vless-file <path>                        Файл со ссылками vless:// (для мостов)
  --stdin                                    Читать ссылки vless:// из stdin
  --no-web-ui                                Отключить HTML Web UI (для bridge-caddy)
  --non-interactive                          Не задавать интерактивные вопросы
  --local-dir <dir>                          Установить модули из локальной директории
  -h, --help                                 Показать эту справку
EOF
}

MODE=""
DOMAIN=""
FP=""
ROUTING="ru"
XRAY_VERSION=""
VLESS_FILE=""
USE_STDIN="false"
NO_WEB_UI="false"
NON_INTERACTIVE="false"
LOCAL_DIR=""

while (($# > 0)); do
    case "$1" in
        --mode)
            MODE="${2:-}"
            shift 2
            ;;
        --domain)
            DOMAIN="${2:-}"
            shift 2
            ;;
        --fp)
            FP="${2:-}"
            shift 2
            ;;
        --routing)
            ROUTING="${2:-ru}"
            shift 2
            ;;
        --xray-version)
            XRAY_VERSION="${2:-}"
            shift 2
            ;;
        --vless-file)
            VLESS_FILE="${2:-}"
            shift 2
            ;;
        --stdin)
            USE_STDIN="true"
            shift
            ;;
        --no-web-ui)
            NO_WEB_UI="true"
            shift
            ;;
        --non-interactive)
            NON_INTERACTIVE="true"
            shift
            ;;
        --local-dir)
            LOCAL_DIR="${2:-}"
            shift 2
            ;;
        -h|--help)
            _install_usage
            exit 0
            ;;
        *)
            echo -e "${RED}Неизвестный параметр: $1${NC}" >&2
            _install_usage >&2
            exit 1
            ;;
    esac
done

if [[ $EUID -ne 0 ]]; then
    echo -e "${RED}❌ Запустите установщик от имени root!${NC}" >&2
    exit 1
fi

TMP_DOWNLOAD_DIR=""
_install_cleanup() {
    if [[ -n "$TMP_DOWNLOAD_DIR" && -d "$TMP_DOWNLOAD_DIR" ]]; then
        rm -rf "$TMP_DOWNLOAD_DIR"
    fi
}
trap _install_cleanup EXIT

_resolve_source_dir() {
    if [[ -n "$LOCAL_DIR" ]]; then
        if [[ -f "${LOCAL_DIR}/lib/common.sh" && -f "${LOCAL_DIR}/modes/server.sh" ]]; then
            printf '%s\n' "$LOCAL_DIR"
            return 0
        fi
        echo -e "${RED}❌ В указанной директории --local-dir (${LOCAL_DIR}) не найдены модули AutoXray v2.${NC}" >&2
        return 1
    fi

    if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
        local self_dir
        self_dir="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || printf '%s' "${BASH_SOURCE[0]}")")" && pwd)"
        if [[ -f "${self_dir}/lib/common.sh" && -f "${self_dir}/modes/server.sh" ]]; then
            printf '%s\n' "$self_dir"
            return 0
        fi
    fi

    if ! command -v curl >/dev/null 2>&1 || ! command -v tar >/dev/null 2>&1; then
        echo -e "${YEL}Устанавливаем curl и tar для загрузки архива...${NC}" >&2
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -qq >/dev/null 2>&1 || true
        apt-get install -y -qq curl tar ca-certificates >/dev/null 2>&1 || true
    fi

    TMP_DOWNLOAD_DIR="$(mktemp -d)"
    echo -e "${CYAN}▶ Загрузка AutoXray v2 с GitHub...${NC}" >&2
    if ! curl -fsSL --connect-timeout 15 --max-time 120 "$REPO_TARBALL_URL" -o "${TMP_DOWNLOAD_DIR}/autoxray.tar.gz"; then
        echo -e "${RED}❌ Не удалось скачать архив с GitHub (${REPO_TARBALL_URL}).${NC}" >&2
        echo -e "${YEL}Проверьте доступность сети/DNS или передайте локальную копию через --local-dir <путь>.${NC}" >&2
        return 1
    fi

    if ! tar -xzf "${TMP_DOWNLOAD_DIR}/autoxray.tar.gz" -C "$TMP_DOWNLOAD_DIR"; then
        echo -e "${RED}❌ Ошибка распаковки архива AutoXray.${NC}" >&2
        return 1
    fi

    local extracted
    extracted="$(find "$TMP_DOWNLOAD_DIR" -maxdepth 3 -name 'install.sh' -printf '%h\n' -quit)"
    if [[ -z "$extracted" || ! -f "${extracted}/lib/common.sh" || ! -f "${extracted}/modes/server.sh" ]]; then
        echo -e "${RED}❌ В скачанном архиве не найдены ожидаемые модули AutoXray v2.${NC}" >&2
        return 1
    fi

    printf '%s\n' "$extracted"
    return 0
}

SRC_DIR="$(_resolve_source_dir)" || exit 1
SRC_REAL="$(readlink -f "$SRC_DIR" 2>/dev/null || printf '%s' "$SRC_DIR")"
TARGET_REAL="$(readlink -f "$INSTALL_TARGET" 2>/dev/null || printf '%s' "$INSTALL_TARGET")"

mkdir -p "$INSTALL_TARGET"
if [[ "$SRC_REAL" != "$TARGET_REAL" ]]; then
    echo -e "${CYAN}▶ Установка модулей в ${INSTALL_TARGET}...${NC}"
    for item in lib protocols modes addons templates autoxray.sh install.sh autoXRAY2.sh bridgeTLSxhttp.sh caddyBridge.sh; do
        if [[ -e "${SRC_DIR}/${item}" ]]; then
            rm -rf "${INSTALL_TARGET}/${item}"
            cp -a "${SRC_DIR}/${item}" "${INSTALL_TARGET}/${item}"
        fi
    done
fi

chmod +x "${INSTALL_TARGET}/autoxray.sh" "${INSTALL_TARGET}/install.sh"
for w in autoXRAY2.sh bridgeTLSxhttp.sh caddyBridge.sh; do
    [[ -f "${INSTALL_TARGET}/${w}" ]] && chmod +x "${INSTALL_TARGET}/${w}"
done
ln -sf "${INSTALL_TARGET}/autoxray.sh" /usr/local/bin/autoxray
echo -e "${GRN}✅ Команда 'autoxray' установлена (/usr/local/bin/autoxray).${NC}"

# Load modules from installed directory
AUTOXRAY_DIR="$INSTALL_TARGET"
export AUTOXRAY_DIR

for mod in \
    lib/common.sh \
    lib/validate.sh \
    lib/state.sh \
    lib/vless_parser.sh \
    lib/system.sh \
    lib/tls.sh \
    lib/decoy.sh \
    lib/nginx.sh \
    lib/caddy.sh \
    lib/xray.sh \
    lib/subscription.sh \
    lib/ui.sh \
    protocols/vless_xhttp.sh \
    protocols/vless_vision.sh \
    protocols/hysteria2.sh \
    modes/server.sh \
    modes/bridge_xray.sh \
    modes/bridge_caddy.sh; do
    # shellcheck disable=SC1090
    source "${AUTOXRAY_DIR}/${mod}"
done

check_os || exit 1

if [[ -z "$MODE" ]]; then
    if [[ "$NON_INTERACTIVE" == "true" ]]; then
        MODE="server"
    else
        ui_banner "Установка AutoXray v2"
        mode_choice="$(ui_menu "Выберите режим установки" \
            "Основной EU VPN-сервер (Xray + Nginx + Hysteria2)" \
            "Мост RU → EU (Xray + Nginx, балансировка leastLoad)" \
            "Мост RU → EU (чистый Caddy HTTP/2)")"
        case "$mode_choice" in
            1) MODE="server" ;;
            2) MODE="bridge-xray" ;;
            3) MODE="bridge-caddy" ;;
            *) log_info "Установка отменена."; exit 0 ;;
        esac
    fi
fi

if [[ -z "$DOMAIN" ]]; then
    if [[ "$NON_INTERACTIVE" == "true" ]]; then
        log_err "В неинтерактивном режиме обязателен параметр --domain <домен>."
        exit 1
    fi
    DOMAIN="$(ui_prompt "Введите домен (направленный A-записью на этот VPS)")"
    if [[ -z "$DOMAIN" ]]; then
        log_err "Домен не задан."
        exit 1
    fi
fi

if [[ -z "$FP" ]]; then
    if [[ "$NON_INTERACTIVE" == "true" || "$MODE" == "bridge-caddy" ]]; then
        FP="firefox"
    else
        FP="$(ui_select_fingerprint "firefox")"
    fi
fi

[[ -z "$XRAY_VERSION" ]] && XRAY_VERSION="$AUTOXRAY_XRAY_PIN"

# Offer legacy migration if a pre-v2 installation exists without state.json
if ! state_exists && [[ -d "/var/www/${DOMAIN}" ]]; then
    legacy_found=""
    for f in "/var/www/${DOMAIN}"/*.json; do
        [[ -f "$f" ]] || continue
        if [[ -f "${f%.json}.html" ]] || grep -q '"outbounds"' "$f" 2>/dev/null; then
            legacy_found="$f"
            break
        fi
    done
    if [[ -n "$legacy_found" ]]; then
        log_warn "Обнаружена старая установка без state.json: ${legacy_found}"
        if [[ "$NON_INTERACTIVE" == "true" ]]; then
            state_migrate_legacy "$DOMAIN" || true
        elif ui_confirm "Мигрировать существующую подписку в AutoXray v2 (сохранить URL)?" "y"; then
            state_migrate_legacy "$DOMAIN" || log_warn "Автомиграция не удалась — будет создана новая конфигурация."
        fi
    fi
fi

case "$MODE" in
    server)
        mode_server_install "$DOMAIN" "$FP" "$ROUTING" "$XRAY_VERSION" "$NON_INTERACTIVE"
        ;;
    bridge-xray)
        bx_args=("--routing" "$ROUTING" "--xray-version" "$XRAY_VERSION")
        [[ -n "$VLESS_FILE" ]] && bx_args+=("--vless-file" "$VLESS_FILE")
        [[ "$USE_STDIN" == "true" ]] && bx_args+=("--stdin")
        [[ "$NON_INTERACTIVE" == "true" ]] && bx_args+=("--non-interactive")
        mode_bridge_xray_install "$DOMAIN" "$FP" "${bx_args[@]}"
        ;;
    bridge-caddy)
        web_ui="true"
        [[ "$NO_WEB_UI" == "true" ]] && web_ui="false"
        bc_args=("--routing" "$ROUTING")
        [[ -n "$VLESS_FILE" ]] && bc_args+=("--vless-file" "$VLESS_FILE")
        [[ "$USE_STDIN" == "true" ]] && bc_args+=("--stdin")
        [[ "$NON_INTERACTIVE" == "true" ]] && bc_args+=("--non-interactive")
        mode_bridge_caddy_install "$DOMAIN" "$web_ui" "${bc_args[@]}"
        ;;
    *)
        log_err "Неизвестный режим: ${MODE} (ожидается server|bridge-xray|bridge-caddy)"
        exit 1
        ;;
esac
