# Cycle de vie : versions, mises à jour, rollback, SBOM

## 1. Stratégie de version

```
localhost:5000/todo-api:1.2.0-c75477e@sha256:15bb2839…
└─ registre ─┘ └─ app-composant ─┘ └semver┘ └gitsha7┘ └── digest (immuable) ──┘
```

| Élément | Source | Rôle |
|---|---|---|
| **semver** `MAJEUR.MINEUR.CORRECTIF` | fichier `VERSION` | lisible par un humain, dit le type de changement |
| **gitsha7** | `git rev-parse --short=7 HEAD` | relie l'image au commit exact (traçabilité) |
| **digest** `sha256:…` | calculé par le registre au `push` | identité **immuable** du contenu : c'est ce qu'on déploie |
| **labels OCI** | `org.opencontainers.image.version/revision/created` | métadonnées lisibles avec `docker inspect` |

- Un **tag** est une étiquette **mobile** : on peut re-pousser `1.2.0-c75477e` avec un autre contenu.
- Un **digest** est une **empreinte** : si le contenu change d'un octet, le digest change.
- **Jamais `latest`** : on ne sait pas ce qu'il contient, il change sans prévenir, et un rollback vers « l'ancien latest » est impossible.

`scripts/build.sh` produit `releases/<semver>-<sha>.env`, qui contient les 4 références `image:tag@digest`. Ce fichier **est** la release : il se versionne dans git et se redéploie à l'identique.

```bash
cat VERSION                               # 1.2.0
./scripts/build.sh                        # tests, build, push, digests -> releases/1.2.0-<sha>.env
docker images --digests 'localhost:5000/todo-*'
docker buildx imagetools inspect localhost:5000/todo-api:1.2.0-<sha>   # digest côté registre
```

## 2. Rebuild et redéploiement sans perte de données

```bash
# 1. modifier le code, puis monter la version
echo 1.3.0 > VERSION && git commit -am "feat: ..."
# 2. construire (tests unitaires inclus : un test rouge arrête le build)
./scripts/build.sh
# 3. sauvegarder avant toute mise en production
./scripts/backup.sh
# 4. déployer : Compose ne recrée que les conteneurs dont l'image a changé
./scripts/deploy.sh
```

Pourquoi aucune donnée n'est perdue :
- les données sont dans le **volume nommé** `db_data`, qui n'appartient à aucun conteneur ;
- `up -d` remplace les conteneurs mais ne supprime jamais les volumes (`down -v` le ferait : **à ne jamais taper**) ;
- `--wait` ne rend la main que quand tout est `healthy`.

Interruption de service : quelques secondes, le temps de recréer l'API (et la DB si son image a changé). Pour du zéro-downtime, il faut plusieurs répliques derrière un load balancer avec un rolling update : c'est ce que fait Kubernetes, pas Compose.

## 3. Rollback

```bash
ls releases/                              # 1.2.0-c75477e.env  1.3.0-9f1e2aa.env
./scripts/deploy.sh 1.2.0-c75477e         # redéploie les digests exacts de 1.2.0
curl -s localhost:8080/api/version        # {"version":"1.2.0",...}
```

Testé : 1.0.0 → 1.1.0 → rollback 1.0.0, les tâches créées avant sont toujours là.

**Limite importante : le schéma de la base.** Un rollback d'image ne fait pas revenir le schéma en arrière. Règle **expand / contract** :
1. release N : on **ajoute** (nouvelle colonne nullable), le code sait lire l'ancien et le nouveau format ;
2. release N+1 : on utilise la nouvelle colonne ;
3. release N+2 seulement : on **supprime** l'ancienne.

Ainsi N+1 peut toujours revenir à N. Sinon : rollback = restauration du backup fait avant le déploiement.

## 4. Mise à jour des dépendances et des vulnérabilités

| Quoi | Comment | Fréquence |
|---|---|---|
| Image de base (`node`, `postgres`, `nginx`, `redis`) | monter le tag **pinné** dans le `ARG` du Dockerfile (ex. `16.16-alpine3.24` → `16.17-alpine3.24`), rebuild, rescan | dès qu'un correctif sort, et au moins une fois par mois |
| Dépendances npm | `cd api && npm outdated && npm update && npm audit` puis commit du `package-lock.json` | mensuel |
| CVE détectée | `./scripts/scan.sh` → si corrigible : bump, rebuild, nouvelle **version CORRECTIF** (1.2.1) | à chaque scan |
| Montée de version majeure (PostgreSQL 16 → 17) | **pas** un simple changement de tag : dump, nouveau volume, restore (`pg_upgrade`) | planifiée |

Exemple réel dans ce projet : la release **1.2.0** est née du scan de la 1.1.0 (suppression de `gosu` et des modules Nginx : 1 CRITICAL + 31 HIGH en moins).

Garde-fou CI (à brancher dans GitHub Actions ou GitLab CI) :
```bash
docker run --rm aquasec/trivy:0.77.0 image --exit-code 1 --severity CRITICAL --ignore-unfixed <image@digest>
```

## 5. SBOM (Software Bill of Materials)

```bash
./scripts/scan.sh   # produit reports/<release>/sbom-<image>.spdx.json (standard SPDX, archivage)
                    #     et reports/<release>/sbom-<image>.cdx.json  (CycloneDX, re-scan)
# Quelles images contiennent openssl ?
grep -l '"name":"libssl3"' reports/*/sbom-*.spdx.json
# Rescanner un SBOM sans retélécharger l'image (le jour d'une nouvelle CVE) :
docker run --rm -v "$PWD/reports:/r" aquasec/trivy:0.77.0 sbom /r/<release>/sbom-todo-proxy_<release>.cdx.json
```

Limite constatée : le re-scan d'un SBOM trouve **moins** de CVE que le scan de l'image (1 HIGH contre 7 sur le proxy), car le SBOM ne contient pas toutes les métadonnées des paquets. Il sert au tri rapide (« suis-je concerné ? »), pas à remplacer le scan de l'image.

À quoi ça sert : le jour où une CVE type « Log4Shell » sort, on sait **en une commande** quelles images et quelles releases sont touchées, sans rien reconstruire.

## 6. Nettoyage

```bash
docker image prune -f                       # couches orphelines
docker builder prune --keep-storage 2GB -f  # cache BuildKit
# On garde les N dernières releases dans le registre pour pouvoir faire un rollback.
```
