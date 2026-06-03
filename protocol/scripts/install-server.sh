#!/usr/bin/env bash
# =============================================================================
# install-server.sh — Deploy the shadowra:// gateway for server / web use
# =============================================================================
# Sets up a PHP + nginx gateway that developer websites call to resolve and
# proxy shadowra:// URIs.  No desktop/XDG components are installed.
#
# Usage:
#   sudo ./protocol/scripts/install-server.sh
#   sudo SHADOWRA_WEB_ROOT=/srv/www ./protocol/scripts/install-server.sh
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROTO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SERVER_DIR="${PROTO_ROOT}/server"

WEB_ROOT="${SHADOWRA_WEB_ROOT:-/var/www/shadowra}"
CONF_DIR="/etc/shadowra"
LOG_DIR="/var/log/shadowra"
NGINX_AVAIL="/etc/nginx/sites-available"
NGINX_ENABLED="/etc/nginx/sites-enabled"
SITE_NAME="shadowra-gateway"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
step() { echo "[${1}/${TOTAL_STEPS}] ${2}"; }
info() { echo "    ${*}"; }
ok()   { echo "    ok."; }

TOTAL_STEPS=6

# ---------------------------------------------------------------------------
# Pre-flight checks
# ---------------------------------------------------------------------------
check_root() {
    if [[ $EUID -ne 0 ]]; then
        echo "This installer requires root. Re-run with: sudo $0" >&2
        exit 1
    fi
}

detect_php_fpm_pass() {
    # Try well-known socket paths (newest PHP first)
    local sock
    for sock in \
        /run/php/php8.3-fpm.sock \
        /run/php/php8.2-fpm.sock \
        /run/php/php8.1-fpm.sock \
        /run/php/php8.0-fpm.sock \
        /run/php/php7.4-fpm.sock \
        /var/run/php/php8.2-fpm.sock \
        /var/run/php/php8.1-fpm.sock \
        /var/run/php/php-fpm.sock \
        /run/php-fpm/www.sock
    do
        [[ -S "$sock" ]] && { echo "unix:${sock}"; return; }
    done

    # Fall back to TCP port
    if ss -tlnp 2>/dev/null | grep -q ':9000'; then
        echo "127.0.0.1:9000"
        return
    fi

    # Last resort — use a predictable socket path even if not yet running
    echo "unix:/run/php/php-fpm.sock"
}

