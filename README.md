# Todo — Dockerisation et productivisation

Une todo-list web (Nginx + API Node.js + PostgreSQL + Redis) conteneurisée **comme en production** : images multi-stage non-root, réseaux segmentés, secrets, durcissement runtime, scan de vulnérabilités et SBOM, sauvegarde/restauration testées, déploiement par digest et rollback.

```
navigateur ──:8080──▶ proxy (Nginx) ──▶ api (Node 24) ──▶ db (PostgreSQL 16)
                     réseau front        front + back  └─▶ redis (cache)
                                                           réseau back (internal)
```
Détail et schéma Mermaid : [docs/architecture.md](docs/architecture.md)

## Arborescence

```
api/            API Express : code, tests, Dockerfile (deps → test → runtime)
proxy/          Nginx : conf, front statique, Dockerfile (build gzip → runtime)
db/             PostgreSQL : schéma SQL, Dockerfile
redis/          Redis cache : entrypoint qui lit le secret, Dockerfile
compose.yaml    stack "production-like" (images par digest)
compose.dev.yaml  surcharge dev (build local, bind mount, hot reload)
scripts/        build, deploy, backup, restore, scan, incident-demo, init-secrets
releases/       une release = 1 fichier <semver>-<gitsha>.env avec les digests
docs/           architecture, security-report, runbook, lifecycle, soutenance
```

## Prérequis

| Outil | Version testée | Remarque |
|---|---|---|
| Docker Engine / Docker Desktop | 29.x | BuildKit activé par défaut |
| Docker Compose | v2.20+ (testé en v5.7) | pour `up --wait` et plusieurs `--env-file` |
| Git, bash, curl | — | sous Windows : **dans WSL2** |
| trivy, syft | 0.77.0 / v1.57.2 | **rien à installer** : lancés en conteneur par `scripts/scan.sh` |

### Installation sous Windows (à faire une fois, ~30 min avec les téléchargements)

1. **WSL2 + Ubuntu** — PowerShell **en administrateur** :
   ```powershell
   wsl --install -d Ubuntu-24.04
   ```
   Redémarrer le PC, puis ouvrir « Ubuntu » dans le menu Démarrer et créer l'utilisateur Linux.
2. **Docker Desktop** — PowerShell :
   ```powershell
   winget install -e --id Docker.DockerDesktop
   ```
   Lancer Docker Desktop, puis **Settings → Resources → WSL integration → activer Ubuntu-24.04 → Apply & restart**.
3. **Outils dans Ubuntu** (terminal Ubuntu) :
   ```bash
   sudo apt update && sudo apt install -y git curl unzip
   docker version && docker compose version     # les deux doivent répondre sans erreur
   docker run --rm hello-world
   ```
4. **Récupérer le projet DANS le système de fichiers Linux** (pas sur `C:` : les droits `chmod` des secrets n'y fonctionnent pas et c'est beaucoup plus lent) :
   ```bash
   cp /mnt/c/Users/<VOTRE_NOM>/Downloads/todo-kit.zip ~ && cd ~ && unzip todo-kit.zip && cd todo-kit
   chmod +x scripts/*.sh
   ```

Toutes les commandes ci-dessous se tapent **dans le terminal Ubuntu (WSL2)**, pas dans PowerShell.

Sous macOS/Linux : Docker Desktop ou Docker Engine + plugin compose suffisent. Sous macOS, si le port 5000 est pris par AirPlay : `REGISTRY=localhost:5001` et adapter `scripts/registry.sh`.

## Démarrage en 3 commandes

```bash
cp .env.example .env && ./scripts/init-secrets.sh   # config + mots de passe aléatoires (gitignorés)
./scripts/build.sh                                   # tests + build + push en registre local + digests
./scripts/deploy.sh                                  # déploie la release par digest, attend les healthchecks
```
Ouvrir **http://localhost:8080**. La version servie s'affiche en bas de page.

> Derrière un proxy d'école/entreprise qui intercepte le TLS : `BUILD_CA_FILE=/chemin/ca.crt ./scripts/build.sh` (le certificat passe en **secret BuildKit**, il n'entre dans aucune couche).

## Administration

| Besoin | Commande |
|---|---|
| État des services | `./scripts/compose.sh ps` |
| Logs en direct | `./scripts/compose.sh logs -f api` |
| Shell SQL | `./scripts/compose.sh exec db psql -U todo -d todo` |
| Sauvegarde | `./scripts/backup.sh` |
| Restauration | `./scripts/restore.sh backups/todo-AAAAMMJJ-HHMMSS.dump` |
| Scan vulnérabilités + SBOM | `./scripts/scan.sh` → `reports/<release>/` |
| Nouvelle version | `echo 1.3.0 > VERSION && git commit -am "..." && ./scripts/build.sh && ./scripts/deploy.sh` |
| Rollback | `./scripts/deploy.sh <ancienne-release>` (voir `ls releases/`) |
| Simuler un incident | `./scripts/incident-demo.sh break` / `diagnose` / `fix` |
| Arrêter (données conservées) | `./scripts/compose.sh down` |
| Tout effacer, **données comprises** | `./scripts/compose.sh down -v` ⚠️ |
| Mode développement | `docker compose --env-file .env --env-file dev.env -f compose.yaml -f compose.dev.yaml up -d --build` |

## Documentation

- [docs/architecture.md](docs/architecture.md) : composants, flux, réseaux, volumes (Mermaid)
- [docs/security-report.md](docs/security-report.md) : résultats trivy avant/après, risques résiduels, limites des secrets
- [docs/runbook.md](docs/runbook.md) : supervision, logs, diagnostic, **incident DB down → API 500**
- [docs/lifecycle.md](docs/lifecycle.md) : tags + digest, rebuild, rollback, mises à jour, SBOM
- [docs/soutenance.md](docs/soutenance.md) : script minute par minute + questions pièges

## Règles du projet

- **Jamais `latest`** : bases pinnées par version, déploiement par `tag@sha256:digest`.
- **Aucun secret dans git** : seulement `.env.example` ; `secrets/`, `.env`, `backups/` sont gitignorés.
- Tout ce qui est décrit ici a été **exécuté et vérifié** (voir l'état des tests dans `docs/soutenance.md`).
