#!/usr/bin/env bash
# =============================================================================
# shadowra-handler.sh — Core URI handler for the shadowra:// protocol (Linux)
# =============================================================================
set -euo pipefail

SHADOWRA_VERSION="1.0.0"
CONF_DIR="${SHADOWRA_CONF_DIR:-/etc/shadowra}"
DATA_DIR="${SHADOWRA_DATA_DIR:-/var/lib/shadowra}"
CACHE_DIR="${SHADOWRA_CACHE_DIR:-${HOME}/.shadowra/cache}"
LOG_FILE="${SHADOWRA_LOG:-/var/log/shadowra/protocol.log}"
AUTH_TOKEN_FILE="${HOME}/.shadowra/auth_token"

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------
log() {
    local level="$1"; shift
    local ts
    ts=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
    printf '{"ts":"%s","level":"%s","msg":"%s"}\n' "$ts" "$level" "$*" >> "$LOG_FILE" 2>/dev/null || true
}

die() { log "error" "$*"; echo "shadowra: error: $*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# URI parser — shadowra://host/namespace/resource?query#fragment
# ---------------------------------------------------------------------------
parse_uri() {
    local uri="$1"

    [[ "$uri" =~ ^shadowra:// ]] || die "not a shadowra:// URI: $uri"

    local remainder="${uri#shadowra://}"

    SRA_HOST="${remainder%%/*}"
    remainder="${remainder#*/}"

    SRA_NAMESPACE="${remainder%%/*}"
    local after_ns="${remainder#*/}"
    if [[ "$after_ns" != "$remainder" ]]; then
        remainder="$after_ns"
        SRA_RESOURCE="${remainder%%\?*}"
        SRA_RESOURCE="${SRA_RESOURCE%%#*}"
    else
        SRA_RESOURCE=""
    fi

    SRA_QUERY=""
    if [[ "$uri" == *"?"* ]]; then
        SRA_QUERY="${uri#*\?}"
        SRA_QUERY="${SRA_QUERY%%#*}"
    fi

    SRA_FRAGMENT=""
    if [[ "$uri" == *"#"* ]]; then
        SRA_FRAGMENT="${uri##*#}"
    fi

    : "${SRA_HOST:=shadowra.de}"
    : "${SRA_NAMESPACE:=app}"
}

# ---------------------------------------------------------------------------
# Configuration loader
# ---------------------------------------------------------------------------
load_config() {
    local conf_file="${CONF_DIR}/protocol.conf"
    if [[ ! -f "$conf_file" ]]; then
        log "warn" "config not found at $conf_file, using defaults"
        SRA_PORT=7700
        SRA_TLS=true
        SRA_TIMEOUT=15000
        return
    fi

    SRA_PORT=$(grep -E '^default_port' "$conf_file" | awk -F'=' '{print $2}' | tr -d ' ')
    SRA_TLS=$(grep -E '^enabled' "$conf_file" | head -1 | awk -F'=' '{print $2}' | tr -d ' ')
    SRA_TIMEOUT=$(grep -E '^timeout_ms' "$conf_file" | awk -F'=' '{print $2}' | tr -d ' ')

    : "${SRA_PORT:=7700}"
    : "${SRA_TLS:=true}"
    : "${SRA_TIMEOUT:=15000}"
}

# ---------------------------------------------------------------------------
# Auth
# ---------------------------------------------------------------------------
load_auth_token() {
    if [[ -f "$AUTH_TOKEN_FILE" ]]; then
        SRA_TOKEN=$(<"$AUTH_TOKEN_FILE")
    else
        SRA_TOKEN=""
        log "warn" "no auth token found at $AUTH_TOKEN_FILE"
    fi
}

# ---------------------------------------------------------------------------
# Namespace dispatch
# ---------------------------------------------------------------------------
dispatch() {
    case "$SRA_NAMESPACE" in
        app)
            handle_app "$SRA_HOST" "$SRA_RESOURCE" "$SRA_QUERY"
            ;;
        api)
            handle_api "$SRA_HOST" "$SRA_RESOURCE" "$SRA_QUERY"
            ;;
        stream)
            handle_stream "$SRA_HOST" "$SRA_RESOURCE" "$SRA_QUERY"
            ;;
        file)
            handle_file "$SRA_HOST" "$SRA_RESOURCE" "$SRA_QUERY"
            ;;
        node)
            handle_node "$SRA_HOST" "$SRA_RESOURCE" "$SRA_QUERY"
            ;;
        mesh)
            handle_mesh "$SRA_HOST" "$SRA_RESOURCE" "$SRA_QUERY"
            ;;
        *)
            die "unknown namespace: $SRA_NAMESPACE"
            ;;
    esac
}

