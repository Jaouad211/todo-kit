# Todo – Dockerisation d'une application

## But
Conteneuriser une application todo-list (front + API + base de données + cache)
et la faire tourner avec Docker Compose de façon sécurisée et reproductible.

## Architecture
```
navigateur ──:8080──▶ proxy (Nginx) ──▶ api (Node.js) ──▶ db (PostgreSQL)
                                                    └──▶ redis (cache)
```
Seul le proxy est exposé. La base et le cache sont sur un réseau interne.

## Comment on a fait
- Un Dockerfile multi-stage par service, avec un utilisateur non-root et un healthcheck.
- Un `compose.yaml` avec deux réseaux (front / back interne), des volumes nommés
  pour les données et des secrets Docker pour les mots de passe.
- Conteneurs durcis : `read_only`, `cap_drop: ALL`, `no-new-privileges`, limites CPU/mémoire.
- Images versionnées (`version-commit`) et déployées par digest, jamais `latest`.
- Scan des vulnérabilités avec trivy, scripts de sauvegarde / restauration de la base.

## Lancer le projet (Linux / WSL2)
```bash
cp .env.example .env && ./scripts/init-secrets.sh
./scripts/build.sh
./scripts/deploy.sh
```
Puis ouvrir http://localhost:8080

## Documentation
Le dossier `docs/` détaille l'architecture, la sécurité, l'exploitation et le cycle de vie.
