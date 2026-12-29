#!/bin/bash
# Локальный генератор сайта-маскировки (перенос из test/gen_page3.sh, без runtime curl на GitHub)

[[ -n "${_AUTOXRAY_DECOY_LOADED:-}" ]] && return 0
_AUTOXRAY_DECOY_LOADED=1

_AUTOXRAY_DECOY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${_AUTOXRAY_DECOY_DIR}/common.sh"

decoy_random_auth_variant() {
    local -a auth_variants=(
        "ERR_INVALID_CREDENTIALS|The username or password you entered is incorrect."
        "ERR_INVALID_CREDENTIALS|The identity or security key you provided is invalid."
        "ERR_BAD_PASSWORD|Incorrect password. Please verify your credentials and retry."
        "ERR_KEY_MISMATCH|The security key provided does not match the account identity."
        "ERR_CREDENTIAL_REJECTED|Credential verification rejected by the authentication authority."
        "ERR_PASSWORD_MISMATCH|The password provided does not match the registered key."
        "ERR_INCORRECT_KEY|Incorrect security credentials provided for this principal."
        "ERR_USER_NOT_FOUND|Principal identity not found in directory services."
        "ERR_IDENTITY_NOT_FOUND|No account found matching the provided identity."
        "ERR_PRINCIPAL_MISSING|User principal does not exist in this organizational realm."
        "ERR_ACCOUNT_NOT_FOUND|Account identifier not recognized by the identity provider."
        "ERR_UNKNOWN_USER|Unrecognized user identity. Please verify your login."
        "ERR_LOOKUP_FAILED|User lookup failed: Specified identity does not exist."
        "ERR_AUTH_FAILED|Authentication failed: The provided credentials do not match."
        "ERR_DIRECTORY_MISMATCH|Credentials could not be verified against the corporate directory."
        "ERR_RECORDS_MISMATCH|The security credentials entered do not match our records."
    )
    printf '%s\n' "${auth_variants[$RANDOM % ${#auth_variants[@]}]}"
}

