#!/usr/bin/env bash
# =============================================================================
# shadowra-uri.sh — URI construction and validation utilities
# =============================================================================
# Source this in scripts: . /usr/local/lib/shadowra/shadowra-uri.sh

shadowra_build_uri() {
    local host="${1:-shadowra.de}"
    local namespace="${2:-app}"
    local resource="${3:-}"
    local query="${4:-}"
    local fragment="${5:-}"

    local uri="shadowra://${host}/${namespace}"
    [[ -n "$resource" ]] && uri="${uri}/${resource}"
    [[ -n "$query" ]] && uri="${uri}?${query}"
    [[ -n "$fragment" ]] && uri="${uri}#${fragment}"
    echo "$uri"
}

shadowra_validate_uri() {
    local uri="$1"
    if [[ ! "$uri" =~ ^shadowra://[a-zA-Z0-9._-]+(/[a-zA-Z0-9._/-]*)? ]]; then
        return 1
    fi
    return 0
}

shadowra_extract_host() {
    local uri="$1"
    local remainder="${uri#shadowra://}"
    echo "${remainder%%/*}"
}

shadowra_extract_namespace() {
    local uri="$1"
    local remainder="${uri#shadowra://}"
    remainder="${remainder#*/}"
    echo "${remainder%%/*}"
}

SHADOWRA_VALID_NAMESPACES="app api stream file node mesh"

shadowra_is_valid_namespace() {
    local ns="$1"
    [[ " $SHADOWRA_VALID_NAMESPACES " == *" $ns "* ]]
}
