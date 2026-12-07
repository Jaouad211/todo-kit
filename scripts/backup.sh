#!/usr/bin/env bash
# Sauvegarde logique PostgreSQL (pg_dump format custom) + empreinte SHA-256.
# Usage : ./scripts/backup.sh            -> backups/todo-AAAAMMJJ-HHMMSS.dump
# Rétention : garde les $KEEP derniers dumps (défaut 7).
source "$(dirname "$0")/lib.sh"
set -a; source .env; set +a
KEEP="${KEEP:-7}"
mkdir -p backups
file="backups/${POSTGRES_DB}-$(date +%Y%m%d-%H%M%S).dump"

# pg_dump tourne DANS le conteneur db (réseau back internal : la DB n'est pas
# exposée). Sortie en flux sur stdout => rien n'est écrit dans le conteneur (read_only).
./scripts/compose.sh exec -T db pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
  --format=custom --no-owner > "$file.part"
mv "$file.part" "$file"            # écriture atomique : pas de dump tronqué "valide"

[[ -s "$file" ]] || die "dump vide : $file"
sha256sum "$file" > "$file.sha256"
# Vérification : le dump doit être lisible par pg_restore.
./scripts/compose.sh exec -T db pg_restore --list < "$file" > /dev/null || die "dump illisible"
log "OK $file ($(du -h "$file" | cut -f1)) - $(./scripts/compose.sh exec -T db \
  psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -tAc 'SELECT count(*) FROM todos') todos"

# Rotation
ls -1t backups/*.dump 2>/dev/null | tail -n +"$((KEEP + 1))" | while read -r old; do
  rm -f -- "$old" "$old.sha256"; log "rotation : supprimé $old"
done