check_deps() {
    step 1 "Checking dependencies..."
    local missing=()

    command -v nginx &>/dev/null   || missing+=("nginx")
    command -v php   &>/dev/null   || missing+=("php8.2-cli")  # representative name

    # PHP needs curl extension for the gateway proxy
    if command -v php &>/dev/null; then
        php -r "if(!extension_loaded('curl')) exit(1);" 2>/dev/null \
            || missing+=("php-curl")
    fi

    if [[ ${#missing[@]} -gt 0 ]]; then
        echo ""
        echo "  Missing packages: ${missing[*]}"
        echo "  Install with:"
        echo "    apt-get install -y ${missing[*]} php-fpm"
        echo ""
        exit 1
    fi

    PHP_FPM_PASS=$(detect_php_fpm_pass)

    info "nginx:   $(nginx -v 2>&1 | head -1)"
    info "php:     $(php -r 'echo PHP_VERSION;')"
    info "fpm:     ${PHP_FPM_PASS}"
    ok
}

# ---------------------------------------------------------------------------
# Steps
# ---------------------------------------------------------------------------
setup_webroot() {
    step 2 "Deploying gateway files to ${WEB_ROOT}..."
    mkdir -p "$WEB_ROOT"

    install -m 0644 "${SERVER_DIR}/gateway.php"        "${WEB_ROOT}/gateway.php"
    install -m 0644 "${SERVER_DIR}/shadowra-client.js" "${WEB_ROOT}/shadowra-client.js"

    # Status endpoint — only write index.php if none exists
    if [[ ! -f "${WEB_ROOT}/index.php" ]]; then
        local src="${PROTO_ROOT}/../index.php"
        [[ -f "$src" ]] && install -m 0644 "$src" "${WEB_ROOT}/index.php"
    fi

    chown -R www-data:www-data "$WEB_ROOT" 2>/dev/null || true
    info "gateway.php        -> ${WEB_ROOT}/"
    info "shadowra-client.js -> ${WEB_ROOT}/"
    ok
}

install_config() {
    step 3 "Installing configuration..."
    mkdir -p "$CONF_DIR" "$LOG_DIR"

    for f in "${PROTO_ROOT}"/conf/*.conf; do
        local dest="${CONF_DIR}/$(basename "$f")"
        [[ -f "$dest" ]] || install -m 0644 "$f" "$dest"
        info "$(basename "$f") -> ${CONF_DIR}/"
    done
    ok
}

install_nginx() {
    step 4 "Installing nginx vhost..."
    mkdir -p "$NGINX_AVAIL" "$NGINX_ENABLED"

    sed "s|__PHP_FPM_PASS__|${PHP_FPM_PASS}|g" \
        "${SERVER_DIR}/nginx-shadowra.conf" \
        > "${NGINX_AVAIL}/${SITE_NAME}"

    ln -sf "${NGINX_AVAIL}/${SITE_NAME}" "${NGINX_ENABLED}/${SITE_NAME}"

    info "vhost  -> ${NGINX_AVAIL}/${SITE_NAME}"
    info "linked -> ${NGINX_ENABLED}/${SITE_NAME}"
    ok
}

validate_nginx() {
    step 5 "Validating nginx config..."
    if nginx -t 2>/dev/null; then
        ok
    else
        echo ""
        echo "  nginx -t failed. Output:"
        nginx -t || true
        echo ""
        echo "  Fix ${NGINX_AVAIL}/${SITE_NAME} and run: sudo nginx -t && sudo systemctl reload nginx"
        exit 1
    fi
}

reload_nginx() {
    step 6 "Reloading nginx..."
    if systemctl is-active --quiet nginx; then
        systemctl reload nginx
        info "nginx reloaded."
    else
        systemctl start nginx
        info "nginx started."
    fi
    ok
}

print_instructions() {
    local ip
    ip=$(hostname -I 2>/dev/null | awk '{print $1}') || ip="<server-ip>"

    echo ""
    echo "============================================"
    echo "  Shadowra Gateway installed"
    echo "============================================"
    echo ""
    echo "  Status endpoint:"
    echo "    http://${ip}/"
    echo ""
    echo "  Gateway API:"
    echo "    http://${ip}/gateway?uri=shadowra://shadowra.de/api/status"
    echo ""
    echo "  -- For developer websites --"
    echo ""
    echo "  1. Add the client script to your HTML <head>:"
    echo ""
    echo "     <script src=\"http://${ip}/shadowra-client.js\""
    echo "             data-gateway=\"http://${ip}/gateway\"></script>"
    echo ""
    echo "  2. Use shadowra:// links anywhere in your HTML:"
    echo ""
    echo "     <a href=\"shadowra://shadowra.de/app/dashboard\">Dashboard</a>"
    echo "     <a href=\"shadowra://shadowra.de/api/users/42\">Fetch user 42</a>"
    echo "     <a href=\"shadowra://shadowra.de/stream/events?channel=main\">Live</a>"
    echo ""
    echo "  3. Or resolve programmatically:"
    echo ""
    echo "     shadowra.resolve('shadowra://shadowra.de/api/status')"
    echo "       .then(r => console.log(r.status, r.data));"
    echo ""
    echo "  4. Listen for events on API/stream responses:"
    echo ""
    echo "     document.addEventListener('shadowra:data', e => {"
    echo "       console.log(e.detail.data);"
    echo "     });"
    echo "     document.addEventListener('shadowra:stream', e => {"
    echo "       const ws = new WebSocket(e.detail.url);"
    echo "     });"
    echo ""
    echo "  Config:  ${CONF_DIR}/shadowra-protocol.conf"
    echo "  Logs:    /var/log/nginx/shadowra-access.log"
    echo ""
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
echo "============================================"
echo "  Shadowra Gateway Installer (Server)"
echo "============================================"
echo ""

check_root
check_deps
setup_webroot
install_config
install_nginx
validate_nginx
reload_nginx
print_instructions
