#!/bin/bash
# Системная подготовка VPS: Swap, лимиты, journald, sysctl (BBR) и базовые пакеты

[[ -n "${_AUTOXRAY_SYSTEM_LOADED:-}" ]] && return 0
_AUTOXRAY_SYSTEM_LOADED=1

_AUTOXRAY_SYS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${_AUTOXRAY_SYS_DIR}/common.sh"

system_setup_swap() {
    local current_swap_mb
    current_swap_mb="$(free -m 2>/dev/null | awk '/^Swap:/ {print $2; exit}' || echo 0)"
    if [[ "${current_swap_mb:-0}" -gt 0 ]]; then
        log_ok "Swap уже активен (${current_swap_mb} МБ)."
        return 0
    fi

    local total_ram_mb swap_mb
    total_ram_mb="$(get_total_ram_mb)"
    if [[ "$total_ram_mb" -gt 2048 ]]; then
        swap_mb=4096
    else
        swap_mb=2048
    fi

    log_info "Создание Swap-файла (${swap_mb} МБ)..."
    if ! fallocate -l "${swap_mb}M" /swapfile 2>/dev/null; then
        dd if=/dev/zero of=/swapfile bs=1M count="$swap_mb" status=none 2>/dev/null || {
            rm -f /swapfile
            log_warn "Не удалось создать файл /swapfile (возможно, ограничение контейнера LXC/OpenVZ)."
            return 0
        }
    fi

    chmod 600 /swapfile
    mkswap /swapfile >/dev/null 2>&1 || true

    if ! swapon /swapfile >/dev/null 2>&1; then
        rm -f /swapfile
        dd if=/dev/zero of=/swapfile bs=1M count="$swap_mb" status=none 2>/dev/null || true
        if [[ -f /swapfile ]]; then
            chmod 600 /swapfile
            mkswap /swapfile >/dev/null 2>&1 || true
            swapon /swapfile >/dev/null 2>&1 || true
        fi
    fi

    if swapon --show 2>/dev/null | grep -q "/swapfile"; then
        grep -q "^/swapfile " /etc/fstab 2>/dev/null || echo "/swapfile none swap sw 0 0" >> /etc/fstab
        log_ok "Swap-файл создан и активирован: ${swap_mb} МБ."
    else
        rm -f /swapfile
        log_warn "Не удалось включить Swap (возможно, ограничение контейнера LXC/OpenVZ)."
    fi

    return 0
}

system_setup_limits() {
    ensure_dir "/etc/security/limits.d"
    cat <<'EOF' > /etc/security/limits.d/99-autoxray.conf
*       soft    nofile  1048576
*       hard    nofile  1048576
root    soft    nofile  1048576
root    hard    nofile  1048576
EOF
    ulimit -n 65535 2>/dev/null || true

    ensure_dir "/etc/systemd/system.conf.d"
    cat <<'EOF' > /etc/systemd/system.conf.d/99-limits.conf
[Manager]
DefaultLimitNOFILE=1048576
DefaultLimitNPROC=512000
EOF
    systemctl daemon-reexec >/dev/null 2>&1 || true
    log_ok "Лимиты дескрипторов и процессов настроены (NOFILE=1048576, NPROC=512000)."
    return 0
}

