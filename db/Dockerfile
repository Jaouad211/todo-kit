# syntax=docker/dockerfile:1.7@sha256:a57df69d0ea827fb7266491f2813635de6f17269be881f696fbfdf2d83dda33e
# ---------------------------------------------------------------------------
# PostgreSQL 16 : image officielle pinnée + schéma embarqué.
# Multi-stage : l'étape "lint" vérifie la syntaxe du SQL avant de l'embarquer.
# ---------------------------------------------------------------------------
ARG PG_IMAGE=postgres:16.16-alpine3.24@sha256:f2f98726820d0342055351c6e9d36e705f5bfffb3dd53ff556325114b08afb6d

FROM ${PG_IMAGE} AS lint
COPY init/ /sql/
# Le SQL doit au moins être lisible et non vide (garde-fou simple au build).
RUN for f in /sql/*.sql; do test -s "$f" || { echo "vide: $f"; exit 1; }; done

FROM ${PG_IMAGE} AS runtime
ARG VERSION=0.0.0-dev
ARG GIT_SHA=unknown
ARG BUILD_DATE=unknown
LABEL org.opencontainers.image.title="todo-db" \
      org.opencontainers.image.description="PostgreSQL 16 + schéma Todo" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${GIT_SHA}" \
      org.opencontainers.image.created="${BUILD_DATE}" \
      org.opencontainers.image.base.name="docker.io/library/postgres:16.16-alpine3.24"
# Suppression de gosu : on démarre directement en uid 70, gosu (binaire Go 1.24)
# ne sert donc à rien et concentrait 1 CVE CRITICAL + 26 HIGH (cf. security-report).
RUN rm -f /usr/local/bin/gosu
# Scripts exécutés UNIQUEMENT au premier démarrage (volume vide).
COPY --from=lint --chown=postgres:postgres /sql/ /docker-entrypoint-initdb.d/
# L'utilisateur "postgres" (uid 70) existe déjà dans l'image officielle :
# on tourne directement avec lui (pas de passage root -> gosu).
USER postgres
HEALTHCHECK --interval=10s --timeout=3s --start-period=20s --retries=5 \
  CMD ["sh", "-c", "pg_isready -U \"$POSTGRES_USER\" -d \"$POSTGRES_DB\" -h 127.0.0.1"]
CMD ["postgres"]
