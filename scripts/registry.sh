#!/usr/bin/env bash
# Registry OCI locale (localhost:5000) : permet d'avoir de VRAIS digests
# de registre et de déployer par digest, comme en production.
source "$(dirname "$0")/lib.sh"
if docker ps --format '{{.Names}}' | grep -qx todo-registry; then
  log "registry déjà démarrée sur $REGISTRY"; exit 0
fi
docker rm -f todo-registry >/dev/null 2>&1 || true
docker run -d --name todo-registry --restart unless-stopped \
  -p 127.0.0.1:5000:5000 -v todo_registry:/var/lib/registry "$REGISTRY_IMAGE" >/dev/null
log "registry démarrée sur $REGISTRY"