system_setup_journald() {
    ensure_dir "/etc/systemd/journald.conf.d"
    cat <<'EOF' > /etc/systemd/journald.conf.d/99-limit.conf
[Journal]
Storage=volatile
RuntimeMaxUse=20M
EOF
    systemctl restart systemd-journald >/dev/null 2>&1 || true
    rm -rf /var/log/journal/* 2>/dev/null || true
    log_ok "Journald переведён в RAM-режим (лимит 20 МБ)."
    return 0
}

system_setup_sysctl() {
    ensure_dir "/etc/sysctl.d"
    cat <<'EOF' > /etc/sysctl.d/999-autoxray.conf
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
net.ipv4.tcp_mtu_probing=1
net.core.somaxconn=65535
net.core.netdev_max_backlog=16384
net.ipv4.tcp_max_syn_backlog=65535
net.ipv4.tcp_syncookies=1
net.ipv4.ip_local_port_range=10000 65535
net.ipv4.ip_local_reserved_ports=10443,40000
net.core.rmem_max=16777216
net.core.wmem_max=16777216
net.ipv4.tcp_rmem=4096 87380 16777216
net.ipv4.tcp_wmem=4096 65536 16777216
net.ipv4.tcp_tw_reuse=1
net.ipv4.tcp_fin_timeout=15
fs.file-max=2097152
vm.swappiness=10
EOF
    sysctl --system >/dev/null 2>&1 || log_warn "Некоторые параметры sysctl не применились (возможно, контейнер LXC/OpenVZ)."
    log_ok "Параметры ядра (BBR, fq, TCP-буферы, порт 10443) применены."
    return 0
}

system_install_base_deps() {
    export DEBIAN_FRONTEND=noninteractive
    if [[ -z "${OS_ID:-}" ]]; then
        check_os || return 1
    fi

    local keyring_pkg="debian-archive-keyring"
    if [[ "$OS_ID" == "ubuntu" ]]; then
        keyring_pkg="ubuntu-keyring"
    fi

    log_info "Установка базовых системных пакетов..."
    run_logged "Обновление индекса пакетов apt" apt-get update || return 1
    run_logged "Установка базовых зависимостей" \
        apt-get install -y --no-install-recommends \
        "$keyring_pkg" \
        curl \
        jq \
        dnsutils \
        openssl \
        wget \
        tar \
        socat \
        cron \
        gettext-base \
        qrencode \
        gnupg2 \
        ca-certificates \
        lsb-release || return 1

    if command -v systemctl >/dev/null 2>&1; then
        systemctl enable --now cron >/dev/null 2>&1 || true
    fi

    log_ok "Базовые зависимости установлены."
    return 0
}

system_detect_ssh_port() {
    local -a raw_ports=()
    local p

    # 1. Текущая SSH-сессия (если скрипт запущен по SSH)
    if [[ -n "${SSH_CONNECTION:-}" ]]; then
        p="$(printf '%s' "$SSH_CONNECTION" | awk '{print $4}')"
        [[ "$p" =~ ^[0-9]+$ ]] && raw_ports+=("$p")
    fi

    # 2. Эффективная конфигурация sshd -T
    if command -v sshd >/dev/null 2>&1; then
        while IFS= read -r p; do
            [[ "$p" =~ ^[0-9]+$ ]] && raw_ports+=("$p")
        done < <(sshd -T 2>/dev/null | awk 'tolower($1) == "port" {print $2}' || true)
    fi

    # 3. Статический разбор sshd_config и sshd_config.d/*.conf
    local cfg
    for cfg in /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf; do
        [[ -r "$cfg" ]] || continue
        while IFS= read -r p; do
            [[ "$p" =~ ^[0-9]+$ ]] && raw_ports+=("$p")
        done < <(awk 'tolower($1) == "port" && $2 ~ /^[0-9]+$/ {print $2}' "$cfg" 2>/dev/null || true)
    done

    local valid_ports=""
    if [[ "${#raw_ports[@]}" -gt 0 ]]; then
        valid_ports="$(printf '%s\n' "${raw_ports[@]}" | awk '$1 >= 1 && $1 <= 65535' | sort -nu)"
    fi

    if [[ -z "$valid_ports" ]]; then
        valid_ports="22"
    fi

    printf '%s\n' "$valid_ports"
}

system_setup_firewall() {
    local non_interactive="false"
    if [[ "${1:-}" == "true" || "${1:-}" == "false" ]]; then
        non_interactive="$1"
        shift
    fi

    local -a ssh_ports=()
    local p
    if [[ $# -gt 0 ]]; then
        for p in "$@"; do
            if [[ "$p" =~ ^[0-9]+$ ]] && [[ "$((10#$p))" -ge 1 && "$((10#$p))" -le 65535 ]]; then
                ssh_ports+=("$((10#$p))")
            fi
        done
    else
        while IFS= read -r p; do
            [[ -n "$p" ]] && ssh_ports+=("$p")
        done < <(system_detect_ssh_port)
    fi

    # Защита от блокировки текущей SSH-сессии
    if [[ -n "${SSH_CONNECTION:-}" ]]; then
        local conn_port
        conn_port="$(printf '%s' "$SSH_CONNECTION" | awk '{print $4}')"
        if [[ "$conn_port" =~ ^[0-9]+$ ]]; then
            local found="false"
            for p in "${ssh_ports[@]}"; do
                [[ "$p" == "$conn_port" ]] && found="true"
            done
            if [[ "$found" == "false" ]]; then
                log_warn "Порт текущей SSH-сессии (${conn_port}) автоматически добавлен в список разрешённых!"
                ssh_ports+=("$conn_port")
            fi
        fi
    fi

    if [[ "${#ssh_ports[@]}" -eq 0 ]]; then
        ssh_ports=("22")
    fi

    # Дедупликация
    local -a unique_ssh=()
    while IFS= read -r p; do
        [[ -n "$p" ]] && unique_ssh+=("$p")
    done < <(printf '%s\n' "${ssh_ports[@]}" | sort -nu)

    local backend=""
    if command -v ufw >/dev/null 2>&1; then
        backend="ufw"
    elif command -v nft >/dev/null 2>&1; then
        backend="nftables"
    else
        log_info "UFW и nftables не найдены — устанавливаем UFW..."
        export DEBIAN_FRONTEND=noninteractive
        if run_logged "Установка UFW" apt-get install -y ufw; then
            backend="ufw"
        else
            log_err "Не удалось установить UFW или найти nftables."
            return 1
        fi
    fi

    echo ""
    echo -e "${BOLD}Планируемые правила фаервола (${backend}):${NC}"
    echo -e "  • Входящие по умолчанию: ${YEL}DROP / DENY${NC}"
    echo -e "  • Исходящие по умолчанию: ${GRN}ALLOW${NC}"
    for p in "${unique_ssh[@]}"; do
        echo -e "  • ${GRN}ALLOW${NC} ${p}/tcp  (SSH — доступ к серверу)"
    done
    echo -e "  • ${GRN}ALLOW${NC} 80/tcp  (HTTP / ACME HTTP-01)"
    echo -e "  • ${GRN}ALLOW${NC} 443/tcp (TLS / XHTTP / Vision / REALITY)"
    echo -e "  • ${GRN}ALLOW${NC} 443/udp (Hysteria2 QUIC)"
    echo ""

    if [[ "$non_interactive" != "true" ]]; then
        local confirm=""
        read -r -p "Применить эти правила и включить фаервол? [y/N]: " confirm
        if [[ ! "$confirm" =~ ^[YyДд]$ ]]; then
            log_warn "Настройка фаервола отменена пользователем."
            return 0
        fi
    fi

    if [[ "$backend" == "ufw" ]]; then
        run_logged "Сброс политики UFW (default deny incoming)" ufw default deny incoming || return 1
        run_logged "Политика UFW (default allow outgoing)" ufw default allow outgoing || return 1
        for p in "${unique_ssh[@]}"; do
            run_logged "UFW allow ${p}/tcp (SSH)" ufw allow "${p}/tcp" comment 'AutoXray SSH' || return 1
        done
        run_logged "UFW allow 80/tcp" ufw allow 80/tcp comment 'AutoXray HTTP/ACME' || return 1
        run_logged "UFW allow 443/tcp" ufw allow 443/tcp comment 'AutoXray TCP' || return 1
        run_logged "UFW allow 443/udp" ufw allow 443/udp comment 'AutoXray Hysteria2' || return 1
        run_logged "Включение UFW" ufw --force enable || return 1
        log_ok "UFW настроен и активирован."
    else
        local nft_ports
        nft_ports="$(IFS=', '; echo "${unique_ssh[*]}")"
        local nft_tmp="/tmp/autoxray-nftables.conf.$$"
        cat <<EOF > "$nft_tmp"
#!/usr/sbin/nft -f
table inet autoxray
delete table inet autoxray

table inet autoxray {
    chain input {
        type filter hook input priority 0; policy drop;
        iifname "lo" accept
        ct state established,related accept
        ct state invalid drop
        ip protocol icmp accept
        ip6 nexthdr icmpv6 accept
        tcp dport { ${nft_ports} } accept
        tcp dport { 80, 443 } accept
        udp dport 443 accept
    }

    chain forward {
        type filter hook forward priority 0; policy accept;
    }

    chain output {
        type filter hook output priority 0; policy accept;
    }
}
EOF
        if ! nft -c -f "$nft_tmp" >> "$AUTOXRAY_INSTALL_LOG" 2>&1; then
            rm -f "$nft_tmp"
            log_err "Ошибка проверки синтаксиса nftables (nft -c -f)."
            return 1
        fi
        if [[ -f /etc/nftables.conf ]]; then
            cp -p /etc/nftables.conf "${AUTOXRAY_BACKUP_DIR}/nftables.conf.$(date +%Y%m%d_%H%M%S).bak" 2>/dev/null || true
        fi
        mv -f "$nft_tmp" /etc/nftables.conf
        chmod 644 /etc/nftables.conf
        run_logged "Применение правил nftables" nft -f /etc/nftables.conf || return 1
        systemctl enable nftables >/dev/null 2>&1 || true
        log_ok "nftables (таблица inet autoxray) настроен и активирован."
    fi

    return 0
}

system_firewall_status() {
    if command -v ufw >/dev/null 2>&1; then
        local ufw_out
        ufw_out="$(ufw status 2>/dev/null || true)"
        if printf '%s' "$ufw_out" | grep -qi "Status: active"; then
            echo "UFW: активен"
            printf '%s\n' "$ufw_out" | sed '1,3d' | sed '/^$/d' | sed 's/^/  /'
            return 0
        fi
    fi

    if command -v nft >/dev/null 2>&1; then
        if nft list table inet autoxray >/dev/null 2>&1; then
            echo "nftables: активна таблица inet autoxray"
            nft list table inet autoxray 2>/dev/null | grep -E 'dport|policy' | sed 's/^/  /' || true
            return 0
        fi
    fi

    echo "inactive (фаервол не активен)"
    return 0
}

system_apply_all() {
    system_setup_swap
    system_setup_limits
    system_setup_journald
    system_setup_sysctl
    system_install_base_deps || return 1
    return 0
}
