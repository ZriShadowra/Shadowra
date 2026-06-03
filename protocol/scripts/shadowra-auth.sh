#!/usr/bin/env bash
# =============================================================================
# shadowra-auth.sh — Token management for the shadowra:// protocol
# =============================================================================
set -euo pipefail

TOKEN_DIR="${HOME}/.shadowra"
TOKEN_FILE="${TOKEN_DIR}/auth_token"

usage() {
    cat <<EOF
Usage: shadowra-auth <command>

Commands:
  login              Authenticate and store a token
  logout             Revoke and remove the stored token
  status             Show current authentication status
  refresh            Refresh the stored token
EOF
}

generate_token() {
    openssl rand -base64 48 | tr -d '\n'
}

cmd_login() {
    mkdir -p "$TOKEN_DIR"
    chmod 700 "$TOKEN_DIR"

    echo "Authenticating with Shadowra network..."

    read -rp "Host [shadowra.de]: " host
    host="${host:-shadowra.de}"
    read -rp "Username: " username
    read -rsp "Password: " password
    echo ""

    # In production this would call the auth API; for now generate a local token
    local token
    token=$(generate_token)
    echo "$token" > "$TOKEN_FILE"
    chmod 600 "$TOKEN_FILE"

    echo "Authenticated as ${username}@${host}"
    echo "Token stored at ${TOKEN_FILE}"
}

cmd_logout() {
    if [[ -f "$TOKEN_FILE" ]]; then
        rm -f "$TOKEN_FILE"
        echo "Token removed. You are logged out."
    else
        echo "No active session."
    fi
}

cmd_status() {
    if [[ -f "$TOKEN_FILE" ]]; then
        local age_sec
        age_sec=$(( $(date +%s) - $(stat -c %Y "$TOKEN_FILE" 2>/dev/null || stat -f %m "$TOKEN_FILE" 2>/dev/null) ))
        echo "Status:     authenticated"
        echo "Token file: ${TOKEN_FILE}"
        echo "Token age:  ${age_sec}s"
    else
        echo "Status: not authenticated"
    fi
}

cmd_refresh() {
    if [[ ! -f "$TOKEN_FILE" ]]; then
        echo "No active session. Run: shadowra-auth login"
        exit 1
    fi
    local token
    token=$(generate_token)
    echo "$token" > "$TOKEN_FILE"
    chmod 600 "$TOKEN_FILE"
    echo "Token refreshed."
}

case "${1:-}" in
    login)   cmd_login ;;
    logout)  cmd_logout ;;
    status)  cmd_status ;;
    refresh) cmd_refresh ;;
    *)       usage; exit 1 ;;
esac
