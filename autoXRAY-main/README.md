# 🛡️ AutoXray v2 — модульный VPN-сервер и мосты RU → EU

**AutoXray v2** — модульная система на чистом Bash для развёртывания и управления личным/семейным VPN-сервером на **Debian 12/13** (ограниченная поддержка Ubuntu) на базе **Xray-core `v26.12.22`**, **Nginx (`nginx.org`)**, **acme.sh** и **Caddy**.

Лицензия: [GNU GPL v3](LICENSE). Исторические версии скриптов сохранены в [old/oldScriptReadme.md](old/oldScriptReadme.md).

---

## ✨ Возможности

- **Единый порт 443:** `Nginx stream` (`ssl_preread on`, `proxy_protocol on`) на **TCP 443** + `Hysteria2` на **UDP 443**.
- **Двойной формат подписок:** универсальная Base64 URI-подписка (`/<sub_path>.txt`) + Xray JSON-подписка с автороутингом и заголовками Happ (`/<sub_path>.json`).
- **Автономный Web UI (`/<sub_path>.html`):** тёмная/светлая тема, карточки протоколов с бейджами, **встроенный pure-JS QR-генератор без внешних CDN** (`cdnjs`, Google Fonts и т.п. не используются).
- **Безопасность и надёжность:**
  - права **`640`** на `privkey.pem` (группа `autoxray-cert`), в том числе внутри `--reloadcmd`;
  - файл состояния `/etc/autoxray/state.json` с правами `600`;
  - атомарная запись, резервные копии, обязательные `jq empty`, `nginx -t`, `caddy validate`, `xray run -test` и автооткат (`rollback`) при сбое;
  - локальный генератор сайта-маскировки (`lib/decoy.sh`) без `curl` на GitHub во время установки и с эндпоинтом `POST /api/v1/authenticate → 401 JSON` (включая `bridge-xray`);
  - никаких очисток `~/.bash_history` и временных открытых ключей в CLI.
- **Консольный менеджер `autoxray`:** дашборд, диагностика `diag`, переключение протоколов, `PQ-Enc`, `VLESS REALITY`, мультипользователи, маршрутизация, аддоны, бэкапы и обновления.

---

## 🚀 Быстрый старт

### Требования

| Параметр | Значение |
| :--- | :--- |
| **ОС** | Чистый **Debian 12 / 13** (на Ubuntu выводится предупреждение) |
| **Доступ** | `root` на VPS с собственным белым IPv4 |
| **Домен** | Свой домен или бесплатный поддомен (например, **ClouDNS**) |
| **Порты** | `80/tcp` (ACME HTTP-01), `443/tcp`, `443/udp` (Hysteria2 / HTTP/3) |

### Установка основного сервера (EU)

```bash
curl -fsSL https://raw.githubusercontent.com/0renn-png/autoxray-moretransport-/main/autoXRAY-main/install.sh | bash -s -- --mode server --domain sub.example.net
```

### Установка из локальной копии репозитория

```bash
bash install.sh --local-dir . --mode server --domain sub.example.net
```

### Установка моста RU → EU

```bash
# Xray-мост (vlessRoute + leastLoad балансировка)
bash install.sh --mode bridge-xray --domain ru.example.net --vless-file /root/eu_nodes.txt

# Caddy-мост (чистый HTTP/2 reverse-proxy без Xray на RU VPS)
bash install.sh --mode bridge-caddy --domain ru.example.net --stdin < /root/eu_nodes.txt
# (флаг --no-web-ui отключает генерацию HTML-страницы подписок)
```

> [!TIP]
> Дополнительные флаги `install.sh`: `--fp <chrome|firefox|safari|ios|android|edge|360|qq>`, `--routing <ru|global>`, `--xray-version <ver|latest>`, `--non-interactive`.

---

## 🎛️ Управление через `autoxray`

После установки модули размещаются в `/opt/autoxray`, а команда доступна глобально через `/usr/local/bin/autoxray`.

Запуск без аргументов открывает **интерактивное меню с дашбордом** (домен, режим, статусы служб, дни до истечения TLS, версия Xray, RAM/Swap, пользователи, роутинг, `PQ-Enc`, `REALITY`, аддоны, firewall).