_decoy_write_fallback() {
    local target_dir="$1"
    local year
    year="$(date +%Y 2>/dev/null || echo '2026')"

    cat > "${target_dir}/index.html" <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Enterprise Access Gateway</title>
    <style>
        *,*::before,*::after{box-sizing:border-box;margin:0;padding:0}
        body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,"Helvetica Neue",Arial,sans-serif;background:#f8fafc;color:#0f172a;min-height:100vh;display:flex;flex-direction:column;align-items:center;justify-content:center;padding:1.5rem}
        .card{width:100%;max-width:400px;background:#fff;border:1px solid #e2e8f0;border-radius:0.75rem;padding:2rem;box-shadow:0 12px 30px rgba(15,23,42,0.06)}
        h1{font-size:1.25rem;font-weight:700;margin-bottom:0.35rem;text-align:center}
        p.sub{font-size:0.82rem;color:#64748b;text-align:center;margin-bottom:1.5rem}
        label{display:block;font-size:0.75rem;font-weight:600;color:#334155;margin-bottom:0.35rem}
        input{width:100%;padding:0.65rem 0.85rem;border:1px solid #cbd5e1;border-radius:0.5rem;font-size:0.875rem;margin-bottom:1rem;outline:none}
        input:focus{border-color:#2563eb;box-shadow:0 0 0 3px rgba(37,99,235,0.18)}
        button{width:100%;padding:0.7rem;background:#2563eb;color:#fff;border:none;border-radius:0.5rem;font-weight:600;font-size:0.875rem;cursor:pointer}
        button:hover{background:#1d4ed8}
        .err{display:none;background:#fef2f2;border:1px solid #fee2e2;color:#dc2626;padding:0.7rem;border-radius:0.5rem;font-size:0.8rem;margin-bottom:1rem}
        footer{margin-top:1.75rem;font-size:0.72rem;color:#94a3b8;text-align:center}
    </style>
</head>
<body>
    <div class="card">
        <h1>Access Gateway</h1>
        <p class="sub">Authorized personnel authentication</p>
        <div id="msg" class="err" role="alert"></div>
        <form id="auth" method="POST" action="/api/v1/authenticate">
            <label for="u">Identity</label>
            <input id="u" name="identity" type="text" required autocomplete="username" placeholder="user@corp.local">
            <label for="p">Security Key</label>
            <input id="p" name="credential" type="password" required autocomplete="current-password" placeholder="••••••••">
            <button type="submit">Sign In</button>
        </form>
    </div>
    <footer>&copy; ${year} Infrastructure Access Systems</footer>
    <script>
    document.getElementById('auth').addEventListener('submit',async function(e){
        e.preventDefault();
        var m=document.getElementById('msg'),t='Invalid credentials.';
        try{
            var r=await fetch('/api/v1/authenticate',{method:'POST',headers:{'Content-Type':'application/json','Accept':'application/json'},body:JSON.stringify({identity:document.getElementById('u').value,credential:document.getElementById('p').value})});
            if(r.status===401||r.status===403){var d=await r.json();if(d&&d.message)t=d.message;}
        }catch(_){t='Authentication service unavailable.';}
        m.textContent=t;m.style.display='block';document.getElementById('p').value='';
    });
    </script>
</body>
</html>
EOF
}

decoy_generate() {
    local target_dir="$1"
    local offline_mode="${2:-false}"

    if [[ -z "$target_dir" ]]; then
        log_err "decoy_generate: не указана целевая директория."
        return 1
    fi

    ensure_dir "$target_dir" "755" || return 1

    # 1. ТЕМАТИКИ ПОРТАЛОВ (22 ТИПА)
    local -a portal_types=(
        "Corporate SSO Portal|Unified authentication gateway for enterprise applications|Single Sign-On|domain\\username|text"
        "Cloud Object Storage|Authenticate to access private storage clusters & buckets|Storage Node|account-id / access-key|text"
        "Zero Trust Network Access|Continuous verification governed by corporate security policies|Zero Trust|corp-id@domain.com|email"
        "DevOps Infrastructure Hub|Private registry & artifact repository access gateway|Dev Platform|dev-user / email|text"
        "Secure Mail Gateway|Encrypted enterprise messaging & secure webmail bridge|Secure Mail|name@company.com|email"
        "Enterprise Git Service|Restricted developer workspace & repository synchronization|Code Vault|git-handle|text"
        "Privileged Access Manager|Bastion gateway authentication for tier-0/1 infrastructure|PAM Gateway|admin-principal|text"
        "Corporate Wiki & Knowledge Base|Confidential internal documentation & standard operating procedures|Enterprise Wiki|employee-id|text"
        "Edge Cache & CDN Controller|Origin routing policy & distributed edge gateway console|Edge Control|node-operator|text"
        "Telemetry & Monitoring Center|High-availability metrics, trace ingestion & alerts dashboard|Ops Hub|monitoring-user|text"
        "Secure File Exchange|Air-gapped file delivery & transit verification node|File Vault|transfer-key / email|text"
        "Kubernetes Control Plane|RBAC authentication endpoint for managed worker clusters|K8s Dashboard|service-account|text"
        "API Gateway Management|OAuth2 / OIDC token issuance & credential management console|API Portal|client-id|text"
        "IPsec Concentrator|Encrypted perimeter tunnel for authorized corporate workforce|Network Gateway|IPsec-username|text"
        "CI/CD Pipeline Coordinator|Automated runner orchestration & artifact distribution store|Build Farm|pipeline-agent|text"
        "Database Security|Connection pooling & query audit layer for internal clusters|DB SEC|cluster-admin|text"
        "Compliance & Audit Vault|Immutable event ledger & compliance record archive|Audit System|compliance-officer|text"
        "Identity & Governance (IAM)|Centralized directory federation & role lifecycle manager|IAM Core|identity-id|text"
        "ERP Operations Hub|Enterprise resource management & financial ledger portal|Enterprise ERP|staff-id|text"
        "Support Escalation Console|Internal tier-3 technical diagnostics & resolution board|Service Desk|tech-agent@support.local|email"
        "Snapshot & Backup Depot|Air-gapped disaster recovery & cold snapshot storage cluster|Backup Node|operator-id|text"
        "Virtual Desktop Gateway|Remote desktop infrastructure & application delivery bridge|VDI Portal|corp\\vdi-user|text"
    )

    # 2. КНОПКИ (32 ВАРИАНТА)
    local -a button_texts=(
        "Sign In" "Log In" "Authenticate" "Authorize" "Verify Identity"
        "Access Portal" "Proceed to Workspace" "Enter Console" "Confirm & Proceed"
        "Secure Sign In" "Establish Session" "Connect to Gateway" "Sign In to Continue"
        "Verify Credentials" "Access Dashboard" "Unlock Console" "Submit Identification"
        "Continue with SSO" "Go to Dashboard" "Enter System" "Open Workspace"
        "Authenticate Session" "Log In to Account" "Secure Connect" "Verify & Enter"
        "Authorize Access" "Initiate Session" "Launch Console" "Access System"
        "Start Session" "Validate Identity" "Connect"
    )

    # 3. ВАРИАЦИИ ССЫЛКИ И СТРОГИХ ОТВЕТОВ СБРОСА
    local -a forgot_texts=(
        "Forgot Key?" "Forgot Password?" "Reset Key" "Lost Credential?"
        "Trouble signing in?" "Reset Access" "Lost Security Key?" "Can't sign in?"
        "Account Recovery" "Forgot credentials?"
    )

    local -a recovery_notices=(
        "Self-service key recovery is restricted by security policy. Contact your system administrator."
        "Automated password reset is disabled for this security realm. Submit a ticket to IT Support."
        "Privileged account unlock requires manual approval by the Security Operations Center (SOC)."
        "Key rotation must be initiated directly through internal directory services (LDAP/Active Directory)."
        "Self-service reset is not permitted from outside the corporate perimeter."
        "Credential recovery challenge must be authorized by your organizational unit supervisor."
        "Hardware security token required for identity recovery. Contact Tier-2/3 Helpdesk."
        "Remote account recovery has been administratively disabled on this edge node."
    )

    # 4. ОШИБКИ АУТЕНТИФИКАЦИИ (20 ВАРИАНТОВ)
    local -a error_messages=(
        "The identity or security key you provided is invalid."
        "Directory service (LDAP/AD) refused the authentication request."
        "Security policy violation: Endpoint not recognized in trust matrix."
        "The requested user principal does not exist in this security realm."
        "Session initialization failed: Certificate thumbprint mismatch."
        "Access denied: Account temporarily locked due to policy thresholds."
        "Network authentication handshake timed out. Please retry."
        "Pre-authentication challenge expired. Refresh and authenticate again."
        "Kerberos ticket validation failed against local realm."
        "IP address restricted by corporate access control list (ACL)."
        "Identity provider node is currently synchronizing. Try again shortly."
        "Unauthorized realm access. Please verify your domain prefix."
        "Cryptographic challenge response was invalid."
        "SAML assertion signature is invalid or expired."
        "User account requires administrator unlock before session binding."
        "Gateway timeout while communicating with identity federation provider."
        "Insufficient privileges to establish session in this operational zone."
        "Clock skew detected between client and identity server."
        "Hardware credential or security certificate not accepted."
        "Authorization payload failed integrity validation check."
    )

    # 5. КОМПАНИИ И НАБОРЫ ССЫЛОК В ФУТЕРЕ
    local -a companies=(
        "Global Cloud Infrastructure Systems Ltd."
        "Enterprise Security & Access Technologies Inc."
        "Unified Directory & Identity Platforms"
        "SecureData Telecommunications Group"
        "ZeroTrust Network Architecture International"
        "DataCore Technologies Global Services"
        "OmniVault Enterprise Solutions Corp."
        "HyperScale Systems & Security GmbH"
        "Nexus Identity Management Alliance"
        "Cortex Infrastructure Security Services"
    )

    local -a footer_link_sets=(
        "Security Policy|Privacy Regulations|Acceptable Use"
        "Security Baseline|Privacy Notice|Terms of Operation"
        "Compliance Framework|Data Protection|Access Guidelines"
        "Trust & Safety|Legal Disclosures|System Operating Rules"
    )

    # 6. ДИНАМИЧЕСКИЙ ГЕНЕРАТОР SVG
    local -a svg_palette=(
        "#2563eb" "#0284c7" "#0d9488" "#059669" "#7c3aed"
        "#4f46e5" "#db2777" "#e11d48" "#ea580c" "#d97706"
        "#475569" "#0891b2"
    )
    local -a svg_strokes=("1.8" "2.0" "2.2")
    local -a svg_shapes=(
        "M17.5 19a3.5 3.5 0 0 0 0-7h-5a4.5 4.5 0 0 0-8.8 2.1A4 4 0 0 0 6 21h11.5z"
        "M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"
        "M21 2l-2 2m-7.61 7.61a5.5 5.5 0 1 1-7.778 7.778 5.5 5.5 0 0 1 7.777-7.777zm0 0L15.5 7.5m0 0l3 3L22 7l-3-3m-3.5 3.5L19 4"
        "M21 16V8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16z"
        "M2 4h20v6H2zM2 14h20v6H2zM6 7h.01M6 17h.01"
        "M4 17l6-6-6-6M12 19h8"
        "M12 2C6.48 2 2 3.79 2 6v12c0 2.21 4.48 4 10 4s10-1.79 10-4V6c0-2.21-4.48-4-10-4z"
        "M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20zM2 12h20M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z"
        "M4 4h16v16H4zM9 9h6v6H9zM9 1v3M15 1v3M9 20v3M15 20v3M20 9h3M20 15h3M1 9h3M1 15h3"
        "M12 2L2 7l10 5 10-5-10-5zM2 17l10 5 10-5M2 12l10 5 10-5"
        "M12 11c-1.66 0-3 1.34-3 3v2c0 1.66 1.34 3 3 3s3-1.34 3-3v-2c0-1.66-1.34-3-3-3z"
        "M22 12h-4l-3 9L9 3l-3 9H2"
    )

    local rand_color="${svg_palette[$RANDOM % ${#svg_palette[@]}]}"
    local rand_width="${svg_strokes[$RANDOM % ${#svg_strokes[@]}]}"
    local rand_path="${svg_shapes[$RANDOM % ${#svg_shapes[@]}]}"
    local raw_svg favicon_b64 favicon
    raw_svg="<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' fill='none' stroke='${rand_color}' stroke-width='${rand_width}' stroke-linecap='round' stroke-linejoin='round'><path d='${rand_path}'/></svg>"
    favicon_b64="$(printf '%s' "$raw_svg" | base64 | tr -d '\n')"
    favicon="data:image/svg+xml;base64,${favicon_b64}"

    # 7. ШРИФТЫ
    local -a fonts_data=(
        "Inter|Inter:wght@400;500;600;700"
        "Plus Jakarta Sans|Plus+Jakarta+Sans:wght@400;500;600;700"
        "Roboto|Roboto:wght@400;500;700"
        "Outfit|Outfit:wght@400;500;600;700"
        "DM Sans|DM+Sans:wght@400;500;700"
        "IBM Plex Sans|IBM+Plex+Sans:wght@400;500;600;700"
        "Open Sans|Open+Sans:wght@400;600;700"
    )

    # 8. ДВИЖОК ДИЗАЙНА (14 СТИЛЕЙ: 50% DARK / 50% LIGHT)
    local theme_mode=$((RANDOM % 2))
    local selected_theme body_bg card_bg accent_color
    local title_color subtitle_color label_color footer_color input_bg alert_bg badge_bg btn_bg_style

    if [[ "$theme_mode" -eq 0 ]]; then
        local -a dark_presets=(
            "background: radial-gradient(circle at 50% 0%, #1e293b 0%, #0f172a 100%);|background-color: rgba(30, 41, 59, 0.7); border: 1px solid rgba(71, 85, 105, 0.45); box-shadow: 0 25px 50px -12px rgba(0,0,0,0.65);|#38bdf8"
            "background: #000000;|background-color: #0d0d0d; border: 1px solid #262626; box-shadow: 0 20px 40px rgba(0,0,0,0.9);|#ffffff"
            "background: linear-gradient(135deg, #020617 0%, #0a192f 50%, #020617 100%);|background-color: rgba(10, 25, 47, 0.75); border: 1px solid rgba(56, 189, 248, 0.2); box-shadow: 0 25px 50px -12px rgba(2, 6, 23, 0.8);|#60a5fa"
            "background: linear-gradient(to bottom right, #090514, #130924, #000000);|background-color: rgba(26, 16, 46, 0.7); border: 1px solid rgba(168, 85, 247, 0.25); box-shadow: 0 25px 50px -12px rgba(0,0,0,0.7);|#c084fc"
            "background: radial-gradient(circle at 50% 20%, #062419 0%, #020b08 100%);|background-color: rgba(6, 36, 25, 0.65); border: 1px solid rgba(52, 211, 153, 0.2); box-shadow: 0 25px 50px -12px rgba(0,0,0,0.75);|#34d399"
            "background: #121212;|background-color: #1e1e1e; border: 1px solid #333333; box-shadow: 0 20px 45px rgba(0,0,0,0.8);|#e5e5e5"
            "background: linear-gradient(to bottom, #111827, #030712);|background-color: rgba(31, 41, 55, 0.75); border: 1px solid rgba(75, 85, 99, 0.4); box-shadow: 0 25px 50px -12px rgba(0,0,0,0.7);|#818cf8"
        )
        selected_theme="${dark_presets[$RANDOM % ${#dark_presets[@]}]}"
        IFS='|' read -r body_bg card_bg accent_color <<< "$selected_theme"

        title_color="#ffffff"
        subtitle_color="#94a3b8"
        label_color="#cbd5e1"
        footer_color="#64748b"
        input_bg="background-color: rgba(2, 6, 23, 0.6); border: 1px solid #334155; color: #f8fafc;"
        alert_bg="background-color: rgba(69, 10, 10, 0.45); border: 1px solid rgba(239, 68, 68, 0.35); color: #fca5a5;"
        badge_bg="background: rgba(255, 255, 255, 0.05); color: ${accent_color}; border: 1px solid rgba(255, 255, 255, 0.1);"

        local -a dark_btns=(
            "background-color: #2563eb;" "background-color: #4f46e5;"
            "background-color: #0d9488;" "background-color: #059669;"
            "background-color: #7c3aed;" "background-color: #262626; border: 1px solid #404040;"
        )
        btn_bg_style="${dark_btns[$RANDOM % ${#dark_btns[@]}]}"
    else
        local -a light_presets=(
            "background: #f8fafc;|background-color: #ffffff; border: 1px solid #e2e8f0; box-shadow: 0 20px 25px -5px rgba(0,0,0,0.05), 0 8px 10px -6px rgba(0,0,0,0.02);|#2563eb"
            "background: linear-gradient(180deg, #f9fafb 0%, #f3f4f6 100%);|background-color: #ffffff; border: 1px solid #e5e7eb; box-shadow: 0 10px 30px rgba(0,0,0,0.04);|#111827"
            "background: radial-gradient(circle at 50% 0%, #eff6ff 0%, #f8fafc 100%);|background-color: rgba(255, 255, 255, 0.95); border: 1px solid #dbeafe; box-shadow: 0 20px 25px -5px rgba(59, 130, 246, 0.05);|#1d4ed8"
            "background: linear-gradient(135deg, #f0fdf4 0%, #f8fafc 100%);|background-color: #ffffff; border: 1px solid #dcfce7; box-shadow: 0 20px 25px -5px rgba(16, 185, 129, 0.05);|#059669"
            "background: #f1f5f9;|background-color: #ffffff; border: 1px solid #cbd5e1; box-shadow: 0 10px 25px rgba(0,0,0,0.03);|#334155"
            "background: linear-gradient(to bottom right, #f5f3ff, #f8fafc);|background-color: #ffffff; border: 1px solid #ede9fe; box-shadow: 0 20px 30px rgba(124, 58, 237, 0.04);|#6d28d9"
            "background: #ffffff;|background-color: #ffffff; border: 1px solid #e2e8f0; box-shadow: 0 25px 50px -12px rgba(0,0,0,0.08);|#2563eb"
        )
        selected_theme="${light_presets[$RANDOM % ${#light_presets[@]}]}"
        IFS='|' read -r body_bg card_bg accent_color <<< "$selected_theme"

        title_color="#0f172a"
        subtitle_color="#475569"
        label_color="#334155"
        footer_color="#94a3b8"
        input_bg="background-color: #ffffff; border: 1px solid #cbd5e1; color: #0f172a;"
        alert_bg="background-color: #fef2f2; border: 1px solid #fee2e2; color: #dc2626;"
        badge_bg="background: rgba(0, 0, 0, 0.04); color: ${accent_color}; border: 1px solid rgba(0, 0, 0, 0.08);"

        local -a light_btns=(
            "background-color: #2563eb;" "background-color: #0f172a;"
            "background-color: #4f46e5;" "background-color: #0d9488;"
            "background-color: #059669;" "background-color: #1e293b;"
        )
        btn_bg_style="${light_btns[$RANDOM % ${#light_btns[@]}]}"
    fi

    # 9. СЛУЧАЙНЫЕ ID И ЗНАЧЕНИЯ (АНТИ-СИГНАТУРА)
    local id_form id_user id_pass id_remember id_forgot id_btn id_txt id_alert id_alert_txt csrf_param csrf_val
    id_form="f_$(gen_random_str 8 'a-f0-9')"
    id_user="u_$(gen_random_str 6 'a-f0-9')"
    id_pass="p_$(gen_random_str 6 'a-f0-9')"
    id_remember="r_$(gen_random_str 6 'a-f0-9')"
    id_forgot="fk_$(gen_random_str 6 'a-f0-9')"
    id_btn="b_$(gen_random_str 6 'a-f0-9')"
    id_txt="t_$(gen_random_str 6 'a-f0-9')"
    id_alert="a_$(gen_random_str 6 'a-f0-9')"
    id_alert_txt="at_$(gen_random_str 6 'a-f0-9')"
    csrf_param="csrf_$(gen_random_str 6 'a-f0-9')"
    csrf_val="$(gen_random_str 32 'a-f0-9')"

    local portal_info header subheader badge user_placeholder user_input_type
    portal_info="${portal_types[$RANDOM % ${#portal_types[@]}]}"
    IFS='|' read -r header subheader badge user_placeholder user_input_type <<< "$portal_info"

    local button_text default_error forgot_text recovery_notice
    button_text="${button_texts[$RANDOM % ${#button_texts[@]}]}"
    default_error="${error_messages[$RANDOM % ${#error_messages[@]}]}"
    forgot_text="${forgot_texts[$RANDOM % ${#forgot_texts[@]}]}"
    recovery_notice="${recovery_notices[$RANDOM % ${#recovery_notices[@]}]}"

    local raw_copyright copyright_clean current_year
    raw_copyright="${companies[$RANDOM % ${#companies[@]}]}"
    copyright_clean="${raw_copyright%.}"
    current_year="$(date +%Y 2>/dev/null || echo '2026')"

    local footer_links_row link_1 link_2 link_3
    footer_links_row="${footer_link_sets[$RANDOM % ${#footer_link_sets[@]}]}"
    IFS='|' read -r link_1 link_2 link_3 <<< "$footer_links_row"

    local font_links_html="" font_family_css=""
    if [[ "$offline_mode" == "true" ]]; then
        font_links_html=""
        font_family_css='-apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif'
    else
        local font_pair font_name font_url_part
        font_pair="${fonts_data[$RANDOM % ${#fonts_data[@]}]}"
        IFS='|' read -r font_name font_url_part <<< "$font_pair"
        font_links_html="    <link rel=\"preconnect\" href=\"https://fonts.googleapis.com\">
    <link rel=\"preconnect\" href=\"https://fonts.gstatic.com\" crossorigin>
    <link href=\"https://fonts.googleapis.com/css2?family=${font_url_part}&display=swap\" rel=\"stylesheet\">"
        font_family_css="'${font_name}', -apple-system, BlinkMacSystemFont, \"Segoe UI\", Roboto, sans-serif"
    fi

    local -a radii=("0.5rem" "0.75rem" "1rem" "1.25rem")
    local card_radius="${radii[$RANDOM % ${#radii[@]}]}"

    # 10. ГЕНЕРАЦИЯ HTML (С БЕЗОПАСНЫМ FALLBACK)
    if ! cat > "${target_dir}/index.html" <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, shrink-to-fit=no">
    <title>${header}</title>
${font_links_html}
    <link rel="icon" type="image/svg+xml" href="${favicon}">
    <style>
        *, ::before, ::after { box-sizing: border-box; margin: 0; padding: 0; border: 0 solid transparent; }
        html, body { min-height: 100vh; }
        body {
            font-family: ${font_family_css};
            display: flex;
            flex-direction: column;
            align-items: center;
            justify-content: center;
            padding: 1.5rem;
            -webkit-font-smoothing: antialiased;
            ${body_bg}
        }
        .container-box {
            width: 100%;
            max-width: 420px;
            border-radius: ${card_radius};
            backdrop-filter: blur(20px);
            -webkit-backdrop-filter: blur(20px);
            padding: 2.5rem 2rem;
            ${card_bg}
        }
        .flex { display: flex; }
        .items-center { align-items: center; }
        .justify-between { justify-content: space-between; }
        .space-y-4 > * + * { margin-top: 1.15rem; }
        .text-center { text-align: center; }
        .text-xs { font-size: 0.75rem; line-height: 1rem; }
        .portal-title {
            font-size: 1.35rem;
            font-weight: 700;
            letter-spacing: -0.015em;
            color: ${title_color} !important;
            margin: 0;
        }
        .portal-desc {
            font-size: 0.78rem;
            color: ${subtitle_color} !important;
            margin-top: 0.4rem;
            line-height: 1.25rem;
        }
        .rounded-lg { border-radius: 0.5rem; }
        .p-3 { padding: 0.75rem; }
        .py-2\.5 { padding-top: 0.65rem; padding-bottom: 0.65rem; }
        .px-3\.5 { padding-left: 0.9rem; padding-right: 0.9rem; }
        .mb-6 { margin-bottom: 1.5rem; }
        .badge {
            display: inline-flex;
            padding: 0.25rem 0.65rem;
            border-radius: 9999px;
            font-size: 0.68rem;
            font-weight: 600;
            text-transform: uppercase;
            letter-spacing: 0.05em;
            margin-bottom: 0.75rem;
            ${badge_bg}
        }
        .input-control {
            width: 100%;
            outline: none;
            transition: all .15s ease;
            font-size: 0.875rem;
            ${input_bg}
        }
        .input-control:focus {
            box-shadow: 0 0 0 3px rgba(59, 130, 246, 0.25);
            border-color: #3b82f6 !important;
        }
        .form-label {
            display: block;
            font-size: 0.75rem;
            font-weight: 600;
            color: ${label_color} !important;
            margin-bottom: 0.35rem;
        }
        .btn {
            display: flex;
            justify-content: center;
            align-items: center;
            width: 100%;
            border-radius: 0.5rem;
            font-size: 0.875rem;
            font-weight: 600;
            color: #ffffff !important;
            cursor: pointer;
            transition: all .15s ease;
            border: none;
            ${btn_bg_style}
        }
        .btn:hover { opacity: 0.92; }
        .btn:disabled { opacity: 0.65; cursor: not-allowed; }
        .btn:active:not(:disabled) { transform: scale(0.99); }
        .alert-box {
            display: none;
            margin-bottom: 1.25rem;
            border-radius: 0.5rem;
            font-size: 0.8125rem;
            line-height: 1.25rem;
            ${alert_bg}
        }
        .spinner {
            width: 1rem;
            height: 1rem;
            border: 2px solid rgba(255,255,255,0.3);
            border-top-color: #fff;
            border-radius: 50%;
            animation: spin 0.8s linear infinite;
            margin-right: 0.5rem;
            display: inline-block;
        }
        @keyframes spin { to { transform: rotate(360deg); } }
        .footer {
            margin-top: 2.25rem;
            font-size: 0.725rem;
            text-align: center;
            color: ${footer_color} !important;
        }
        .footer a { color: inherit; text-decoration: none; margin: 0 0.5rem; }
        .footer a:hover { text-decoration: underline; }
        .link-action { text-decoration: none; cursor: pointer; color: ${subtitle_color}; }
        .link-action:hover { text-decoration: underline; color: ${title_color}; }
        .checkbox-row {
            display: flex;
            align-items: center;
            gap: 0.5rem;
            font-size: 0.8125rem;
            color: ${label_color} !important;
        }
        .checkbox-row input { cursor: pointer; }
    </style>
</head>
<body>

    <div class="container-box">
        <div class="text-center mb-6">
            <span class="badge">${badge}</span>
            <h1 class="portal-title">${header}</h1>
            <p class="portal-desc">${subheader}</p>
        </div>

        <div id="${id_alert}" class="alert-box p-3" role="alert">
            <span id="${id_alert_txt}"></span>
        </div>

        <form id="${id_form}" class="space-y-4" method="POST" action="/api/v1/authenticate">
            <input type="hidden" name="${csrf_param}" value="${csrf_val}">

            <div>
                <label for="${id_user}" class="form-label">Identity Principal</label>
                <input type="${user_input_type}" id="${id_user}" name="identity" required class="input-control rounded-lg py-2.5 px-3.5" placeholder="${user_placeholder}" autocomplete="username">
            </div>

            <div>
                <div class="flex justify-between items-center" style="margin-bottom: 0.35rem;">
                    <label for="${id_pass}" class="form-label" style="margin-bottom: 0;">Credential Key</label>
                    <a href="#" id="${id_forgot}" class="text-xs link-action">${forgot_text}</a>
                </div>
                <input type="password" id="${id_pass}" name="credential" required class="input-control rounded-lg py-2.5 px-3.5" placeholder="••••••••••••" autocomplete="current-password">
            </div>

            <div class="flex justify-between items-center" style="padding-top: 0.25rem;">
                <label class="checkbox-row">
                    <input type="checkbox" id="${id_remember}" name="persist_session">
                    <span>Keep session active</span>
                </label>
            </div>

            <button type="submit" id="${id_btn}" class="btn py-2.5" style="margin-top: 1.35rem;">
                <span id="${id_txt}">${button_text}</span>
            </button>
        </form>
    </div>

    <footer class="footer">
        <p>&copy; ${current_year} ${copyright_clean}. All rights reserved.</p>
        <p style="margin-top: 0.4rem;">
            <a href="#compliance" class="link-action">${link_1}</a> &bull;
            <a href="#privacy" class="link-action">${link_2}</a> &bull;
            <a href="#terms" class="link-action">${link_3}</a>
        </p>
    </footer>

    <script>
    (function(){
        const form = document.getElementById('${id_form}');
        const btn = document.getElementById('${id_btn}');
        const txt = document.getElementById('${id_txt}');
        const alertBox = document.getElementById('${id_alert}');
        const alertTxt = document.getElementById('${id_alert_txt}');
        const pwdInput = document.getElementById('${id_pass}');
        const forgotBtn = document.getElementById('${id_forgot}');
        const origBtnText = txt.textContent;

        if (forgotBtn) {
            forgotBtn.addEventListener('click', function(e) {
                e.preventDefault();
                alertTxt.textContent = "${recovery_notice}";
                alertBox.style.display = 'block';
            });
        }

        form.addEventListener('submit', async function(e) {
            e.preventDefault();

            alertBox.style.display = 'none';
            btn.disabled = true;
            txt.innerHTML = '<span class="spinner"></span> Authenticating...';

            const payload = {
                identity: document.getElementById('${id_user}').value,
                credential: pwdInput.value,
                csrf_token: '${csrf_val}',
                client_timestamp: Date.now()
            };

            let errMsg = "${default_error}";

            try {
                const response = await fetch('/api/v1/authenticate', {
                    method: 'POST',
                    headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' },
                    body: JSON.stringify(payload)
                });

                if (response.status === 401 || response.status === 403 || response.status === 400) {
                    const data = await response.json();
                    if (data && data.message) errMsg = data.message;
                } else if (!response.ok) {
                    errMsg = "Gateway error (" + response.status + "). Identity backend unavailable.";
                }
            } catch (err) {
                errMsg = "Network timeout. Authorization node unreachable.";
            }

            await new Promise(function(r) { setTimeout(r, 500 + Math.random() * 600); });

            btn.disabled = false;
            txt.textContent = origBtnText;
            alertTxt.textContent = errMsg;
            alertBox.style.display = 'block';

            pwdInput.value = '';
            pwdInput.focus();
        });
    })();
    </script>
</body>
</html>
EOF
    then
        log_warn "Ошибка генерации основного шаблона маскировки — записываем резервный HTML."
        _decoy_write_fallback "$target_dir"
    fi

    if [[ ! -s "${target_dir}/index.html" ]]; then
        _decoy_write_fallback "$target_dir"
    fi

    # 11. ROBOTS.TXT
    cat > "${target_dir}/robots.txt" <<'EOF'
User-agent: *
Disallow: /api/
Disallow: /admin/
Disallow: /auth/
Disallow: /gateway/
Disallow: /private/
Allow: /
EOF

    chmod 644 "${target_dir}/index.html" "${target_dir}/robots.txt" 2>/dev/null || true
    log_ok "Сайт-маскировка создан в ${target_dir} (${header}, $( [[ "$theme_mode" -eq 0 ]] && echo "Dark" || echo "Light" )$( [[ "$offline_mode" == "true" ]] && echo ", offline" ))."
    return 0
}
