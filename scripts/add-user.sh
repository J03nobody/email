#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────
#  add-user.sh — Add a virtual mailbox user
#  Usage: bash scripts/add-user.sh user@domain.com [password]
# ─────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"
USERS_FILE="$ROOT_DIR/data/users/users"
POSTFIX_VMBX="$ROOT_DIR/config/postfix/virtual_mailbox"

# ── Parse args ───────────────────────────────────────────────────
EMAIL="${1:-}"
if [[ -z "$EMAIL" ]]; then
    echo "Usage: $0 user@domain.com [password]"
    exit 1
fi

USER="${EMAIL%%@*}"
DOMAIN="${EMAIL##*@}"

if [[ -z "$USER" || -z "$DOMAIN" || "$USER" == "$EMAIL" ]]; then
    echo "Error: invalid email address '$EMAIL'"
    exit 1
fi

# ── Password ─────────────────────────────────────────────────────
if [[ -n "${2:-}" ]]; then
    PASSWORD="$2"
else
    read -r -s -p "Password for $EMAIL: " PASSWORD
    echo
    read -r -s -p "Confirm password: " PASSWORD2
    echo
    if [[ "$PASSWORD" != "$PASSWORD2" ]]; then
        echo "Error: passwords do not match"
        exit 1
    fi
fi

# ── Hash with SHA512-CRYPT (requires openssl or python3) ──────────
if command -v openssl &>/dev/null; then
    SALT=$(openssl rand -hex 8)
    HASH=$(openssl passwd -6 -salt "$SALT" "$PASSWORD")
elif command -v python3 &>/dev/null; then
    HASH=$(python3 -c "import crypt, sys; print(crypt.crypt(sys.argv[1], crypt.mksalt(crypt.METHOD_SHA512)))" "$PASSWORD")
else
    # Fall back to doveadm inside the container
    HASH=$(docker exec dovecot doveadm pw -s SHA512-CRYPT -p "$PASSWORD")
fi

# ── Dovecot passwd-file ───────────────────────────────────────────
touch "$USERS_FILE"

if grep -q "^${EMAIL}:" "$USERS_FILE" 2>/dev/null; then
    # Update existing
    sed -i "s|^${EMAIL}:.*|${EMAIL}:${HASH}|" "$USERS_FILE"
    echo "[add-user] Updated password for $EMAIL"
else
    echo "${EMAIL}:${HASH}" >> "$USERS_FILE"
    echo "[add-user] Created user $EMAIL in Dovecot"
fi

# ── Postfix virtual_mailbox ───────────────────────────────────────
if ! grep -q "^${EMAIL}" "$POSTFIX_VMBX" 2>/dev/null; then
    echo "${EMAIL}    ${DOMAIN}/${USER}/" >> "$POSTFIX_VMBX"
    echo "[add-user] Added $EMAIL to Postfix virtual_mailbox"
fi

# ── Rebuild Postfix hash tables ───────────────────────────────────
if docker ps --format '{{.Names}}' | grep -q '^postfix$'; then
    docker exec postfix postmap /etc/postfix/virtual_mailbox
    docker exec postfix postfix reload
    echo "[add-user] Reloaded Postfix"
fi

# ── Create mail directory ─────────────────────────────────────────
MAIL_DIR="$ROOT_DIR/data/mail/${DOMAIN}/${USER}/Maildir"
if [[ ! -d "$MAIL_DIR" ]]; then
    mkdir -p "$MAIL_DIR"/{cur,new,tmp}
    echo "[add-user] Created maildir at $MAIL_DIR"
fi

echo ""
echo "Done! $EMAIL is ready."
echo "Login at: https://\${MAIL_HOSTNAME} (webmail)"
echo "IMAP: ${DOMAIN}:993 | SMTP: ${DOMAIN}:587"
