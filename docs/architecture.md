# Architecture — Todo (fiche de cadrage P0)

## L'application en 1 phrase
Une todo-list web : on ajoute, coche et supprime des tâches. Volontairement simple : le sujet de la soutenance est la **productivisation Docker**, pas l'app.

## Composants

| Composant | Image | Rôle | Réseau(x) | Données |
|---|---|---|---|---|
| **proxy** | `todo-proxy` (Nginx 1.30.8, Alpine 3.24) | Seul point d'entrée publié (port 8080). Sert le front statique (HTML/JS/CSS), relaie `/api/*` vers l'API. En-têtes de sécurité, limitation de débit, compression gzip. | front | aucune |
| **api** | `todo-api` (Node.js 24 LTS, Express 5) | API REST `/api/todos` (CRUD), `/healthz` (vivacité), `/readyz` (dépendances joignables), `/api/version`. | front + back | aucune (sans état) |
| **db** | `todo-db` (PostgreSQL 16.16) | Stockage durable des tâches. Schéma créé au premier démarrage. | back | volume nommé `db_data` |
| **redis** | `todo-redis` (Redis 7.4.12) | Cache de `GET /api/todos` (TTL 30 s, invalidé à chaque écriture). Pas de persistance. | back | aucune (tmpfs) |

Pas de worker asynchrone : l'app n'a aucun traitement en arrière-plan, en ajouter un pour la forme serait de la complexité non justifiée.

## Schéma

```mermaid
flowchart LR
  user([Navigateur]) -- "HTTP :8080<br/>(seul port publié)" --> proxy

  subgraph front["réseau front (bridge)"]
    proxy["proxy<br/>Nginx non-root :8080<br/>front statique + reverse proxy"]
  end

  subgraph back["réseau back (internal: true, sans Internet)"]
    db[("db<br/>PostgreSQL 16<br/>uid 70")]
    redis[("redis<br/>Redis 7.4 cache<br/>uid 999")]
  end

  proxy -- "/api/* → api:3000" --> api["api<br/>Node 24 / Express<br/>uid 10001"]
  api -- "SQL :5432" --> db
  api -- "cache-aside :6379" --> redis

  db --- vol[(volume nommé<br/>db_data)]
  secrets{{"secrets Compose<br/>/run/secrets/*"}} -.-> api
  secrets -.-> db
  secrets -.-> redis

  classDef net fill:#f8fafc,stroke:#94a3b8;
  class front,back net;
```

L'**api** est le seul service sur les deux réseaux : c'est la seule passerelle entre l'extérieur et les données.

## Flux

1. Le navigateur charge `/` → Nginx sert `index.html`, `app.js`, `style.css` (pré-compressés en gzip au build).
2. `app.js` appelle `GET /api/todos` → Nginx relaie vers `api:3000`.
3. L'API lit Redis (`todos:all`) : **HIT** → réponse immédiate ; **MISS** → requête PostgreSQL puis écriture dans Redis (TTL 30 s). En-tête `X-Cache: HIT|MISS` pour la démo.
4. `POST` / `PATCH` / `DELETE` écrivent dans PostgreSQL puis **invalident** la clé Redis.
5. Si Redis tombe, l'API continue sans cache (mode dégradé). Si PostgreSQL tombe, les écritures renvoient **500** et `/readyz` renvoie **503** (voir runbook).

## Données

| Donnée | Où | Persistance | Sauvegarde |
|---|---|---|---|
| Tâches | PostgreSQL, table `todos` | volume nommé `db_data` (survit à `down`, rebuild, rollback) | `scripts/backup.sh` (pg_dump + SHA-256) |
| Cache | Redis, en mémoire | aucune (volontaire : reconstructible) | aucune |
| Mots de passe | `secrets/*.txt` sur l'hôte (gitignoré) | fichiers locaux | à reconstruire avec `init-secrets.sh` |
| Releases | `releases/<version>-<sha>.env` | fichiers dans le repo | git |

## Choix structurants (1 phrase chacun pour l'oral)

- **Nginx sert aussi le front** : un front statique n'a pas besoin de son propre conteneur, un composant de moins à sécuriser.
- **`back` en `internal: true`** : la base et le cache n'ont aucune route vers Internet et ne sont joignables que par l'API.
- **Redis sans persistance** : c'est un cache, le perdre coûte une requête SQL, pas une donnée.
- **API sans état** : on peut la redémarrer, la remplacer ou la mettre à l'échelle sans rien perdre.
- **Images par digest** : ce qui tourne est exactement ce qui a été construit et scanné.
