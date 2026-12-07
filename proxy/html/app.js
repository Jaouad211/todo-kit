'use strict';
const $ = (s) => document.querySelector(s);
const status = (msg) => { $('#status').textContent = msg || ''; };

async function api(method, path, body) {
  const r = await fetch(path, { method, headers: { 'content-type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined });
  if (!r.ok) throw new Error(`HTTP ${r.status}`);
  return r.status === 204 ? null : r.json();
}

async function load() {
  try {
    const todos = await api('GET', '/api/todos');
    const ul = $('#list'); ul.replaceChildren();
    for (const t of todos) {
      const li = document.createElement('li'); if (t.done) li.className = 'done';
      const cb = document.createElement('input'); cb.type = 'checkbox'; cb.checked = t.done;
      cb.onchange = () => api('PATCH', `/api/todos/${t.id}`).then(load, (e) => status(e.message));
      const span = document.createElement('span'); span.textContent = t.title; // textContent : pas de XSS
      const del = document.createElement('button'); del.textContent = '✕';
      del.onclick = () => api('DELETE', `/api/todos/${t.id}`).then(load, (e) => status(e.message));
      li.append(cb, span, del); ul.append(li);
    }
    $('#remaining').textContent = `${todos.filter((t) => !t.done).length} tâche(s) restante(s)`;
    status();
  } catch (e) { status(`API indisponible (${e.message})`); }
}

$('#add').onsubmit = async (ev) => {
  ev.preventDefault();
  try { await api('POST', '/api/todos', { title: $('#title').value }); $('#title').value = ''; load(); }
  catch (e) { status(`Échec de l'ajout (${e.message})`); }
};

api('GET', '/api/version').then((v) => { $('#version').textContent = `${v.version} (${v.gitSha})`; }, () => {});
load();
