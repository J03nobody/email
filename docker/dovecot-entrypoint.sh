#!/bin/bash
set -e

# Ensure mail directories exist
mkdir -p /var/mail/vhosts
chown vmail:vmail /var/mail/vhosts

# Ensure socket directory is writable
mkdir -p /var/run/dovecot
chown dovecot:dovecot /var/run/dovecot

# Touch users file if not present
touch /etc/dovecot/users

echo "[dovecot] Starting..."
exec dovecot -F