| Команда | Назначение |
| :--- | :--- |
| `autoxray` | Интерактивное меню (пункты 1–8) |
| `autoxray status` | Вывести дашборд состояния |
| `autoxray links [user\|idx]` | Показать ссылки подписки и прямые URI |
| `autoxray qr [user\|idx]` | Вывести QR-коды подписок в терминале |
| `autoxray diag` | Самодиагностика: DNS A/AAAA, порты `80`/`443` TCP+UDP, `privkey.pem` (`640`), сроки TLS, `jq empty`, `xray run -test`, `nginx -t`/`caddy validate`, локальный HTTPS `200`, `POST /api/v1/authenticate → 401 JSON`, `PQ-Enc :3334`, `REALITY :2443/:2444/:9443`, `WARP`, `TeleMT`, `geodata.timer`, firewall |
| `autoxray protocols` | Вкл/выкл XHTTP, Vision, Hysteria2, параллельный `PQ-Enc`, `VLESS REALITY (+ ML-DSA-65)`, клиентский `TLS Fragment`, смена Fingerprint |
| `autoxray users [list\|add <name>\|remove <name>]` | Мультипользователи (ключи остальных пользователей не сбрасываются) |
| `autoxray routing [ru\|global]` | Переключение пресета клиентской маршрутизации |
| `autoxray bridge [list\|add <uri>\|remove <idx>]` | Управление EU-узлами в режимах `bridge-xray` / `bridge-caddy` |
| `autoxray addons [warp\|telemt\|geodata\|firewall]` | Управление аддонами и защитой сервера |
| `autoxray rebuild [--rotate-decoy]` | Пересборка подписок и конфигов без переустановки пакетов |
| `autoxray backup [out_path]` | Архив `/etc/autoxray/state.json` и сертификатов (включая `reality/`) |
| `autoxray restore <archive.tar.gz>` | Восстановление из архива с проверкой JSON и прав `640`/`600` |
| `autoxray update [xray\|script]` | Обновление Xray-core (`latest`) или скриптов AutoXray с GitHub |
| `autoxray uninstall` | Безопасное удаление сервисов и файлов установки (бэкапы сохраняются) |
| `autoxray --help` / `--version` | Справка и версия (работает без root) |

---

## 🌐 Настройка домена (ClouDNS)

1. **Базовый сервер (1 A-запись):**
   - Создайте `A`-запись (например, `sub.yourname.cloudns.ch`) → **IPv4 вашего VPS**.
   - **Не добавляйте лишнюю `AAAA`-запись**, если сервер не имеет корректно настроенного IPv6 — это частая причина сбоя ACME HTTP-01.
   - Установщик отдаёт приоритет `ZeroSSL → Let's Encrypt` (как в оригинальном AutoXray; при задержке ZeroSSL `retryafter` автоматически переключается на Let's Encrypt).
2. **Опциональный 2-й SNI для `VLESS REALITY` (self-steal на том же VPS):**
   - Создайте **вторую `A`-запись** (например, `cdn2.yourname.cloudns.ch`) → **тот же IPv4 вашего VPS**.
   - В `autoxray protocols` → `VLESS REALITY` выберите вариант **1) 2-я A-запись ClouDNS**.
   - AutoXray выпустит отдельный TLS-сертификат в `/var/lib/xray/cert/reality/` (права `640`, не трогая сертификат основного домена), поднимет локальную цель `127.0.0.1:9443` и смаршрутизирует оба домена на едином TCP 443.

---

## 🔐 Протоколы и устойчивость к ТСПУ в РФ

| Протокол | Статус | Детали |
| :--- | :--- | :--- |
| **VLESS + XHTTP + TLS** | Базовый | Сервер в `mode: auto` (`127.0.0.1:3333`); клиенту выдаются `stream-up` (**Быстрый**) и `packet-up` (**Анти-16КБ РФ**) |
| **VLESS XHTTP PQ-Enc** | Опциональный (параллельный) | Включается через `xray vlessenc` (`mlkem768x25519plus`) на отдельном inbound `127.0.0.1:3334` и отдельном пути `enc_path` — стандартные XHTTP-профили продолжают работать |
| **VLESS + RAW + TLS + Vision** | Базовый | TCP 443 через `Nginx stream` (`127.0.0.1:1443`, `acceptProxyProtocol: true`) + опциональный клиентский профиль **`TLS Fragment`** |
| **Hysteria2 (UDP/BBR)** | Базовый | Чистый QUIC (`ALPN h3`, `BBR`), отдельный 32-символьный пароль `hy2_auth` на каждого пользователя |
| **VLESS REALITY (+ ML-DSA-65)** | Опциональный (opt-in) | Vision (`127.0.0.1:2443`) + XHTTP (`127.0.0.1:2444`), режимы `dual_sni` (2-я A-запись ClouDNS или внешний чистый SNI из той же AS) и `self_steal` (1 домен), опциональная постквантовая подпись `ML-DSA-65` |

### Почему часть протоколов намеренно исключена

