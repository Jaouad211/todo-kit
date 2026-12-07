#!/bin/sh
# Lit le mot de passe depuis le secret Compose et passe la config à redis-server
# par stdin : le mot de passe n'apparaît ni dans `ps`, ni dans `docker inspect`.
set -eu
: "${REDIS_PASSWORD_FILE:=/run/secrets/redis_password}"
[ -s "$REDIS_PASSWORD_FILE" ] || { echo "secret absent: $REDIS_PASSWORD_FILE" >&2; exit 1; }
exec redis-server - "$@" <<CONF
requirepass $(cat "$REDIS_PASSWORD_FILE")
CONF
