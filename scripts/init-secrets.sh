#!/usr/bin/env bash
# Génère les secrets locaux (jamais commités : secrets/ est dans .gitignore).
source "$(dirname "$0")/lib.sh"
mkdir -p secrets && chmod 700 secrets
for s in db_password redis_password; do
  f="secrets/$s.txt"
  if [[ -s "$f" ]]; then log "$f existe déjà (conservé)"; continue; fi
  # 32 caractères alphanumériques aléatoires
  head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | cut -c1-32 | tr -d '\n' > "$f"
  # 644 : les conteneurs tournent en non-root (uid 70/999/10001) et Compose
  # (hors Swarm) monte le fichier tel quel => il doit être lisible. Le dossier
  # parent en 700 empêche les autres utilisateurs de l'hôte d'y accéder.
  chmod 644 "$f"
  log "secret généré : $f"
done
