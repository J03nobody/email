#!/bin/bash
set -e

# Substitute env vars into template configs
mkdir -p /etc/postfix
for tmpl in /etc/postfix/templates/*.cf.template; do
    dest="/etc/postfix/$(basename "${tmpl%.template}")"
    envsubst '${MAIL_HOSTNAME} ${MAIL_DOMAIN}' < "$tmpl" > "$dest"
done

# Copy non-template files
for f in /etc/postfix/templates/*.cf; do
    [ -f "$f" ] && cp "$f" "/etc/postfix/$(basename "$f")"
done

# Copy map files
for f in /etc/postfix/templates/virtual_*; do
    [ -f "$f" ] && cp "$f" "/etc/postfix/$(basename "$f")"
done

# Build postfix db maps
postmap /etc/postfix/virtual_mailbox || true
postmap /etc/postfix/virtual_alias   || true

# Fix permissions for Dovecot socket
mkdir -p /var/spool/postfix/private

# Ensure postfix dirs are correct
newaliases || true

echo "[postfix] Starting..."
exec postfix start-fg