# ---------------------------------------------------------------------------
# Namespace handlers
# ---------------------------------------------------------------------------
build_url() {
    local host="$1" resource="$2" query="$3"
    local scheme="https"
    local port="$SRA_PORT"
    [[ "$SRA_TLS" != "true" ]] && scheme="http"
    local url="${scheme}://${host}:${port}/${SRA_NAMESPACE}/${resource}"
    [[ -n "$query" ]] && url="${url}?${query}"
    echo "$url"
}

http_get() {
    local url="$1"
    local timeout_sec=$(( SRA_TIMEOUT / 1000 ))
    local -a curl_args=( -sS --max-time "$timeout_sec" )
    [[ -n "${SRA_TOKEN:-}" ]] && curl_args+=( -H "Authorization: Bearer ${SRA_TOKEN}" )
    curl_args+=( "$url" )
    curl "${curl_args[@]}"
}

handle_app() {
    local host="$1" resource="$2" query="$3"
    local url
    url=$(build_url "$host" "$resource" "$query")
    log "info" "APP GET $url"

    if command -v xdg-open &>/dev/null; then
        xdg-open "$url"
    elif command -v open &>/dev/null; then
        open "$url"
    else
        echo "Open in browser: $url"
    fi
}

handle_api() {
    local host="$1" resource="$2" query="$3"
    local url
    url=$(build_url "$host" "$resource" "$query")
    log "info" "API GET $url"
    http_get "$url"
}

handle_stream() {
    local host="$1" resource="$2" query="$3"
    local scheme="wss"
    [[ "$SRA_TLS" != "true" ]] && scheme="ws"
    local ws_url="${scheme}://${host}:${SRA_PORT}/stream/${resource}"
    [[ -n "$query" ]] && ws_url="${ws_url}?${query}"
    log "info" "STREAM CONNECT $ws_url"

    if command -v websocat &>/dev/null; then
        exec websocat "$ws_url"
    else
        echo "Stream endpoint: $ws_url"
        echo "(install websocat for interactive streaming)"
    fi
}

handle_file() {
    local host="$1" resource="$2" query="$3"
    local url
    url=$(build_url "$host" "$resource" "$query")
    log "info" "FILE GET $url"

    local dest="${CACHE_DIR}/${resource##*/}"
    mkdir -p "$(dirname "$dest")"
    local timeout_sec=$(( SRA_TIMEOUT / 1000 ))
    curl -sS --max-time "$timeout_sec" -o "$dest" "$url"
    echo "$dest"
}

handle_node() {
    local host="$1" resource="$2" query="$3"
    local url
    url=$(build_url "$host" "$resource" "$query")
    log "info" "NODE GET $url"
    http_get "$url"
}

handle_mesh() {
    local host="$1" resource="$2" query="$3"
    local url
    url=$(build_url "$host" "$resource" "$query")
    log "info" "MESH GET $url"
    http_get "$url"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
main() {
    case "${1:-}" in
        --version|-v)
            echo "shadowra-handler ${SHADOWRA_VERSION}"
            exit 0
            ;;
        --help|-h)
            echo "Usage: shadowra-handler <shadowra://uri>"
            echo "       shadowra-handler --version"
            exit 0
            ;;
        "")
            die "no URI provided. Usage: shadowra-handler <shadowra://uri>"
            ;;
    esac

    mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || true
    mkdir -p "$CACHE_DIR" 2>/dev/null || true

    load_config
    load_auth_token
    parse_uri "$1"

    log "info" "handling $1 -> host=$SRA_HOST ns=$SRA_NAMESPACE res=$SRA_RESOURCE"
    dispatch
}

main "$@"
