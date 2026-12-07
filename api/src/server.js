'use strict';
const { Pool } = require('pg');
const { createClient } = require('redis');
const config = require('./config');
const { createApp } = require('./app');

const pool = new Pool({
  ...config.db,
  password: config.db.password(),
  max: 10,
  connectionTimeoutMillis: 2000,
});
// Une connexion perdue dans le pool ne doit pas tuer le process.
pool.on('error', (e) => console.error(JSON.stringify({ level: 'error', msg: 'pg pool', error: e.message })));

const cache = createClient({
  url: config.redis.url,
  password: config.redis.password(),
  socket: { connectTimeout: 2000, reconnectStrategy: (n) => Math.min(n * 200, 3000) },
});
cache.on('error', (e) => console.error(JSON.stringify({ level: 'warn', msg: 'redis', error: e.message })));
cache.connect().catch(() => { /* reconnexion automatique */ });

const app = createApp({ pool, cache, config });
const server = app.listen(config.port, () =>
  console.log(JSON.stringify({ level: 'info', msg: 'api started', port: config.port, version: config.version, gitSha: config.gitSha })));

// Arrêt propre : SIGTERM (docker stop) relayé par tini (init: true) => on ferme HTTP, pg, redis.
function shutdown(signal) {
  console.log(JSON.stringify({ level: 'info', msg: 'shutdown', signal }));
  server.close(async () => {
    await Promise.allSettled([pool.end(), cache.quit()]);
    process.exit(0);
  });
  setTimeout(() => process.exit(1), 8000).unref();
}
process.on('SIGTERM', shutdown);
process.on('SIGINT', shutdown);
