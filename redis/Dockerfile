# syntax=docker/dockerfile:1.7@sha256:a57df69d0ea827fb7266491f2813635de6f17269be881f696fbfdf2d83dda33e
# ---------------------------------------------------------------------------
# Redis 7.4 en CACHE PUR (pas de persistance) : reconstructible depuis la DB.
#   check   : vérifie la syntaxe des scripts shell
#   runtime : image officielle pinnée + entrypoint secret-aware + non-root
# ---------------------------------------------------------------------------
ARG REDIS_IMAGE=redis:7.4.12-alpine3.22@sha256:7f7d30b7fdd09467bac58198a1f166dd69789d348d4fe859cccb20e0cf287fbe

FROM ${REDIS_IMAGE} AS check
COPY entrypoint.sh healthcheck.sh /src/
RUN sh -n /src/entrypoint.sh && sh -n /src/healthcheck.sh

FROM ${REDIS_IMAGE} AS runtime
ARG VERSION=0.0.0-dev
ARG GIT_SHA=unknown
ARG BUILD_DATE=unknown
LABEL org.opencontainers.image.title="todo-redis" \
      org.opencontainers.image.description="Redis 7.4 - cache de l'API Todo" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${GIT_SHA}" \
      org.opencontainers.image.created="${BUILD_DATE}" \
      org.opencontainers.image.base.name="docker.io/library/redis:7.4.12-alpine3.22"
COPY --from=check --chmod=0555 /src/entrypoint.sh /src/healthcheck.sh /usr/local/bin/
USER redis
EXPOSE 6379
HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=5 \
  CMD ["/usr/local/bin/healthcheck.sh"]
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
# Pas de RDB/AOF, mémoire bornée, éviction LRU : comportement de cache.
CMD ["--save", "", "--appendonly", "no", "--maxmemory", "48mb", "--maxmemory-policy", "allkeys-lru"]
