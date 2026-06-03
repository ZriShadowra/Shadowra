#!/usr/bin/env bash
# =============================================================================
# install-linux.sh — Install & register the shadowra:// protocol on Linux
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROTO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

INSTALL_PREFIX="${SHADOWRA_PREFIX:-/usr/local}"
CONF_DIR="/etc/shadowra"
DATA_DIR="/var/lib/shadowra"
LOG_DIR="/var/log/shadowra"
CERT_DIR="${CONF_DIR}/certs"
USER_DIR="${HOME}/.shadowra"

echo "============================================"
echo "  Shadowra Protocol Installer (Linux)"
echo "============================================"
echo ""

# ---------------------------------------------------------------------------
# Pre-flight
# ---------------------------------------------------------------------------
check_root() {
    if [[ $EUID -ne 0 ]]; then
        echo "This installer requires root privileges."
        echo "Re-run with: sudo $0"
        exit 1
    fi
}

# ---------------------------------------------------------------------------
# Directory setup
# ---------------------------------------------------------------------------
create_dirs() {
    echo "[1/6] Creating directories..."
    mkdir -p "$CONF_DIR" "$CERT_DIR" "$DATA_DIR" "$LOG_DIR"
    mkdir -p "${INSTALL_PREFIX}/bin"
    # User-level dirs (created as invoking user)
    local real_user="${SUDO_USER:-$USER}"
    local real_home
    real_home=$(eval echo "~${real_user}")
    sudo -u "$real_user" mkdir -p "${real_home}/.shadowra/cache"
    echo "  done."
}

# ---------------------------------------------------------------------------
# Install handler binary/script
# ---------------------------------------------------------------------------
install_handler() {
    echo "[2/6] Installing protocol handler..."
    install -m 0755 "${PROTO_ROOT}/handlers/shadowra-handler.sh" "${INSTALL_PREFIX}/bin/shadowra-handler"
    echo "  installed -> ${INSTALL_PREFIX}/bin/shadowra-handler"
}

# ---------------------------------------------------------------------------
# Install configuration
# ---------------------------------------------------------------------------
install_config() {
    echo "[3/6] Installing configuration..."
    for f in "${PROTO_ROOT}"/conf/*.conf; do
        install -m 0644 "$f" "${CONF_DIR}/$(basename "$f")"
        echo "  $(basename "$f") -> ${CONF_DIR}/"
    done
}

# ---------------------------------------------------------------------------
# Generate self-signed CA (development)
# ---------------------------------------------------------------------------
generate_dev_certs() {
    echo "[4/6] Generating development TLS certificates..."
    if [[ -f "${CERT_DIR}/shadowra-ca.pem" ]]; then
        echo "  certificates already exist, skipping."
        return
    fi

    openssl req -x509 -newkey rsa:4096 -sha256 -days 3650 \
        -nodes -keyout "${CERT_DIR}/shadowra-ca.key" \
        -out "${CERT_DIR}/shadowra-ca.pem" \
        -subj "/CN=Shadowra Dev CA/O=Shadowra/C=US" 2>/dev/null

    openssl req -newkey rsa:2048 -nodes \
        -keyout "${CERT_DIR}/server.key" \
        -out "${CERT_DIR}/server.csr" \
        -subj "/CN=*.shadowra.net/O=Shadowra/C=US" 2>/dev/null

    openssl x509 -req -in "${CERT_DIR}/server.csr" \
        -CA "${CERT_DIR}/shadowra-ca.pem" \
        -CAkey "${CERT_DIR}/shadowra-ca.key" \
        -CAcreateserial -out "${CERT_DIR}/server.crt" \
        -days 825 -sha256 2>/dev/null

    rm -f "${CERT_DIR}/server.csr"
    chmod 600 "${CERT_DIR}"/*.key
    chmod 644 "${CERT_DIR}"/*.pem "${CERT_DIR}"/*.crt
    echo "  CA and server certs generated in ${CERT_DIR}/"
}

# ---------------------------------------------------------------------------
# Register with xdg (freedesktop)
# ---------------------------------------------------------------------------
register_xdg() {
    echo "[5/6] Registering shadowra:// protocol with the desktop..."

    local desktop_file="/usr/share/applications/shadowra-handler.desktop"
    cat > "$desktop_file" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Shadowra Protocol Handler
Exec=${INSTALL_PREFIX}/bin/shadowra-handler %u
StartupNotify=false
Terminal=false
MimeType=x-scheme-handler/shadowra;
NoDisplay=true
DESKTOP

    if command -v xdg-mime &>/dev/null; then
        xdg-mime default shadowra-handler.desktop x-scheme-handler/shadowra
        echo "  xdg-mime registered."
    fi

    if command -v update-desktop-database &>/dev/null; then
        update-desktop-database /usr/share/applications/ 2>/dev/null || true
    fi

    echo "  desktop entry -> $desktop_file"
}

# ---------------------------------------------------------------------------
# Verification
# ---------------------------------------------------------------------------
verify() {
    echo "[6/6] Verifying installation..."
    local ok=true

    [[ -x "${INSTALL_PREFIX}/bin/shadowra-handler" ]] || { echo "  FAIL: handler not found"; ok=false; }
    [[ -f "${CONF_DIR}/shadowra-protocol.conf" ]]     || { echo "  FAIL: config not found"; ok=false; }
    [[ -f "${CERT_DIR}/shadowra-ca.pem" ]]             || { echo "  WARN: dev certs not generated (openssl missing?)"; }

    if $ok; then
        echo ""
        echo "  Installation complete."
        echo ""
        echo "  Test with:  shadowra-handler shadowra://shadowra.de/app/dashboard"
        echo "  Config at:  ${CONF_DIR}/shadowra-protocol.conf"
        echo "  Logs at:    ${LOG_DIR}/protocol.log"
    else
        echo ""
        echo "  Installation completed with warnings."
    fi
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
main() {
    check_root
    create_dirs
    install_handler
    install_config
    generate_dev_certs
    register_xdg
    verify
}

main "$@"
