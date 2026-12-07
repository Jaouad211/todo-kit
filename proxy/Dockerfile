# syntax=docker/dockerfile:1.7@sha256:a57df69d0ea827fb7266491f2813635de6f17269be881f696fbfdf2d83dda33e
# ---------------------------------------------------------------------------
# Proxy Nginx : seul point d'entrée publié + front statique.
#   build   : pré-compression gzip des assets (servis via gzip_static)
#   runtime : nginx non-root, port 8080, compatible read_only
# ---------------------------------------------------------------------------
ARG NGINX_IMAGE=nginx:1.30.8-alpine3.24@sha256:8eb04fe3b385090e9aa02961f77398ad09b6bf33ab07f6669a5bb7acce22c0d3

FROM ${NGINX_IMAGE} AS build
COPY html/ /out/
RUN find /out -type f \( -name '*.html' -o -name '*.js' -o -name '*.css' \) \
      -exec gzip -9 -k {} \;

FROM ${NGINX_IMAGE} AS runtime
ARG VERSION=0.0.0-dev
ARG GIT_SHA=unknown
ARG BUILD_DATE=unknown
LABEL org.opencontainers.image.title="todo-proxy" \
      org.opencontainers.image.description="Reverse proxy Nginx + front statique Todo" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${GIT_SHA}" \
      org.opencontainers.image.created="${BUILD_DATE}" \
      org.opencontainers.image.base.name="docker.io/library/nginx:1.30.8-alpine3.24"
# - Modules dynamiques non utilisés supprimés (xslt, njs, geoip, image-filter, acme) :
#   retire 40 paquets dont libxml2/libxslt/libgd => moins de CVE (cf. security-report).
#   `--no-network` : fonctionne hors ligne, build reproductible.
# - Conf par défaut et scripts d'entrée supprimés (ils écrivent dans /etc,
#   incompatible avec read_only). L'utilisateur "nginx" (uid 101) existe déjà.
RUN apk del --no-network nginx-module-xslt nginx-module-njs nginx-module-geoip \
      nginx-module-image-filter nginx-module-acme \
 && rm -rf /etc/nginx/conf.d /docker-entrypoint.d /docker-entrypoint.sh /usr/share/nginx/html/*
COPY nginx.conf /etc/nginx/nginx.conf
COPY --from=build /out/ /usr/share/nginx/html/
USER nginx
EXPOSE 8080
HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
  CMD ["wget", "-q", "-O", "/dev/null", "http://127.0.0.1:8080/nginx-health"]
ENTRYPOINT ["nginx"]
CMD ["-g", "daemon off;"]
