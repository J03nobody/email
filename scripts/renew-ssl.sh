#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────
#  renew-ssl.sh — Renew Let's Encrypt certificate and reload services
#  Add to cron: 0 3 1 * * /path/to/email/scripts/renew-ssl.sh
# ─────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

[[ -f "$ROOT_DIR/.env" ]] && { set -a; source "$ROOT_DIR/.env"; set +a; }
: "${MAIL_HOSTNAME:?MAIL_HOSTNAME must be set}"

echo "[ssl] Renewing certificate for $MAIL_HOSTNAME …"

# Stop nginx temporarily to free port 80
docker compose -f "$ROOT_DIR/docker-compose.yml" stop nginx

certbot renew --standalone --non-interactive 2>&1

# Copy renewed certs
CERT_PATH="/etc/letsencrypt/live/$MAIL_HOSTNAME"
if [[ -d "$CERT_PATH" ]]; then
    cp "$CERT_PATH/fullchain.pem" "$ROOT_DIR/data/ssl/"
    cp "$CERT_PATH/privkey.pem"   "$ROOT_DIR/data/ssl/"
    echo "[ssl] Certificates updated"
fi

# Push new certs into Docker volume
docker run --rm \
    -v "$ROOT_DIR/data/ssl:/src:ro" \
    -v "email_ssl_certs:/dst" \
    alpine sh -c "cp /src/fullchain.pem /dst/ && cp /src/privkey.pem /dst/"

# Restart all services that use SSL
docker compose -f "$ROOT_DIR/docker-compose.yml" restart nginx postfix dovecot

echo "[ssl] Done. Services reloaded."
