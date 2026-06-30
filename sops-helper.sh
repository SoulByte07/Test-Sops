#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ "$(basename "$SCRIPT_DIR")" == "bin" ]]; then
    PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
else
    PROJECT_DIR="$SCRIPT_DIR"
fi
SOPS_CONFIG="$PROJECT_DIR/.sops.yaml"
ENV_FILE="$PROJECT_DIR/.env.local"
ENCRYPTED_FILE="$PROJECT_DIR/.env.sops"
AGE_KEY_DIR="${HOME}/.ssh/sops"
AGE_KEY_FILE="${AGE_KEY_DIR}/soul.pub"
export SOPS_AGE_KEY_FILE="$AGE_KEY_FILE"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

cleanup() {
    tput rmcup 2>/dev/null || true
    stty echo 2>/dev/null || true
}
trap cleanup EXIT INT TERM

log_info()  { echo -e "${GREEN}[✓]${NC} $1"; }
log_warn()  { echo -e "${YELLOW}[!]${NC} $1"; }
log_error() { echo -e "${RED}[✗]${NC} $1"; }

print_banner() {
    echo ""
    echo -e "${CYAN}╔══════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║         🔐  SOPS Secret Manager         ║${NC}"
    echo -e "${CYAN}╚══════════════════════════════════════════╝${NC}"
    echo ""
}

# ──────────────────────────────────────
# fzf preview helper (runs in subprocess)
# ──────────────────────────────────────
preview_cmd() {
    case "$1" in
        *Keygen*)
            if [[ -f "$AGE_KEY_FILE" ]]; then
                echo "✓ Key exists at $AGE_KEY_FILE"
                echo ""
                echo "--- contents ---"
                cat "$AGE_KEY_FILE"
            else
                echo "✗ No age key yet"
                echo ""
                echo "Generate one with this action."
            fi
            ;;
        *Encrypt*)
            if [[ -f "$ENV_FILE" ]]; then
                local lines
                lines=$(wc -l < "$ENV_FILE" 2>/dev/null || echo 0)
                echo "✓ $ENV_FILE ($lines lines)"
                echo ""
                echo "--- contents ---"
                cat "$ENV_FILE"
            else
                echo "✗ $ENV_FILE not found"
                echo ""
                echo "Create it first, then run Encrypt."
            fi
            ;;
        *Decrypt*)
            if [[ -f "$ENCRYPTED_FILE" ]]; then
                local lines
                lines=$(wc -l < "$ENCRYPTED_FILE" 2>/dev/null || echo 0)
                echo "✓ $ENCRYPTED_FILE ($lines lines)"
                if command -v sops &>/dev/null; then
                    echo ""
                    echo "--- decrypted contents ---"
                    sops decrypt "$ENCRYPTED_FILE" 2>/dev/null || echo "(cannot decrypt)"
                fi
            else
                echo "✗ $ENCRYPTED_FILE not found"
                echo ""
                echo "Encrypt one first, then Decrypt."
            fi
            ;;
        *Show*Key*)
            if [[ -f "$AGE_KEY_FILE" ]]; then
                local pubkey
                pubkey="$(grep -oP '# public key: \K.*' "$AGE_KEY_FILE" 2>/dev/null || true)"
                if [[ -n "$pubkey" ]]; then
                    echo "Public key:"
                    echo ""
                    echo "  $pubkey"
                    echo ""
                    echo "Add this to your team's .sops.yaml"
                else
                    echo "Key file exists at $AGE_KEY_FILE"
                    echo ""
                    cat "$AGE_KEY_FILE"
                fi
            else
                echo "✗ No key found. Run Keygen first."
            fi
            ;;
    esac
}
export -f preview_cmd
export AGE_KEY_DIR AGE_KEY_FILE ENV_FILE ENCRYPTED_FILE SOPS_CONFIG

# ──────────────────────────────────────
# Commands
# ──────────────────────────────────────
cmd_keygen() {
    print_banner

    if ! command -v age-keygen &>/dev/null; then
        log_error "age-keygen not found. Install: sudo pacman -S age"
        return 1
    fi

    mkdir -p "$AGE_KEY_DIR"

    if [[ -f "$AGE_KEY_FILE" ]]; then
        log_warn "Key already exists at $AGE_KEY_FILE"
        read -p "Overwrite? (y/N) " confirm
        if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
            log_info "Keeping existing key"
        else
            rm -f "$AGE_KEY_FILE"
            age-keygen -o "$AGE_KEY_FILE" 2>/dev/null
            log_info "Key regenerated"
        fi
    else
        age-keygen -o "$AGE_KEY_FILE"
        log_info "Key generated"
    fi

    if [[ ! -f "$AGE_KEY_FILE" ]]; then
        log_error "Key file not found after generation"
        return 1
    fi

    local pubkey
    pubkey="$(grep -oP '# public key: \K.*' "$AGE_KEY_FILE" || true)"
    if [[ -z "$pubkey" ]]; then
        log_error "Could not extract public key"
        return 1
    fi

    if [[ ! -f "$SOPS_CONFIG" ]]; then
        cat > "$SOPS_CONFIG" <<SOPSYAML
creation_rules:
  - path_regex: \.env\.(local|sops)\$
    age: $pubkey
SOPSYAML
        log_info "Created $SOPS_CONFIG"
    else
        local existing_keys
        existing_keys="$(grep -oP '^\s+age:\s*\K.*' "$SOPS_CONFIG" || true)"
        existing_keys="$(echo "$existing_keys" | xargs)"

        if echo "$existing_keys" | tr ',' '\n' | xargs | grep -qF "$pubkey"; then
            log_info "Public key already in $SOPS_CONFIG"
        else
            if [[ -z "$existing_keys" || "$existing_keys" == "age1..." ]]; then
                local merged="$pubkey"
            else
                local merged="${existing_keys},${pubkey}"
            fi

            cat > "$SOPS_CONFIG" <<SOPSYAML
creation_rules:
  - path_regex: \.env\.(local|sops)\$
    age: $merged
SOPSYAML
            log_info "Added public key to $SOPS_CONFIG"
        fi
    fi

    echo ""
    echo -e "  ${BOLD}Public key:${NC} ${GREEN}$pubkey${NC}"
    echo ""
    echo "Share this key with your team so they can add it to .sops.yaml"
}

