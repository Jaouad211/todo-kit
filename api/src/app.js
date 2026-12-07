'use strict';
const express = require('express');

const CACHE_KEY = 'todos:all';

// Fabrique l'app à partir de dépendances injectées (pool pg + client redis)
// => testable sans Docker.
function createApp({ pool, cache, config, log = console }) {
  const app = express();
  app.disable('x-powered-by');
  app.use(express.json({ limit: '10kb' }));

  // Log d'accès minimal en JSON sur stdout (collecté par le driver json-file).
  app.use((req, res, next) => {
    const start = Date.now();
    res.on('finish', () => {
      log.log(JSON.stringify({
        level: res.statusCode >= 500 ? 'error' : 'info',
        msg: 'http', method: req.method, path: req.path,
        status: res.statusCode, ms: Date.now() - start,
      }));
    });
    next();
  });

  // Liveness : le process répond. Ne dépend PAS de la DB (sinon redémarrages en cascade).
  app.get('/healthz', (_req, res) => res.json({ status: 'ok' }));

  // Readiness : dépendances joignables. Utilisé pour le diagnostic (runbook).
  app.get('/readyz', async (_req, res) => {
    const checks = { db: 'ok', cache: 'ok' };
    try { await pool.query('SELECT 1'); } catch (e) { checks.db = `ko: ${e.code || e.message}`; }
    try { await cache.ping(); } catch (e) { checks.cache = `ko: ${e.message}`; }
    const ok = checks.db === 'ok'; // le cache est optionnel : dégradé mais prêt
    res.status(ok ? 200 : 503).json({ status: ok ? 'ready' : 'not-ready', checks });
  });

  app.get('/api/version', (_req, res) =>
    res.json({ version: config.version, gitSha: config.gitSha }));

  // Cache-aside : on lit Redis, sinon la DB puis on remplit Redis (TTL).
  app.get('/api/todos', async (_req, res, next) => {
    try {
      const cached = await safe(() => cache.get(CACHE_KEY));
      if (cached) return res.set('X-Cache', 'HIT').json(JSON.parse(cached));
      const { rows } = await pool.query(
        'SELECT id, title, done, created_at FROM todos ORDER BY id');
      await safe(() => cache.set(CACHE_KEY, JSON.stringify(rows), { EX: config.cacheTtlSeconds }));
      res.set('X-Cache', 'MISS').json(rows);
    } catch (e) { next(e); }
  });

  app.post('/api/todos', async (req, res, next) => {
    const title = typeof req.body?.title === 'string' ? req.body.title.trim() : '';
    if (!title || title.length > 200) return res.status(400).json({ error: 'title requis (1-200 caractères)' });
    try {
      const { rows } = await pool.query(
        'INSERT INTO todos (title) VALUES ($1) RETURNING id, title, done, created_at', [title]);
      await safe(() => cache.del(CACHE_KEY));
      res.status(201).json(rows[0]);
    } catch (e) { next(e); }
  });

  app.patch('/api/todos/:id', async (req, res, next) => {
    const id = Number(req.params.id);
    if (!Number.isInteger(id)) return res.status(400).json({ error: 'id invalide' });
    try {
      const { rows } = await pool.query(
        'UPDATE todos SET done = NOT done WHERE id = $1 RETURNING id, title, done, created_at', [id]);
      if (!rows.length) return res.status(404).json({ error: 'introuvable' });
      await safe(() => cache.del(CACHE_KEY));
      res.json(rows[0]);
    } catch (e) { next(e); }
  });

  app.delete('/api/todos/:id', async (req, res, next) => {
    const id = Number(req.params.id);
    if (!Number.isInteger(id)) return res.status(400).json({ error: 'id invalide' });
    try {
      const { rowCount } = await pool.query('DELETE FROM todos WHERE id = $1', [id]);
      if (!rowCount) return res.status(404).json({ error: 'introuvable' });
      await safe(() => cache.del(CACHE_KEY));
      res.status(204).end();
    } catch (e) { next(e); }
  });

  // Gestionnaire d'erreurs : log détaillé côté serveur, message générique côté client.
  // eslint-disable-next-line no-unused-vars
  app.use((err, _req, res, _next) => {
    log.error(JSON.stringify({ level: 'error', msg: 'unhandled', code: err.code, error: err.message }));
    res.status(500).json({ error: 'Erreur interne' });
  });

  return app;
}

// Le cache ne doit jamais faire tomber l'API : en cas d'erreur Redis, on continue sans.
async function safe(fn) {
  try { return await fn(); } catch { return null; }
}

module.exports = { createApp };
