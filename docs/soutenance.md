# Script de soutenance (30 min)

> ⚠️ **Règle n°1 : tu dois pouvoir expliquer chaque ligne de chaque fichier.** Le jury te demandera « pourquoi cette ligne ? » sur un fichier au hasard. Le § 4 (« fichier par fichier ») est ton antisèche : relis-le ce soir, à voix haute, jusqu'à pouvoir le dire sans lire.

## 0. La veille / 30 min avant (checklist)

```bash
cd ~/todo-kit
git config --global user.name "Ton Nom" && git config --global user.email "toi@exemple.fr"  # 1 fois
cp .env.example .env && ./scripts/init-secrets.sh
./scripts/build.sh               # 1er build : 2-5 min (téléchargements). Les suivants : quelques secondes
./scripts/deploy.sh
# créer 3-4 tâches dans http://localhost:8080
./scripts/scan.sh                # ~3-5 min la 1re fois (base trivy) : chiffres DU JOUR pour le rapport
./scripts/backup.sh
```
- [ ] Tout est `(healthy)` dans `./scripts/compose.sh ps`.
- [ ] Le navigateur affiche la page, la version en bas.
- [ ] Les chiffres de `reports/<release>/trivy-*.txt` correspondent à `docs/security-report.md` (sinon, dire « une CVE est sortie depuis », c'est un bon point).
- [ ] Onglets ouverts : VS Code (repo), terminal Ubuntu en grand (police 18+), navigateur sur `localhost:8080`, `docs/architecture.md` en aperçu Markdown (Mermaid).
- [ ] Plan B : si le Wi-Fi tombe, tout est en cache local (images + registre local). **Ne pas** faire `docker system prune` la veille.

## 1. Déroulé minute par minute

| Min | Action (commande) | Phrase à dire |
|---|---|---|
| 0-2 | Montrer le schéma de `docs/architecture.md` | « Une todo-list volontairement simple : le sujet, c'est la mise en production. 4 conteneurs, 2 réseaux, 1 seul port publié, 1 volume. » |
| 2-3 | Ouvrir `api/Dockerfile` | « Trois stages : `deps` installe les dépendances de prod, `test` lance les tests unitaires, `runtime` ne garde que le code, sans npm. Un test rouge arrête le build. » |
| 3-5 | `./scripts/build.sh` (2e build) et montrer les lignes `CACHED` | « Le cache BuildKit `--mount=type=cache` garde les paquets npm entre deux builds sans les mettre dans l'image. On copie `package.json` avant le code, donc changer le code ne réinstalle pas les dépendances. » |
| 5-7 | `cat releases/*.env` puis `docker images --digests 'localhost:5000/todo-*'` | « Chaque image a un tag `semver-gitsha` pour l'humain et un digest pour la machine. Je déploie le digest : ce qui tourne est exactement ce qui a été testé et scanné. Jamais `latest`. » |
| 7-10 | Ouvrir `compose.yaml` (bloc `x-hardening`, `networks`, `secrets`) | « Le bloc commun applique à tous les services : lecture seule, aucune capability, no-new-privileges, init, rotation des logs. Le réseau `back` est `internal` : la base n'a pas Internet et n'est joignable que par l'API. » |
| 10-11 | `./scripts/deploy.sh` puis `./scripts/compose.sh ps` | « `--wait` attend que tous les healthchecks passent. `depends_on: service_healthy` garantit l'ordre : db et redis, puis api, puis proxy. » |
| 11-13 | Navigateur : ajouter/cocher une tâche. Puis `curl -sI localhost:8080/api/todos \| grep X-Cache` (2 fois) | « Premier appel MISS : lecture en base. Deuxième HIT : servi par Redis. Chaque écriture invalide le cache. » |
| 13-16 | Preuves du durcissement :<br>`./scripts/compose.sh exec api id`<br>`./scripts/compose.sh exec api touch /app/x`<br>`./scripts/compose.sh exec api ps`<br>`./scripts/compose.sh exec db wget -T3 -qO- http://example.com`<br>`docker ps --format '{{.Names}} {{.Ports}}'` | « uid 10001, pas root. Système de fichiers en lecture seule. PID 1 = docker-init (tini), Node est son fils. La DB ne résout même pas un nom externe. La stack ne publie qu'un port, 8080 (le 5000 est le registre local, lié à 127.0.0.1 uniquement). » |
| 16-19 | `cat reports/*/trivy-todo-db_*.txt \| head -30` + ouvrir `docs/security-report.md` § 1-2 | « Le premier scan donnait 1 CRITICAL et 59 HIGH. J'ai lu d'où ils venaient : gosu, un binaire Go que je n'exécute jamais, et des modules Nginx inutilisés. Je les ai supprimés : 0 CRITICAL, 28 HIGH, tous des paquets Alpine non exploitables ici, je l'explique CVE par CVE. » |
| 19-21 | `./scripts/backup.sh` → supprimer une tâche dans l'UI → `./scripts/restore.sh backups/<dernier>.dump` → recharger | « Dump au format custom, empreinte SHA-256, vérifié avec `pg_restore --list`. La restauration coupe l'API, restaure en une transaction, vide le cache et relance l'API. Une sauvegarde jamais restaurée n'est pas une sauvegarde. » |
| 21-24 | `./scripts/incident-demo.sh break` → `diagnose` → `fix` | « Panne de DB : l'utilisateur voit un 500 générique. Diagnostic : `ps` montre db Exited, `/readyz` dit `db: ko ENOTFOUND`, les logs JSON confirment. Correction : relance de db, l'API se reconnecte seule, aucune donnée perdue. Prévention dans le runbook. » |
| 24-27 | `sed -i 's#<h1>Todo</h1>#<h1>Todo v1.3</h1>#' proxy/html/index.html && echo 1.3.0 > VERSION && git commit -qam "feat: titre v1.3" && ./scripts/build.sh && ./scripts/deploy.sh` → recharger le navigateur → `ls releases/` → `./scripts/deploy.sh <release 1.2.0>` → recharger | « Nouvelle version : build, nouveaux digests, déploiement. Elle ne convient pas : rollback en une commande vers les digests exacts de la 1.2.0. Les tâches sont toujours là : elles sont dans le volume, pas dans le conteneur. » |
| 27-30 | Ouvrir `docs/lifecycle.md` § 3 (expand/contract) puis conclure | « Limites assumées : Compose sur un seul hôte, pas de zéro-downtime, secrets non chiffrés au repos, 28 CVE Alpine en attente d'image amont. Suite logique : CI avec scan bloquant, Kubernetes pour les répliques et le rolling update, un coffre à secrets. » |

## 2. Questions pièges (réponses courtes)

**Pourquoi pas `latest` ?** Ce n'est pas « la dernière version », c'est le tag par défaut, et il bouge. Deux `docker pull` à une heure d'écart peuvent donner deux images différentes, on ne sait pas ce qui tourne et on ne peut pas revenir en arrière. Ici : bases pinnées (`node:24.23.0-alpine3.25`) et déploiement par digest.

**Tag ou digest ?** Le tag est une étiquette mobile, on peut la re-pousser sur un autre contenu. Le digest est le SHA-256 du manifeste : immuable, il change si un seul octet change. Le tag sert à l'humain, le digest à la machine. Je déploie `tag@digest` : lisible **et** vérifié.

**PID 1 / `init: true` ?** Le PID 1 d'un conteneur reçoit les signaux, mais le noyau ne lui applique pas les handlers par défaut : sans handler, un SIGTERM peut être ignoré, et `docker stop` attend 10 s puis envoie SIGKILL (arrêt brutal). Le PID 1 doit aussi récolter les processus zombies. `init: true` place **tini** en PID 1 : il relaie les signaux et récolte les zombies. En plus, l'API gère SIGTERM pour fermer proprement HTTP, PostgreSQL et Redis.

**`read_only: true`, ça ne casse rien ?** Si, si on ne prévoit pas où l'app écrit. J'ai mis des `tmpfs` (RAM) pour `/tmp`, le socket Postgres et le pid Nginx, et les données sont sur un volume. Bénéfice : un attaquant ne peut ni déposer un binaire, ni modifier le code.

**`deploy.resources.limits` ou `mem_limit` ?** Même effet (cgroups). `mem_limit` est l'ancienne syntaxe du format Compose v2. `deploy.resources` est la syntaxe de la Compose Specification, appliquée par `docker compose` (vérifié : `docker inspect` montre `Memory=268435456` pour l'API) et compatible Swarm. J'ajoute `pids` pour bloquer une fork bomb.

