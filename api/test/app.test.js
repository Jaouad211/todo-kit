'use strict';
const { test } = require('node:test');
const assert = require('node:assert');
const { createApp } = require('../src/app');

const quiet = { log() {}, error() {} };
const config = { version: 't', gitSha: 'x', cacheTtlSeconds: 1 };
const memCache = () => { const m = new Map(); return {
  get: async (k) => m.get(k) ?? null, set: async (k, v) => m.set(k, v),
  del: async (k) => m.delete(k), ping: async () => 'PONG' }; };

async function call(app, method, path, body) {
  const srv = app.listen(0); const { port } = srv.address();
  try {
    const r = await fetch(`http://127.0.0.1:${port}${path}`, {
      method, headers: { 'content-type': 'application/json' },
      body: body ? JSON.stringify(body) : undefined });
    return { status: r.status, headers: r.headers, body: r.status === 204 ? null : await r.json() };
  } finally { srv.close(); }
}

test('GET /api/todos : MISS puis HIT', async () => {
  let q = 0;
  const pool = { query: async () => { q++; return { rows: [{ id: 1, title: 'a', done: false }] }; } };
  const app = createApp({ pool, cache: memCache(), config, log: quiet });
  const a = await call(app, 'GET', '/api/todos');
  const b = await call(app, 'GET', '/api/todos');
  assert.equal(a.headers.get('x-cache'), 'MISS');
  assert.equal(b.headers.get('x-cache'), 'HIT');
  assert.equal(q, 1);
});

test('DB down => 500 générique et /readyz 503', async () => {
  const pool = { query: async () => { const e = new Error('connect ECONNREFUSED'); e.code = 'ECONNREFUSED'; throw e; } };
  const app = createApp({ pool, cache: memCache(), config, log: quiet });
  const r = await call(app, 'POST', '/api/todos', { title: 'x' });
  assert.equal(r.status, 500);
  assert.deepEqual(r.body, { error: 'Erreur interne' });
  const ready = await call(app, 'GET', '/readyz');
  assert.equal(ready.status, 503);
});

test('POST valide le titre', async () => {
  const app = createApp({ pool: { query: async () => ({ rows: [] }) }, cache: memCache(), config, log: quiet });
  assert.equal((await call(app, 'POST', '/api/todos', { title: '' })).status, 400);
});
