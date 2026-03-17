#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────
#  backup.sh — Back up mail data, configs, and DKIM keys
#  Usage: bash scripts/backup.sh [output-dir]
# ─────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"
BACKUP_DIR="${1:-$ROOT_DIR/backups}"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
ARCHIVE="$BACKUP_DIR/mail_backup_${TIMESTAMP}.tar.gz"

mkdir -p "$BACKUP_DIR"

echo "[backup] Creating backup: $ARCHIVE"

tar -czf "$ARCHIVE" \
    -C "$ROOT_DIR" \
    --exclude='backups' \
    --exclude='.git' \
    data/ \
    config/ \
    .env \
    docker-compose.yml

echo "[backup] Done. Size: $(du -sh "$ARCHIVE" | cut -f1)"
echo ""
echo "To restore:"
echo "  tar -xzf $ARCHIVE -C /path/to/new/server/email/"
