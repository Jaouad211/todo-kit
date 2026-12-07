# Rapport de sécurité

Scans réalisés le **07/12/2026** avec **trivy 0.77.0** (vulnérabilités HIGH/CRITICAL) et **syft v1.57.2** (SBOM SPDX), via `./scripts/scan.sh`. Rapports bruts : `reports/<release>/`.

> ⚠️ Les chiffres ci-dessous datent du jour du scan. Une nouvelle CVE peut sortir demain : **relancer `./scripts/scan.sh` juste avant la soutenance** et lire les chiffres du jour.

## 1. Résultats : avant / après durcissement

| Image | Release 1.1.0 (avant) | Release 1.2.0 (après) | Action menée |
|---|---|---|---|
| todo-api | **0** HIGH/CRITICAL | **0** | npm, npx, corepack et yarn supprimés de l'image finale |
| todo-db | **1 CRITICAL + 39 HIGH** | **0 CRITICAL + 14 HIGH** | `gosu` supprimé (binaire Go 1.24 jamais exécuté : on démarre directement en uid 70) |
| todo-proxy | **13 HIGH** | **7 HIGH** | 5 modules Nginx inutilisés supprimés (xslt, njs, geoip, image-filter, acme), ce qui retire 40 paquets dont libxml2, libxslt et libgd |
| todo-redis | 7 HIGH (image officielle) | 7 HIGH | aucune action possible sans mettre à jour les paquets Alpine (voir § 3) |

**Bilan : 60 HIGH/CRITICAL → 28 HIGH, 0 CRITICAL.** Toutes les vulnérabilités restantes sont des paquets Alpine **déjà corrigés en amont** (« fixable »), en attente d'une nouvelle version des images officielles.

## 2. Vulnérabilités résiduelles (release 1.2.0)

| CVE | Paquet | Images | Sévérité | Exploitable ici ? | Décision |
|---|---|---|---|---|---|
| CVE-2026-107494, CVE-2026-124709 | openssl (libssl3/libcrypto3) : déni de service **QUIC** | db, proxy, redis | HIGH | **Non** : aucun service n'utilise QUIC/HTTP3 (Nginx écoute en HTTP/1.1 sans `quic`) | Risque accepté, à corriger au prochain rebuild de la base |
| CVE-2026-140044 | busybox : fuite d'infos via le serveur **httpd** de busybox | db, proxy, redis | HIGH | **Non** : `busybox httpd` n'est jamais lancé | Risque accepté |
| CVE-2026-86138…86144, CVE-2026-11979 | libxml2 (7 CVE) | db | HIGH | **Faible** : libxml2 est lié à PostgreSQL pour le type XML ; l'app n'utilise pas XML et toutes les requêtes SQL sont paramétrées | Risque accepté, surveillé |

Mesures qui réduisent l'impact résiduel, quel que soit le CVE :

- db et redis sont sur un réseau `internal` : non joignables depuis l'extérieur ni depuis le proxy ;
- tous les conteneurs tournent **non-root**, `cap_drop: ALL`, `no-new-privileges`, système de fichiers en **lecture seule** ;
- limites mémoire/CPU/PIDs : un déni de service reste confiné au conteneur.

## 3. Ce qui n'a pas été fait, et pourquoi

- **`apk upgrade` dans les Dockerfiles** : il corrigerait les 28 HIGH restants, mais il rend le build **non reproductible** (le résultat dépend du jour du build). Il n'a pas non plus pu être testé, car l'environnement de build n'avait pas accès aux dépôts Alpine. La bonne pratique retenue : attendre la nouvelle image officielle, monter le tag pinné, rebuild, rescan, release (voir `lifecycle.md`).
- **Images distroless** (sans shell) : surface encore plus faible, mais on perd `sh`, `pg_isready`, `wget` pour les healthchecks et le diagnostic. Hors périmètre pour cette version.
- **Scan bloquant en CI** (`--exit-code 1 --severity CRITICAL`) : pas de CI dans ce projet. La commande est prête dans `lifecycle.md`.

## 4. Mesures de sécurité en place

| Mesure | Où | Effet |
|---|---|---|
| Utilisateur non-root (10001, 101, 70, 999) | Dockerfiles + `user:` | une évasion du process n'est pas root |
| `read_only: true` + `tmpfs` | compose | impossible d'écrire un binaire ou de modifier le code |
| `cap_drop: [ALL]` | compose | aucune capability noyau (ni `chown`, ni `net_raw`…) |
| `no-new-privileges:true` | compose | un binaire setuid ne donne pas plus de droits |
| `init: true` (tini) | compose | signaux relayés, pas de processus zombies |
| Réseau `back` internal | compose | DB et cache sans Internet ni exposition |
| Un seul port publié (8080) | compose | surface réseau minimale |
| Secrets en fichiers (`/run/secrets`) | compose | mots de passe absents de `docker inspect`, des variables d'environnement et de git |
| Mot de passe Redis passé par stdin | `redis/entrypoint.sh` | invisible dans `ps` |
| Limites CPU/mémoire/PIDs | compose `deploy.resources` | protège l'hôte (fork bomb, fuite mémoire) |
| En-têtes HTTP (CSP, X-Frame-Options, nosniff), `server_tokens off`, `limit_req` | `nginx.conf` | durcissement web de base |
| Erreurs génériques côté client | `api/src/app.js` | pas de fuite de stack trace |
| Images pinnées par version **et** déployées par digest | Dockerfiles + `releases/` | supply chain traçable, pas de surprise `latest` |
| SBOM SPDX par image | `reports/` | inventaire des composants pour réagir à une future CVE |

## 5. Limites connues des secrets Compose (à dire avant qu'on vous le demande)

- Hors Swarm, un secret Compose est un **simple bind mount** du fichier : pas de chiffrement au repos et pas de rotation automatique.
- Les options `uid`/`gid`/`mode` des secrets sont **ignorées** hors Swarm : le fichier doit être lisible par l'utilisateur du conteneur (d'où le `chmod 644` sur le fichier et le `chmod 700` sur le dossier `secrets/`).
- Toute personne qui a accès au démon Docker (groupe `docker`) peut lire les secrets : l'accès au démon équivaut à root.
- En production : Docker Swarm secrets, Kubernetes Secrets (avec chiffrement etcd), ou un coffre externe (Vault, gestionnaire de secrets du cloud).

## 6. Reproduire

```bash
./scripts/scan.sh                 # release déployée
./scripts/scan.sh 1.2.0-abc1234   # release précise
grep -c "HIGH\|CRITICAL" reports/*/trivy-*.txt
```
