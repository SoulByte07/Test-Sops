#!/bin/bash
set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOPS_CONFIG="$PROJECT_DIR/.sops.yaml"
ENV_FILE="$PROJECT_DIR/.env.local"
ENCRYPTED_FILE="$PROJECT_DIR/.env.sops"
AGE_KEY_DIR="${HOME}/.ssh/sops/"
AGE_KEY_FILE="${AGE_KEY_DIR}/soul.pub"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

usage() {
    cat <<EOF
Usage: $SCRIPT_NAME <command>

Commands:
  keygen    Generate age key and configure .sops.yaml
  encrypt   Encrypt .env.local → .env.sops
  decrypt   Decrypt .env.sops → .env.local
  help      Show this help
EOF
}

log_info()  { echo -e "${GREEN}[✓]${NC} $1"; }
log_warn()  { echo -e "${YELLOW}[!]${NC} $1"; }
log_error() { echo -e "${RED}[✗]${NC} $1"; }

cmd_keygen() {
    if ! command -v age-keygen &>/dev/null; then
        log_error "age-keygen not found. Install it: sudo pacman -S age"
        exit 1
    fi

    mkdir -p "$AGE_KEY_DIR"

    if [[ -f "$AGE_KEY_FILE" ]]; then
        log_warn "Age key already exists at $AGE_KEY_FILE"
        log_info "Using existing key"
    else
        age-keygen -o "$AGE_KEY_FILE"
        log_info "Age key generated at $AGE_KEY_FILE"
    fi

    local pubkey
    pubkey="$(grep -oP '# public key: \K.*' "$AGE_KEY_FILE" || true)"
    if [[ -z "$pubkey" ]]; then
        log_error "Could not extract public key from $AGE_KEY_FILE"
        exit 1
    fi
    log_info "Public key: $pubkey"

    if [[ ! -f "$SOPS_CONFIG" ]]; then
        cat > "$SOPS_CONFIG" <<SOPSYAML
creation_rules:
  - path_regex: \.env\.sops\$
    age: $pubkey
SOPSYAML
        log_info "Created $SOPS_CONFIG"
    else
        if grep -qF "$pubkey" "$SOPS_CONFIG" 2>/dev/null; then
            log_info "Public key already present in $SOPS_CONFIG"
        else
            sed -i "/^    age:/ s/\$/,$pubkey/" "$SOPS_CONFIG"
            log_info "Added public key to $SOPS_CONFIG"
        fi
    fi

    echo ""
    echo "Share this public key with your team:"
    echo "  $pubkey"
    echo ""
    echo "Teammates run '$SCRIPT_NAME keygen', then add their public key to $SOPS_CONFIG"
}

cmd_encrypt() {
    if ! command -v sops &>/dev/null; then
        log_error "sops not found. Install it: sudo pacman -S sops"
        exit 1
    fi
    if [[ ! -f "$SOPS_CONFIG" ]]; then
        log_error "$SOPS_CONFIG not found. Run '$SCRIPT_NAME keygen' first"
        exit 1
    fi
    if [[ ! -f "$ENV_FILE" ]]; then
        log_error "$ENV_FILE not found. Create it first (e.g. touch .env.local && chmod 600 .env.local)"
        exit 1
    fi

    sops encrypt "$ENV_FILE" > "$ENCRYPTED_FILE"
    log_info "Encrypted $ENV_FILE → $ENCRYPTED_FILE"
}

cmd_decrypt() {
    if ! command -v sops &>/dev/null; then
        log_error "sops not found. Install it: sudo pacman -S sops"
        exit 1
    fi
    if [[ ! -f "$ENCRYPTED_FILE" ]]; then
        log_error "$ENCRYPTED_FILE not found"
        exit 1
    fi

    sops decrypt "$ENCRYPTED_FILE" > "$ENV_FILE"
    log_info "Decrypted $ENCRYPTED_FILE → $ENV_FILE"
}

case "${1:-help}" in
    keygen)  cmd_keygen ;;
    encrypt) cmd_encrypt ;;
    decrypt) cmd_decrypt ;;
    help|--help|-h) usage ;;
    *)
        log_error "Unknown command: $1"
        echo ""
        usage
        exit 1
        ;;
esac
