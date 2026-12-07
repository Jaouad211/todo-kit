#!/usr/bin/env bash
# Déploie une release figée (images par digest). Sert aussi au ROLLBACK :
#   ./scripts/deploy.sh                 -> dernière release construite
#   ./scripts/deploy.sh 1.0.0-abc1234   -> release précise (rollback)
# Les données (volume db_data) ne sont jamais touchées.
source "$(dirname "$0")/lib.sh"
if [[ $# -ge 1 ]]; then RELEASE_FILE="releases/$1.env"
else RELEASE_FILE="$(ls -t releases/*.env 2>/dev/null | head -1 || true)"; fi
[[ -f "${RELEASE_FILE:-}" ]] || die "release introuvable. Disponibles : $(ls releases 2>/dev/null | sed 's/.env$//' | xargs)"
[[ -f .env ]] || die ".env absent : cp .env.example .env"
[[ -s secrets/db_password.txt ]] || die "secrets absents : ./scripts/init-secrets.sh"
set -a; source .env; set +a

log "déploiement de $(basename "$RELEASE_FILE" .env)"
cp "$RELEASE_FILE" .release.env   # mémorise la release active (utilisée par compose.sh)
docker compose --env-file .env --env-file .release.env up -d --wait --remove-orphans
docker compose --env-file .env --env-file .release.env ps
log "version servie : $(curl -fsS "http://localhost:${HTTP_PORT:-8080}/api/version" || echo '?')"
