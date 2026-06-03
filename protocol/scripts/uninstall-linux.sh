#!/usr/bin/env bash
# =============================================================================
# uninstall-linux.sh — Remove the shadowra:// protocol from Linux
# =============================================================================
set -euo pipefail

INSTALL_PREFIX="${SHADOWRA_PREFIX:-/usr/local}"

echo "============================================"
echo "  Shadowra Protocol Uninstaller (Linux)"
echo "============================================"
echo ""

if [[ $EUID -ne 0 ]]; then
    echo "This uninstaller requires root privileges."
    echo "Re-run with: sudo $0"
    exit 1
fi

echo "This will remove all Shadowra protocol components."
read -rp "Continue? [y/N] " confirm
[[ "$confirm" =~ ^[Yy]$ ]] || { echo "Aborted."; exit 0; }

echo ""
echo "[1/4] Removing handler..."
rm -f "${INSTALL_PREFIX}/bin/shadowra-handler"

echo "[2/4] Removing configuration and data..."
rm -rf /etc/shadowra
rm -rf /var/lib/shadowra
rm -rf /var/log/shadowra

echo "[3/4] Removing desktop entry..."
rm -f /usr/share/applications/shadowra-handler.desktop
if command -v update-desktop-database &>/dev/null; then
    update-desktop-database /usr/share/applications/ 2>/dev/null || true
fi

echo "[4/4] Note: user data in ~/.shadowra/ was NOT removed."
echo "       Remove it manually if desired:  rm -rf ~/.shadowra"
echo ""
echo "Uninstallation complete."