В сборку **не включены** `Hysteria2 + Salamander` (высокая энтропия UDP детектируется ТСПУ), `Brutal` (агрессивный профиль трафика), `Shadowsocks / SS-2022`, `Cloudflare CDN` (ограничения ECH / ~16 КБ + блокировки VPN на стороне CF) и `Trojan`.

---

## 📲 Подписки и рекомендуемые клиенты

Каждый пользователь получает три уникальные ссылки:

- **`/<sub_path>.txt`** — Base64 URI-подписка (максимальная совместимость).
- **`/<sub_path>.json`** — Xray JSON-подписка с автороутингом (`ru` / `global`) и заголовками Happ.
- **`/<sub_path>.html`** — автономная веб-страница с карточками, кнопками быстрого импорта и локальным QR-кодом.

| Платформа | Клиенты |
| :--- | :--- |
| **iOS** | Happ, v2RayTun, Hiddify |
| **Android** | v2rayNG, Happ, v2RayTun, Hiddify |
| **Windows / macOS / Linux** | v2rayN, Throne, Hiddify |

---

## 🌉 Мосты RU → EU

- **`bridge-xray`:** Xray + Nginx на промежуточном сервере, балансировка `burstObservatory` + `leastLoad`, выбор конкретного EU-узла через `vlessRoute` (3-я группа байт UUID) и маскировка с `POST /api/v1/authenticate → 401 JSON`.
- **`bridge-caddy`:** лёгкий HTTP/2 reverse-proxy на чистом Caddy (без Xray на RU VPS) с авто-TLS и опциональным Web UI (`--no-web-ui` для отключения `.html`).

Для безопасного ввода ссылок используйте `--vless-file <файл>` или `--stdin` либо интерактивный скрытый ввод.

---

## 🧩 Аддоны и защита (`autoxray addons`)

- **WARP (`addons/warp.sh`):** серверный Cloudflare WARP на EU VPS — нативный Xray `wireguard` outbound или `warp-cli` (`127.0.0.1:40000`). Правило маршрутизации применяется только к выбранным категориям (`ai`, `streaming`, `ai+streaming` или свой список) и размещается **до** блокировки RU-доменов (RU-трафик никогда не уходит в WARP).
- **Telegram Web Proxy (`addons/telemt_webproxy.sh`):** установка, обновление и чистое удаление TeleMT (`/usr/local/bin/telemt`) + `tproxy-server`. Внутренний `socks5:10443` в Xray открывается **только** при включённом TeleMT.
- **Автообновление GeoData (`addons/geodata.sh`):** ручное обновление и еженедельный `systemd timer` (`autoxray-geodata.timer`) для `geoip.dat` / `geosite.dat` (`loyalsoldier` или `runetfreedom`) с проверкой размера `>100 KB`, `xray run -test` и откатом при ошибке.
- **Фаервол (`system_setup_firewall`):** опциональная настройка `UFW` или `nftables` с автоопределением SSH-порта (открываются только SSH, `80/tcp`, `443/tcp`, `443/udp`) и подтверждением перед включением.

---

## 🔁 Обратная совместимость

Старые скрипты оставлены как тонкие обёртки над `install.sh` (передавая `vless://` через временный файл `chmod 600` с удалением по `trap`):

- `autoXRAY2.sh <domain>` → `install.sh --mode server --domain <domain>`
- `bridgeTLSxhttp.sh <domain> "vless://..." [...]` → `install.sh --mode bridge-xray`
- `caddyBridge.sh <domain> "vless://..." [...]` → `install.sh --mode bridge-caddy`

При запуске поверх старой установки без `/etc/autoxray/state.json` установщик предлагает автоматическую миграцию подписки (`state_migrate_legacy`).

---

## 📁 Структура проекта

```text
autoXRAY-main/
├── install.sh                 # Однострочный установщик в /opt/autoxray
├── autoxray.sh                # Главный CLI-менеджер (/usr/local/bin/autoxray)
├── lib/                       # Общие библиотеки (common, validate, state, vless_parser, system, tls, decoy, nginx, caddy, xray, subscription, ui)
├── protocols/                 # vless_xhttp (+ PQ-Enc), vless_vision, hysteria2, vless_reality (+ ML-DSA-65)
├── modes/                     # server, bridge_xray, bridge_caddy
├── addons/                    # warp, telemt_webproxy, geodata
├── templates/                 # routing_ru.json, subpage.html.tpl (встроенный QR)
├── autoXRAY2.sh               # Обёртка совместимости (server)
├── bridgeTLSxhttp.sh          # Обёртка совместимости (bridge-xray)
├── caddyBridge.sh             # Обёртка совместимости (bridge-caddy)
└── old/                       # Исторический архив (без изменений)
```
