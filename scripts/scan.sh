#!/usr/bin/env bash
# Sécurité de la supply chain : scan de vulnérabilités (trivy) + SBOM (syft)
# pour chaque image de la release. Aucun outil à installer : tout tourne en conteneur.
# Usage : ./scripts/scan.sh [release]   (défaut : release déployée)
source "$(dirname "$0")/lib.sh"
REL="${1:-$(grep '^RELEASE=' .release.env 2>/dev/null | cut -d= -f2)}"
[[ -f "releases/$REL.env" ]] || die "release introuvable : $REL"
OUT="reports/$REL"; mkdir -p "$OUT"
# Les outils joignent la registry locale via le réseau de l'hôte.
EXTRA=()
if [[ -n "${SCAN_CA_FILE:-}" ]]; then EXTRA=(-v "$SCAN_CA_FILE:/etc/ssl/certs/ca-certificates.crt:ro"); fi

images=$(grep '_IMAGE=' "releases/$REL.env" | cut -d= -f2)
for img in $images; do
  name="$(echo "${img%%@*}" | sed 's#.*/##; s#:#_#')"
  log "trivy $img"
  docker run --rm --network host "${EXTRA[@]}" -v todo_trivy_cache:/root/.cache "$TRIVY_IMAGE" image \
    --quiet --insecure --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed=false \
    --format table "$img" | tee "$OUT/trivy-$name.txt"
  docker run --rm --network host "${EXTRA[@]}" -v todo_trivy_cache:/root/.cache "$TRIVY_IMAGE" image \
    --quiet --insecure --scanners vuln --format json "$img" > "$OUT/trivy-$name.json"
  log "syft (SBOM SPDX + CycloneDX) $img"
  docker run --rm --network host "${EXTRA[@]}" -v "$ROOT/$OUT:/out" "$SYFT_IMAGE" "registry:$img" -q \
    -o "spdx-json=/out/sbom-$name.spdx.json" -o "cyclonedx-json=/out/sbom-$name.cdx.json"
done
log "rapports dans $OUT/"
ls -la "$OUT"
