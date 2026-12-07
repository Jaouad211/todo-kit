# Runbook d'exploitation

Toutes les commandes se lancent à la racine du projet. `./scripts/compose.sh` = `docker compose` avec la release actuellement déployée.

## 1. État de santé en 30 secondes

```bash
./scripts/compose.sh ps                         # STATUS doit afficher (healthy) partout
curl -s localhost:8080/api/version              # version + git sha servis
./scripts/compose.sh exec -T api node -e "fetch('http://127.0.0.1:3000/readyz').then(r=>r.text()).then(console.log)"
docker stats --no-stream                        # CPU / mémoire vs limites
```

| Sonde | Où | Ce qu'elle vérifie | Si KO |
|---|---|---|---|
| `HEALTHCHECK` proxy | `wget /nginx-health` | Nginx répond | Docker le marque unhealthy |
| `HEALTHCHECK` api | `node src/healthcheck.js` → `/healthz` | le process Node répond (**vivacité**, sans dépendre de la DB) | unhealthy |
| `/readyz` api | appel manuel | DB et Redis joignables (**disponibilité**) | 503 + détail `checks` |
| `HEALTHCHECK` db | `pg_isready` | PostgreSQL accepte les connexions | unhealthy, l'API attend au démarrage |
| `HEALTHCHECK` redis | `redis-cli ping` authentifié | Redis répond | unhealthy |

> Pourquoi le healthcheck de l'API ne teste pas la DB : si la DB tombe, Docker marquerait l'API unhealthy pour un problème qui n'est pas le sien. Vivacité ≠ disponibilité.

## 2. Logs

Tous les services écrivent sur stdout/stderr (driver `json-file`, rotation **10 Mo × 3 fichiers** par conteneur). L'API et Nginx écrivent en **JSON** : on peut filtrer avec `grep` ou `jq`.

```bash
./scripts/compose.sh logs -f --tail 50              # tout, en direct
./scripts/compose.sh logs --since 10m api           # API, 10 dernières minutes
./scripts/compose.sh logs api | grep '"level":"error"'
./scripts/compose.sh logs proxy | grep '"status":5'  # réponses 5xx vues par Nginx
docker events --since 30m --filter type=container --filter event=die --filter event=health_status
```

## 3. Commandes de diagnostic

| Question | Commande |
|---|---|
| Quel conteneur ne va pas ? | `./scripts/compose.sh ps -a` |
| Pourquoi est-il unhealthy ? | `docker inspect todo-db-1 --format '{{json .State.Health}}'` |
| A-t-il été tué (OOM) ? | `docker inspect todo-api-1 --format '{{.State.OOMKilled}} {{.State.ExitCode}}'` |
| Combien de redémarrages ? | `docker inspect todo-api-1 --format '{{.RestartCount}}'` |
| Résolution DNS interne | `./scripts/compose.sh exec api node -e "require('dns').lookup('db',console.log)"` |
| Ressources | `docker stats --no-stream` |
| Requête SQL | `./scripts/compose.sh exec db psql -U todo -d todo -c 'select count(*) from todos'` |
| Contenu du cache | `./scripts/compose.sh exec redis sh -c 'REDISCLI_AUTH=$(cat /run/secrets/redis_password) redis-cli keys "*"'` |
| Quelle image tourne exactement ? | `docker inspect todo-api-1 --format '{{.Config.Image}}'` (tag + digest) |

## 4. Incident documenté : « la base est tombée → l'API renvoie 500 »

Reproductible avec `./scripts/incident-demo.sh break | diagnose | fix`.

### Symptômes
- L'utilisateur voit « Échec de l'ajout (HTTP 500) » dans l'interface.
- `POST /api/todos` → **HTTP 500** `{"error":"Erreur interne"}` (message générique, sans détail technique).
- `GET /api/todos` peut encore répondre **jusqu'à 30 s** grâce au cache Redis, puis passe en 500. Le cache **masque** brièvement la panne en lecture : c'est à savoir pendant un diagnostic.