**Limites des secrets Compose ?** Hors Swarm, c'est un bind mount en lecture seule d'un fichier de l'hôte : pas de chiffrement au repos, pas de rotation, `uid`/`mode` ignorés (d'où le 644 + dossier 700), et quiconque accède au démon Docker peut les lire. Gain réel : absents de git, des variables d'environnement et de `docker inspect`. En production : Swarm/K8s secrets ou Vault.

**Pourquoi le secret n'est pas une variable d'environnement ?** Les variables d'environnement se voient dans `docker inspect`, partent dans les logs de crash et sont héritées par tous les processus fils. Un fichier se lit au démarrage et reste dans `/run/secrets` (tmpfs).

**Secret de build : pourquoi pas un `ARG` ?** Un `ARG` reste dans l'historique de l'image (`docker history`). `--mount=type=secret` n'est monté que pendant le `RUN` et n'entre dans aucune couche.

**Pourquoi le healthcheck de l'API ne teste pas la base ?** Vivacité ≠ disponibilité. Si la DB tombe et que l'API passe unhealthy, on redémarre l'API pour un problème qui n'est pas le sien. `/healthz` (vivacité) sert au healthcheck, `/readyz` (dépendances) sert au diagnostic. C'est la distinction liveness/readiness de Kubernetes.

