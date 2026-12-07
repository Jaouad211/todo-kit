#!/usr/bin/env bash
# Build + tests + tag <semver>-<gitsha7> + push + enregistrement des digests.
# Usage : ./scripts/build.sh            (version lue dans VERSION)
#         VERSION=1.1.0 ./scripts/build.sh
source "$(dirname "$0")/lib.sh"
export DOCKER_BUILDKIT=1

VERSION="${VERSION:-$(cat VERSION)}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "VERSION doit être en semver (x.y.z) : '$VERSION'"
GIT_SHA="$(git rev-parse --short=7 HEAD 2>/dev/null || echo nogit00)"
if [[ -n "$(git status --porcelain 2>/dev/null)" ]]; then
  log "⚠️  arbre git modifié : le tag $GIT_SHA ne reflète pas exactement le code"
fi
TAG="${VERSION}-${GIT_SHA}"
BUILD_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

"$(dirname "$0")/registry.sh"

# CA additionnelle optionnelle (proxy TLS d'entreprise) passée en SECRET BuildKit.
SECRET_ARGS=()
if [[ -n "${BUILD_CA_FILE:-}" ]]; then SECRET_ARGS=(--secret "id=build_ca,src=$BUILD_CA_FILE"); fi
# Options de build additionnelles (ex. réseau avec proxy) : BUILD_OPTS="--network host"
read -r -a EXTRA_OPTS <<< "${BUILD_OPTS:-}"

# 1) Gate qualité : les tests unitaires tournent dans le conteneur (stage "test").
log "tests unitaires (stage test)"
docker build "${SECRET_ARGS[@]}" "${EXTRA_OPTS[@]}" --target test -t "$APP-api:test" api/

mkdir -p releases
RELEASE_FILE="releases/${TAG}.env"
{
  echo "# Release $TAG - générée le $BUILD_DATE par scripts/build.sh"
  echo "RELEASE=$TAG"
} > "$RELEASE_FILE"

for c in "${COMPONENTS[@]}"; do
  ref="$REGISTRY/$APP-$c:$TAG"
  log "build $ref"
  start=$(date +%s)
  docker build "${SECRET_ARGS[@]}" "${EXTRA_OPTS[@]}" --target runtime \
    --build-arg VERSION="$VERSION" --build-arg GIT_SHA="$GIT_SHA" --build-arg BUILD_DATE="$BUILD_DATE" \
    -t "$ref" "$c/"
  log "  -> ${c} construit en $(( $(date +%s) - start ))s"
  docker push -q "$ref" >/dev/null
  # Digest du manifeste dans le registre = identité immuable du contenu.
  digest="$(docker buildx imagetools inspect "$ref" --format '{{json .Manifest.Digest}}' | tr -d '"')"
  [[ "$digest" == sha256:* ]] || die "digest introuvable pour $ref"
  var="$(echo "$c" | tr '[:lower:]' '[:upper:]')_IMAGE"
  echo "${var}=$REGISTRY/$APP-$c:$TAG@$digest" >> "$RELEASE_FILE"
done

log "release écrite : $RELEASE_FILE"
cat "$RELEASE_FILE"
echo
docker images --digests --format 'table {{.Repository}}\t{{.Tag}}\t{{.Digest}}' \
  | grep -E "^REPOSITORY|$TAG" || true
