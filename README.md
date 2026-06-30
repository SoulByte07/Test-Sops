# 🔐 SOPS Secret Manager

Encrypt `.env.local` → `.env.sops` using [SOPS](https://github.com/getsops/sops) + [age](https://age-encryption.org/).  
Backed by a Catppuccin-themed TUI helper script that works on macOS, Linux, and WSL.

---

## Requirements

| Tool | Purpose |
|---|---|
| [age](https://age-encryption.org/) | Encryption backend |
| [sops](https://github.com/getsops/sops) | Secrets management |
| [fzf](https://github.com/junegunn/fzf) | TUI menu |
| bash 3.2+ | Built-in on macOS, Linux, WSL |

### Install dependencies

```bash
# Arch / Manjaro
sudo pacman -S age sops fzf

# macOS
brew install age sops fzf

# Debian / Ubuntu
sudo apt install age sops fzf

# Fedora
sudo dnf install age sops fzf
```

The script also prints the correct install command if a tool is missing.

---

## Quick Start

```bash
# 1. Clone the repo and cd in
git clone https://github.com/SoulByte07/Test-Sops.git
cd Test-Sops/

# 2. (Optional) Set your own key name
#    By default the key file is named "soul".
#    Edit AGE_KEY_FILE in sops-helper.sh to use your name:
#      AGE_KEY_FILE="${AGE_KEY_DIR}/alice"

# 3. Generate your age key and configure SOPS
./sops-helper.sh
   → Select "Keygen"
```

This creates:
- `~/.ssh/sops/<your-name>` — your private age key (**never share or commit this**)
- `.sops.yaml` — project config with your public key

---

## Daily Workflow

### Edit secrets

```bash
vim .env.local
```

### Encrypt (save to git)

```bash
./sops-helper.sh → Encrypt
git add .env.sops
git commit -m "update secrets"
```

### Decrypt (restore from encrypted)

```bash
./sops-helper.sh → Decrypt
```

---

## Files

| File | Tracked | Purpose |
|---|---|---|
| `.env.local` | ❌ `.gitignore` | Plaintext secrets — edit this |
| `.env.sops` | ✅ | Encrypted secrets — push to git |
| `.sops.yaml` | ✅ | SOPS config with team public keys |
| `sops-helper.sh` | ✅ | TUI helper script |
| `~/.ssh/sops/<your-name>` | ❌ never | Your private age key (file name set in script) |
| `~/.ssh/sops/<your-name>.pub` | ❌ never | Your public age key |

---

## Team Collaboration

1. Every team member runs **Keygen** to generate their own age key
2. Run **Show Key** to get your public key, share it with the team
3. Add all public keys to `.sops.yaml`:

```yaml
creation_rules:
  - path_regex: \.env\.(local|sops)$
    age: age1yourkey...,age1teammateA...,age1teammateB...
```

4. Anyone can **Encrypt** — SOPS encrypts for **all** listed keys simultaneously
5. Each member decrypts with their own private key — no shared secrets

### New member setup

1. Set your own key name in `sops-helper.sh` (change `soul` to your name)
2. Run **Keygen** to generate your key and add it to `.sops.yaml`

```bash
git clone https://github.com/SoulByte07/Test-Sops.git
# Edit AGE_KEY_FILE in sops-helper.sh to your name first
./sops-helper.sh → Keygen     # generates key + adds to .sops.yaml
git add .sops.yaml && git commit
./sops-helper.sh → Decrypt    # restores .env.local
```

---

## Notes

- Each team member should change `AGE_KEY_FILE` in `sops-helper.sh` from `soul` to their own name (e.g. `alice`). This keeps keys organized and avoids conflicts
- The script auto-detects your OS and suggests the correct install command
- `.env.local` is gitignored by convention — add it to your `.gitignore` if not already present
