# syntax=docker/dockerfile:1.7@sha256:a57df69d0ea827fb7266491f2813635de6f17269be881f696fbfdf2d83dda33e
# ---------------------------------------------------------------------------
# API Todo - Node.js 24 LTS - build multi-stage
#   deps    : dépendances de prod (npm ci, cache BuildKit)
#   test    : dépendances complètes + tests unitaires (gate de qualité)
#   runtime : image finale SANS npm/yarn, utilisateur non-root
# ---------------------------------------------------------------------------
# Base pinnée par version ET digest : build reproductible, jamais "latest",
# et aucun appel à Docker Hub si l'image est déjà en local (build hors ligne).
ARG NODE_IMAGE=node:24.23.0-alpine3.25@sha256:c20202e30389495313c0525dea9595a486ff2b09dda6bdf40bf95706e2498a54

FROM ${NODE_IMAGE} AS deps
WORKDIR /app
COPY package.json package-lock.json ./
# Cache BuildKit sur ~/.npm : les tarballs ne sont pas re-téléchargés entre
# deux builds, et ce cache n'entre PAS dans une couche de l'image.
# Secret BuildKit optionnel "build_ca" : CA d'un proxy d'entreprise/école.
# Monté le temps du RUN uniquement => absent de toutes les couches de l'image.
RUN --mount=type=cache,target=/root/.npm \
    --mount=type=secret,id=build_ca,required=false \
    if [ -s /run/secrets/build_ca ]; then export NODE_EXTRA_CA_CERTS=/run/secrets/build_ca; fi; \
    npm ci --omit=dev --no-audit --no-fund

FROM ${NODE_IMAGE} AS test
WORKDIR /app
COPY package.json package-lock.json ./
RUN --mount=type=cache,target=/root/.npm \
    --mount=type=secret,id=build_ca,required=false \
    if [ -s /run/secrets/build_ca ]; then export NODE_EXTRA_CA_CERTS=/run/secrets/build_ca; fi; \
    npm ci --no-audit --no-fund
COPY src ./src
COPY test ./test
RUN npm test

FROM ${NODE_IMAGE} AS runtime
ARG VERSION=0.0.0-dev
ARG GIT_SHA=unknown
ARG BUILD_DATE=unknown
LABEL org.opencontainers.image.title="todo-api" \
      org.opencontainers.image.description="API REST Todo (Express, PostgreSQL, Redis)" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${GIT_SHA}" \
      org.opencontainers.image.created="${BUILD_DATE}" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.base.name="docker.io/library/node:24.23.0-alpine3.25"

# Pas de gestionnaire de paquets en runtime : moins de surface d'attaque et
# moins de CVE (npm embarque ses propres dépendances).
RUN rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx \
           /usr/local/bin/corepack /usr/local/lib/node_modules/corepack /opt/yarn* \
           /usr/local/bin/yarn /usr/local/bin/yarnpkg \
 && addgroup -S -g 10001 app \
 && adduser -S -D -H -u 10001 -G app -s /sbin/nologin app

ENV NODE_ENV=production \
    PORT=3000 \
    APP_VERSION=${VERSION} \
    GIT_SHA=${GIT_SHA}

WORKDIR /app
# Code possédé par root, exécuté par "app" : le process ne peut pas modifier son code.
COPY --from=deps /app/node_modules ./node_modules
COPY package.json ./
COPY src ./src

USER 10001:10001
EXPOSE 3000
HEALTHCHECK --interval=10s --timeout=3s --start-period=10s --retries=3 \
  CMD ["node", "src/healthcheck.js"]
CMD ["node", "src/server.js"]
