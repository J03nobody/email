#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────
#  setup.sh — First-time setup for the self-hosted email stack
# ─────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

cd "$ROOT_DIR"

# ── 1. Load / validate .env ───────────────────────────────────────
if [[ ! -f .env ]]; then
    echo "[setup] .env not found. Copying from .env.example …"
    cp .env.example .env
    echo "[setup] Please edit .env with your domain and settings, then re-run setup.sh"
    exit 1
fi

set -a; source .env; set +a

: "${MAIL_DOMAIN:?MAIL_DOMAIN must be set in .env}"
: "${MAIL_HOSTNAME:?MAIL_HOSTNAME must be set in .env}"

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Setting up mail server for: $MAIL_DOMAIN  ($MAIL_HOSTNAME)"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# ── 2. Create required directories ────────────────────────────────
mkdir -p data/{ssl,dkim,users}
touch data/users/users   # Dovecot passwd-file

# ── 3. Render templates ────────────────────────────────────────────
echo "[setup] Rendering config templates …"
envsubst '${MAIL_HOSTNAME} ${MAIL_DOMAIN}' \
    < config/postfix/main.cf.template \
    > config/postfix/main.cf

envsubst '${MAIL_DOMAIN}' \
    < config/postfix/virtual_mailbox.template \
    > config/postfix/virtual_mailbox

envsubst '${MAIL_DOMAIN}' \
    < config/postfix/virtual_alias.template \
    > config/postfix/virtual_alias

# Nginx server_name
sed "s/MAIL_HOSTNAME_PLACEHOLDER/$MAIL_HOSTNAME/g" \
    config/nginx/conf.d/webmail.conf.bak 2>/dev/null || true
sed -i "s/MAIL_HOSTNAME_PLACEHOLDER/$MAIL_HOSTNAME/g" \
    config/nginx/conf.d/webmail.conf

# ── 4. SSL certificates (Let's Encrypt via certbot) ───────────────
if [[ ! -f data/ssl/fullchain.pem ]]; then
    echo ""
    echo "[setup] SSL certificates not found in data/ssl/"
    echo ""
    echo "  Option A — Let's Encrypt (requires domain to point to this server):"
    echo "    certbot certonly --standalone -d $MAIL_HOSTNAME"
    echo "    cp /etc/letsencrypt/live/$MAIL_HOSTNAME/fullchain.pem data/ssl/"
    echo "    cp /etc/letsencrypt/live/$MAIL_HOSTNAME/privkey.pem   data/ssl/"
    echo ""
    echo "  Option B — Self-signed (for testing only):"
    echo "    openssl req -x509 -newkey rsa:4096 -keyout data/ssl/privkey.pem \\"
    echo "      -out data/ssl/fullchain.pem -sha256 -days 365 -nodes \\"
    echo "      -subj '/CN=$MAIL_HOSTNAME'"
    echo ""
    echo "  After adding certs, re-run setup.sh"
    exit 1
fi

# Copy certs into the named Docker volume
docker run --rm \
    -v "$(pwd)/data/ssl:/src:ro" \
    -v "email_ssl_certs:/dst" \
    alpine sh -c "cp /src/* /dst/"

# ── 5. DKIM key generation ─────────────────────────────────────────
echo "[setup] Checking DKIM keys …"
bash scripts/gen-dkim.sh

# ── 6. Build images ────────────────────────────────────────────────
echo "[setup] Building Docker images …"
docker compose build

# ── 7. Start stack ────────────────────────────────────────────────
echo "[setup] Starting services …"
docker compose up -d

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Stack is up! Next steps:"
echo ""
echo "  1. Add an email user:"
echo "       bash scripts/add-user.sh admin@$MAIL_DOMAIN"
echo ""
echo "  2. Set up DNS records (see README.md):"
echo "       MX  $MAIL_DOMAIN  $MAIL_HOSTNAME  (priority 10)"
echo "       A   $MAIL_HOSTNAME  <your server IP>"
echo "       TXT $MAIL_DOMAIN  \"v=spf1 mx ~all\""
echo "       TXT mail._domainkey.$MAIL_DOMAIN  <DKIM public key>"
echo "       TXT _dmarc.$MAIL_DOMAIN  \"v=DMARC1; p=quarantine; rua=mailto:admin@$MAIL_DOMAIN\""
echo ""
echo "  3. Webmail: https://$MAIL_HOSTNAME"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