**`depends_on: service_healthy` suffit ?** Il règle l'ordre de **démarrage**, pas les pannes qui arrivent ensuite. C'est pour ça que l'API a aussi un pool qui se reconnecte, et que Redis est optionnel (mode dégradé).

**Pourquoi Redis sans volume ?** C'est un cache : on le perd, on refait une requête SQL. Le persister ajouterait un volume à sauvegarder, sans aucune valeur.

**Volume nommé ou bind mount ?** Le volume nommé est géré par Docker : même chemin partout, bons droits, indépendant de l'arborescence de l'hôte. Le bind mount dépend de l'hôte : je le réserve au dev (`compose.dev.yaml`, code monté pour le hot reload).

**Pourquoi Alpine ?** Images petites, peu de paquets, donc moins de CVE. Revers : musl au lieu de glibc (rares incompatibilités de modules natifs, aucun ici). Alternative plus stricte : distroless, mais sans shell pour le diagnostic.

**Il reste 28 HIGH, c'est grave ?** Ce sont des paquets Alpine (openssl QUIC, busybox httpd, libxml2) dont le code vulnérable n'est pas utilisé ici, sur des services non exposés, non-root, sans capabilities. Je ne fais pas `apk upgrade` au build parce que ça rend l'image non reproductible : je monte le tag de base quand l'image officielle corrigée sort.

**Le multi-stage, ça sert à quoi concrètement ?** L'image finale n'a ni npm, ni les dépendances de dev, ni les tests : trivy y trouve **0** HIGH/CRITICAL. Les outils de build restent dans les stages intermédiaires.

**Que se passe-t-il au redémarrage de la machine ?** `restart: unless-stopped` relance tout au démarrage du démon Docker, sauf ce qui a été arrêté à la main.

**Différence Compose / Kubernetes ?** Compose : un seul hôte, pas de répliques réparties, pas de rolling update, pas d'auto-réparation au-delà du `restart`. Kubernetes : plusieurs nœuds, réplicas, rolling update et rollback natifs, probes liveness/readiness, Secrets, NetworkPolicies. Pour 4 conteneurs sur une machine, Compose est le bon outil.

## 3. Ce qui a été testé (et ce qui ne l'a pas été)

Testé le 07/12/2026 sur Docker 29.9 / Compose v5.7 (Linux) :
- build multi-stage + tests unitaires dans le build (3/3) ; 2e build entièrement en cache ;
- push en registre local, digests identiques entre `docker images --digests` et le registre ;
- `deploy.sh` : 4 services `healthy`, CRUD, cache HIT/MISS, gzip, en-têtes de sécurité ;
- non-root (101, 10001, 70, 999), lecture seule, `cap_drop ALL`, tini en PID 1, pas d'Internet sur `back`, un seul port publié, aucun mot de passe dans `docker inspect` ;
- backup, restore, refus d'un dump corrompu (SHA-256), données conservées après `down`/`up` ;
- incident DB down → 500 / `readyz` 503 → fix → 201 ;
- montée 1.0.0 → 1.1.0 puis rollback 1.0.0 sans perte ; 1.2.0 déployée par-dessus avec les données conservées ;
- trivy + syft sur les 4 images ; mode dev (`compose.dev.yaml`).

