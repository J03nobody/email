#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────
#  remove-user.sh — Remove a virtual mailbox user
#  Usage: bash scripts/remove-user.sh user@domain.com [--delete-mail]
# ─────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"
USERS_FILE="$ROOT_DIR/data/users/users"
POSTFIX_VMBX="$ROOT_DIR/config/postfix/virtual_mailbox"

EMAIL="${1:-}"
DELETE_MAIL="${2:-}"

if [[ -z "$EMAIL" ]]; then
    echo "Usage: $0 user@domain.com [--delete-mail]"
    exit 1
fi

USER="${EMAIL%%@*}"
DOMAIN="${EMAIL##*@}"

# Confirm
read -r -p "Remove user '$EMAIL'? This cannot be undone. [y/N] " CONFIRM
[[ "$CONFIRM" =~ ^[Yy]$ ]] || { echo "Aborted."; exit 0; }

# Remove from Dovecot passwd-file
sed -i "/^${EMAIL}:/d" "$USERS_FILE"
echo "[remove-user] Removed $EMAIL from Dovecot"

# Remove from Postfix virtual_mailbox
sed -i "/^${EMAIL}/d" "$POSTFIX_VMBX"
echo "[remove-user] Removed $EMAIL from Postfix"

# Reload Postfix
if docker ps --format '{{.Names}}' | grep -q '^postfix$'; then
    docker exec postfix postmap /etc/postfix/virtual_mailbox
    docker exec postfix postfix reload
fi

# Optionally delete mail data
if [[ "$DELETE_MAIL" == "--delete-mail" ]]; then
    MAIL_DIR="$ROOT_DIR/data/mail/${DOMAIN}/${USER}"
    if [[ -d "$MAIL_DIR" ]]; then
        read -r -p "Permanently delete mail data at $MAIL_DIR? [y/N] " CONFIRM2
        if [[ "$CONFIRM2" =~ ^[Yy]$ ]]; then
            rm -rf "$MAIL_DIR"
            echo "[remove-user] Deleted mail data for $EMAIL"
        fi
    fi
fi

echo "Done. $EMAIL has been removed."
