'use strict';
// Configuration 12-factor : tout vient de l'environnement.
// Les mots de passe sont lus depuis des FICHIERS (secrets Compose montés
// dans /run/secrets), jamais depuis une variable d'environnement en clair.
const fs = require('node:fs');

function readSecret(name) {
  const file = process.env[`${name}_FILE`];
  if (file) return fs.readFileSync(file, 'utf8').trim();
  if (process.env[name]) return process.env[name]; // fallback dev/tests uniquement
  throw new Error(`Secret manquant : ${name}_FILE ou ${name}`);
}

module.exports = {
  port: Number(process.env.PORT || 3000),
  version: process.env.APP_VERSION || 'dev',
  gitSha: process.env.GIT_SHA || 'unknown',
  db: {
    host: process.env.DB_HOST || 'db',
    port: Number(process.env.DB_PORT || 5432),
    database: process.env.DB_NAME || 'todo',
    user: process.env.DB_USER || 'todo',
    password: () => readSecret('DB_PASSWORD'),
  },
  redis: {
    url: process.env.REDIS_URL || 'redis://redis:6379',
    password: () => readSecret('REDIS_PASSWORD'),
  },
  cacheTtlSeconds: Number(process.env.CACHE_TTL_SECONDS || 30),
};