**Non testé ici** : Windows/WSL2 (ta machine : fais la checklist du § 0 ce soir, pas demain matin), et `apk upgrade` (dépôts Alpine inaccessibles depuis l'environnement de test).

## 4. Fichier par fichier (antisèche)

| Fichier | Ce qu'il fait | Le point à savoir défendre |
|---|---|---|
| `api/src/app.js` | Routes REST, cache-aside, `/healthz`, `/readyz`, gestion d'erreurs | dépendances injectées (testable sans Docker), erreurs génériques côté client |
| `api/src/server.js` | Connexions pg/redis, démarrage, arrêt sur SIGTERM | arrêt propre + `init: true` |
| `api/src/config.js` | Configuration par variables d'env, secrets lus via `*_FILE` | pourquoi des fichiers plutôt que des variables |
| `api/src/healthcheck.js` | Sonde HTTP en Node | pas besoin d'ajouter curl dans l'image |
| `api/Dockerfile` | deps → test → runtime, npm supprimé, uid 10001, labels OCI | ordre des COPY = cache ; secret BuildKit `build_ca` |
| `api/.dockerignore` | Exclut node_modules, .git, .env | contexte petit, pas de fuite de secrets dans l'image |
| `proxy/nginx.conf` | Front statique + `/api` → api:3000, en-têtes, `limit_req`, temporaires dans /tmp | `resolver 127.0.0.11` : suit l'IP de l'API si elle est recréée |
| `proxy/Dockerfile` | Stage gzip, suppression des modules inutiles et de l'entrypoint, user nginx | 40 paquets en moins, compatible read_only |
| `db/Dockerfile` | Postgres pinné + schéma + suppression de gosu, user postgres | les scripts initdb ne tournent qu'avec un volume vide |
| `db/init/01-schema.sql` | Table `todos` | `IF NOT EXISTS` ; migrations = expand/contract |
| `redis/Dockerfile` + `entrypoint.sh` + `healthcheck.sh` | Redis en cache pur, mot de passe passé par stdin | invisible dans `ps` ; `REDISCLI_AUTH` pour la sonde |
| `compose.yaml` | Stack complète durcie | chaque ligne de `x-hardening`, `internal: true`, `service_healthy`, `${VAR:?}` qui interdit de lancer sans release |
| `compose.dev.yaml` + `dev.env` | Build local, bind mount, hot reload | pourquoi pas `compose.override.yaml` (chargé automatiquement) |
| `.env.example` | Config non sensible | aucun mot de passe |
| `.gitignore` / `.gitattributes` | secrets, .env, backups hors git / fins de ligne LF | un `.sh` en CRLF ne s'exécute pas sous Linux |
| `scripts/lib.sh` | Variables communes, `set -euo pipefail` | le script s'arrête à la première erreur |
| `scripts/init-secrets.sh` | Mots de passe aléatoires, chmod 700/644 | pourquoi 644 (non-root + Compose hors Swarm) |
| `scripts/registry.sh` | Registre OCI local sur 127.0.0.1:5000 | sans registre, pas de vrai digest à déployer |
| `scripts/build.sh` | Tests, build, tag semver-sha, push, digests → `releases/` | traçabilité commit → image → déploiement |
| `scripts/deploy.sh` | `compose up --wait` avec une release ; sert aussi au rollback | rollback = redéployer d'anciens digests |
| `scripts/compose.sh` | Raccourci compose + release active | |
| `scripts/backup.sh` / `restore.sh` | pg_dump custom + SHA-256 + rotation / restore transactionnel | écriture atomique (`.part` puis `mv`), `--single-transaction` |
| `scripts/incident-demo.sh` | Panne DB reproductible | |
| `scripts/scan.sh` | trivy + syft en conteneur | rien à installer, versions pinnées |
| `releases/*.env` | Une release = 4 références `tag@digest` | se versionne dans git |
