#!/usr/bin/env bash
# Scénario d'incident reproductible : "DB down => API 500".
# Usage : ./scripts/incident-demo.sh break | diagnose | fix
source "$(dirname "$0")/lib.sh"
set -a; source .env; set +a
B="http://localhost:${HTTP_PORT:-8080}"
case "${1:-}" in
  break)
    log "panne simulée : arrêt du conteneur db"
    ./scripts/compose.sh stop db
    log "symptôme côté utilisateur :"
    curl -s -o /dev/null -w "POST /api/todos -> HTTP %{http_code}\n" -X POST "$B/api/todos" \
      -H 'content-type: application/json' -d '{"title":"pendant la panne"}'
    ;;
  diagnose)
    log "1. état des services";     ./scripts/compose.sh ps -a
    log "2. readiness de l'API";    ./scripts/compose.sh exec -T api node -e \
      "fetch('http://127.0.0.1:3000/readyz').then(r=>r.text()).then(console.log)"
    log "3. erreurs récentes API";  ./scripts/compose.sh logs --since 2m api | grep -i error | tail -5
    log "4. santé db";              docker inspect --format '{{.State.Status}} health={{if .State.Health}}{{.State.Health.Status}}{{end}}' todo-db-1
    log "5. événements Docker";     docker events --since 5m --until 0s --filter container=todo-db-1 \
      --filter event=stop --filter event=die --filter event=start --filter event=health_status --format '{{.Time}} {{.Action}}' | tail -5
    ;;
  fix)
    log "résolution : redémarrage de db et attente du healthcheck"
    ./scripts/compose.sh up -d --wait db
    curl -s -o /dev/null -w "POST /api/todos -> HTTP %{http_code}\n" -X POST "$B/api/todos" \
      -H 'content-type: application/json' -d '{"title":"après la panne"}'
    ;;
  *) die "usage : $0 break | diagnose | fix" ;;
esac