### Diagnostic (ordre à suivre)
1. `./scripts/compose.sh ps -a` → `db` est `Exited` (ou `unhealthy`), les autres sont `healthy`.
2. `/readyz` → `{"status":"not-ready","checks":{"db":"ko: ENOTFOUND","cache":"ok"}}` : la panne est isolée à la DB.
3. `./scripts/compose.sh logs --since 5m api | grep error` →
   `{"level":"error","msg":"unhandled","code":"ENOTFOUND","error":"getaddrinfo ENOTFOUND db"}`
   (`ENOTFOUND` = le conteneur n'existe plus sur le réseau ; `ECONNREFUSED` = il existe mais Postgres n'écoute pas.)
4. `docker events --filter container=todo-db-1` → horodatage `stop`/`die` : arrêt manuel, crash ou OOM ?
5. `docker inspect todo-db-1 --format '{{.State.OOMKilled}} {{.State.ExitCode}}'` → distingue OOM (137 + OOMKilled=true) d'un arrêt propre (0).
6. `./scripts/compose.sh logs --tail 50 db` → cause côté Postgres (disque plein, corruption, mot de passe…).

### Résolution
```bash
./scripts/compose.sh up -d --wait db     # relance et attend le healthcheck
curl -s -o /dev/null -w "%{http_code}\n" -X POST localhost:8080/api/todos \
  -H 'content-type: application/json' -d '{"title":"test"}'   # attendu : 201
```
L'API se reconnecte seule (pool `pg`) : **pas besoin de la redémarrer**. Les données sont intactes (volume `db_data`).

### Prévention
- `restart: unless-stopped` : un crash de Postgres est relancé automatiquement (un `docker stop` manuel, non).
- Healthcheck `pg_isready` + `depends_on: service_healthy` : l'API ne démarre pas avant la DB.
- `stop_grace_period: 30s` : Postgres a le temps d'un arrêt propre (pas de recovery au redémarrage).
- Limite mémoire 512 Mo + `shm_size` : un OOM est visible (`OOMKilled`) au lieu de geler l'hôte.
- Sauvegarde quotidienne (`scripts/backup.sh` en cron) : si le volume est perdu, on restaure.
- À ajouter en production : alerte sur `/readyz` ≠ 200 et sur le taux de 5xx du proxy (Prometheus + Alertmanager, ou Uptime Kuma).

## 5. Autres incidents courants

| Symptôme | Cause probable | Action |
|---|---|---|
| 502 Bad Gateway sur `/api/*` | API arrêtée ou en redémarrage | `ps`, `logs api`, attendre le healthcheck |
| API unhealthy en boucle, `RestartCount` qui monte | secret illisible, mauvais mot de passe | `logs api` ; vérifier `secrets/*.txt` (`ls -l`, 644) |
| `X-Cache` toujours `MISS` | Redis KO (mode dégradé, l'app fonctionne) | `/readyz` → `cache: ko` ; `logs redis` |
| `OOMKilled=true` | limite mémoire atteinte | analyser, augmenter la limite dans `compose.yaml`, redéployer |
| Disque plein | logs ou dumps | la rotation des logs est active ; `backup.sh` garde 7 dumps ; `docker system df` |

## 6. Sauvegarde / restauration

```bash
./scripts/backup.sh                              # backups/todo-AAAAMMJJ-HHMMSS.dump + .sha256
./scripts/restore.sh backups/todo-....dump       # vérifie le SHA-256, coupe l'API, restaure, relance
```
Planification (hôte Linux/WSL) : `0 2 * * * cd /chemin/todo-kit && ./scripts/backup.sh >> backups/cron.log 2>&1`

À dire : *une sauvegarde qu'on n'a jamais restaurée n'est pas une sauvegarde*. Le restore a été testé (suppression d'une tâche, restauration, tâche revenue) ; un fichier corrompu est refusé grâce à l'empreinte SHA-256.
