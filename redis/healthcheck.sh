#!/bin/sh
# PING authentifié (REDISCLI_AUTH évite de passer le mot de passe en argument).
REDISCLI_AUTH="$(cat "${REDIS_PASSWORD_FILE:-/run/secrets/redis_password}")" \
  redis-cli -h 127.0.0.1 ping | grep -q PONG
