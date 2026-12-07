#!/usr/bin/env bash
# Restauration d'un dump : vérifie l'empreinte, coupe l'API (pas d'écritures
# pendant la restauration), restaure, relance l'API.
# Usage : ./scripts/restore.sh backups/todo-AAAAMMJJ-HHMMSS.dump
source "$(dirname "$0")/lib.sh"
set -a; source .env; set +a
file="${1:-}"
[[ -f "$file" ]] || die "usage : $0 backups/<fichier>.dump"
if [[ -f "$file.sha256" ]]; then sha256sum -c --quiet "$file.sha256" || die "empreinte invalide : fichier corrompu"
else log "⚠️  pas de .sha256, intégrité non vérifiée"; fi

log "arrêt de l'API (le proxy renverra 502 pendant la restauration)"
./scripts/compose.sh stop api
trap './scripts/compose.sh start api >/dev/null' EXIT

# --clean --if-exists : remplace les objets existants. --single-transaction :
# tout ou rien, la base n'est jamais laissée à moitié restaurée.
./scripts/compose.sh exec -T db pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
  --clean --if-exists --no-owner --single-transaction < "$file"

./scripts/compose.sh up -d --wait api   # attend le healthcheck avant de rendre la main
trap - EXIT
# Le cache peut contenir l'ancienne liste : on le vide.
./scripts/compose.sh exec -T redis sh -c 'REDISCLI_AUTH=$(cat /run/secrets/redis_password) redis-cli FLUSHALL' >/dev/null
log "restauré depuis $file - $(./scripts/compose.sh exec -T db \
  psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -tAc 'SELECT count(*) FROM todos') todos"
