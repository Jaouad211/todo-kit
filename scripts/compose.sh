#!/usr/bin/env bash
# Raccourci : docker compose avec la release actuellement déployée.
# Ex : ./scripts/compose.sh ps | logs -f api | exec db psql -U todo
source "$(dirname "$0")/lib.sh"
[[ -f .release.env ]] || die "aucune release déployée (./scripts/deploy.sh)"
exec docker compose --env-file .env --env-file .release.env "$@"