cmd_encrypt() {
    print_banner

    if ! command -v sops &>/dev/null; then
        log_error "sops not found. Install: sudo pacman -S sops"
        return 1
    fi
    if [[ ! -f "$SOPS_CONFIG" ]]; then
        log_error ".sops.yaml not found. Run Keygen first"
        return 1
    fi
    if [[ ! -f "$ENV_FILE" ]]; then
        log_error "$ENV_FILE not found"
        return 1
    fi
    if grep -qF "age1..." "$SOPS_CONFIG" 2>/dev/null; then
        log_error ".sops.yaml has placeholder key. Run Keygen first"
        return 1
    fi

    if [[ -f "$ENCRYPTED_FILE" ]]; then
        log_warn "$ENCRYPTED_FILE already exists"
        read -p "Overwrite? (y/N) " confirm
        if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
            log_info "Cancelled"
            return 0
        fi
    fi

    if sops encrypt "$ENV_FILE" > "$ENCRYPTED_FILE"; then
        log_info "Encrypted: $ENV_FILE → $ENCRYPTED_FILE"
    else
        rm -f "$ENCRYPTED_FILE"
        log_error "Encryption failed"
        return 1
    fi
}

cmd_decrypt() {
    print_banner

    if ! command -v sops &>/dev/null; then
        log_error "sops not found. Install: sudo pacman -S sops"
        return 1
    fi
    if [[ ! -f "$ENCRYPTED_FILE" ]]; then
        log_error "$ENCRYPTED_FILE not found"
        return 1
    fi
    if grep -qF "age1..." "$SOPS_CONFIG" 2>/dev/null; then
        log_error ".sops.yaml has placeholder key. Run Keygen first"
        return 1
    fi

    if [[ -f "$ENV_FILE" ]]; then
        log_warn "$ENV_FILE already exists"
        read -p "Overwrite? (y/N) " confirm
        if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
            log_info "Cancelled"
            return 0
        fi
    fi

    if sops decrypt "$ENCRYPTED_FILE" > "$ENV_FILE"; then
        log_info "Decrypted: $ENCRYPTED_FILE → $ENV_FILE"
    else
        rm -f "$ENV_FILE"
        log_error "Decryption failed"
        return 1
    fi
}

show_pubkey() {
    print_banner

    if [[ ! -f "$AGE_KEY_FILE" ]]; then
        log_error "No key found at $AGE_KEY_FILE"
        return 1
    fi

    local pubkey
    pubkey="$(grep -oP '# public key: \K.*' "$AGE_KEY_FILE" || true)"
    if [[ -z "$pubkey" ]]; then
        log_error "No public key found in $AGE_KEY_FILE"
        return 1
    fi

    echo -e "  ${BOLD}Public key:${NC}"
    echo ""
    echo -e "  ${GREEN}$pubkey${NC}"
    echo ""
    echo -e "  File: ${YELLOW}$AGE_KEY_FILE${NC}"
}

# ──────────────────────────────────────
# Main menu loop
# ──────────────────────────────────────
main() {
    if ! command -v fzf &>/dev/null; then
        echo "fzf not found. Install: sudo pacman -S fzf"
        exit 1
    fi

    tput smcup
    cd "$PROJECT_DIR"

    while true; do
        local choice
        choice=$(
            printf "%s\n" \
                "🔑  Keygen" \
                "🔒  Encrypt" \
                "🔓  Decrypt" \
                "📋  Show Key" \
                "❌  Quit" \
                | fzf --prompt="Select > " \
                    --reverse \
                    --border \
                    --info=inline \
                    --header='╔══════════════════════════════════════════╗
║         🔐  SOPS Secret Manager         ║
╚══════════════════════════════════════════╝' \
                    --preview='bash -c "preview_cmd \"\$1\"" _ {}' \
                    --preview-window='right:45%:wrap'
        ) || true

        case "$choice" in
            *Keygen*)   cmd_keygen || true ;;
            *Encrypt*)  cmd_encrypt || true ;;
            *Decrypt*)  cmd_decrypt || true ;;
            *Show*Key*) show_pubkey || true ;;
            *Quit*|"")  break ;;
        esac

        if [[ -n "$choice" && "$choice" != *Quit* ]]; then
            echo ""
            echo -e "${YELLOW}────────────────────────────────────────${NC}"
            read -p "Press ENTER to continue" _
        fi
    done

    cleanup
}

main "$@"
