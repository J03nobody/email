#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────
#  gen-dkim.sh — Generate DKIM key pair for a domain
#  Usage: bash scripts/gen-dkim.sh [domain] [selector]
# ─────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

# Load .env if present
[[ -f "$ROOT_DIR/.env" ]] && { set -a; source "$ROOT_DIR/.env"; set +a; }

DOMAIN="${1:-${MAIL_DOMAIN:-}}"
SELECTOR="${2:-mail}"

if [[ -z "$DOMAIN" ]]; then
    echo "Usage: $0 domain.com [selector]"
    echo "  or set MAIL_DOMAIN in .env"
    exit 1
fi

DKIM_DIR="$ROOT_DIR/data/dkim"
KEY_FILE="$DKIM_DIR/${DOMAIN}.${SELECTOR}.key"
PUB_FILE="$DKIM_DIR/${DOMAIN}.${SELECTOR}.pub"

mkdir -p "$DKIM_DIR"

if [[ -f "$KEY_FILE" ]]; then
    echo "[dkim] Key already exists: $KEY_FILE"
    echo "  Delete it to regenerate."
else
    echo "[dkim] Generating 2048-bit RSA key for $DOMAIN (selector: $SELECTOR) …"
    openssl genrsa -out "$KEY_FILE" 2048
    openssl rsa -in "$KEY_FILE" -pubout -out "$PUB_FILE"
    chmod 600 "$KEY_FILE"
    echo "[dkim] Key written to $KEY_FILE"
fi

# ── Extract DNS TXT record value ──────────────────────────────────
PUB_KEY=$(openssl rsa -in "$KEY_FILE" -pubout 2>/dev/null \
    | grep -v '^-----' \
    | tr -d '\n')

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Add this DNS TXT record:"
echo ""
echo "  Name:  ${SELECTOR}._domainkey.${DOMAIN}"
echo "  Value: v=DKIM1; k=rsa; p=${PUB_KEY}"
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# ── Reload Rspamd if running ──────────────────────────────────────
if docker ps --format '{{.Names}}' | grep -q '^rspamd$'; then
    docker exec rspamd rspamadm control reload 2>/dev/null || true
    echo "[dkim] Rspamd reloaded"
fi
