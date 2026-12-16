#!/usr/bin/env bash
# Guestbook: accounts (lesson 7) + error handling (lesson 9)
set -e
cd /workspaces/Samira-s-Project

cat > api/server.js <<'EOF'
import express from 'express';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';
import { randomBytes, randomUUID, scryptSync, timingSafeEqual } from 'node:crypto';

const here = path.dirname(fileURLToPath(import.meta.url));
const db = new DatabaseSync(path.join(here, 'guestbook.db'));
db.exec(`
  CREATE TABLE IF NOT EXISTS users (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    username      TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL
  );
  CREATE TABLE IF NOT EXISTS sessions (
    token   TEXT PRIMARY KEY,
    user_id INTEGER NOT NULL
  );
  CREATE TABLE IF NOT EXISTS messages (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    user_id    INTEGER NOT NULL,
    message    TEXT NOT NULL CHECK (length(message) BETWEEN 1 AND 300)
  )`);

const app = express();
app.use(express.json());
app.use(allowBrowser);

function allowBrowser(req, res, next) {
  res.set('Access-Control-Allow-Origin', '*');
  res.set('Access-Control-Allow-Headers', 'Content-Type, Authorization');
  res.set('Access-Control-Allow-Methods', 'GET, POST, DELETE');
  if (req.method === 'OPTIONS') return res.sendStatus(204);
  next();
}

function hashPassword(password) {
  const salt = randomBytes(16).toString('hex');
  return `${salt}:${scryptSync(password, salt, 64).toString('hex')}`;
}

function checkPassword(password, stored) {
  const [salt, hash] = stored.split(':');
  return timingSafeEqual(scryptSync(password, salt, 64), Buffer.from(hash, 'hex'));
}

function requireAuth(req, res, next) {
  const token = (req.get('Authorization') || '').replace('Bearer ', '');
  const user = db.prepare(`
    SELECT users.id, users.username FROM sessions
    JOIN users ON users.id = sessions.user_id
    WHERE sessions.token = ?`).get(token);
  if (!user) return res.status(401).json({ error: 'Please log in.' });
  req.user = user;
  req.token = token;
  next();
}

const findUser = db.prepare('SELECT * FROM users WHERE username = ?');

app.get('/api/health', (req, res) => {
  res.json({ ok: true, time: new Date().toISOString() });
});

app.post('/api/register', (req, res) => {
  const username = String(req.body?.username ?? '').trim();
  const password = String(req.body?.password ?? '');
  if (username.length < 3 || username.length > 30 || password.length < 6 || password.length > 100) {
    return res.status(400).json({ error: 'Username 3–30, password 6–100 characters.' });
  }
  if (findUser.get(username)) return res.status(409).json({ error: 'This username is taken.' });
  db.prepare('INSERT INTO users (username, password_hash) VALUES (?, ?)')
    .run(username, hashPassword(password));
  res.status(201).json({ username });
});

app.post('/api/login', (req, res) => {
  const user = findUser.get(String(req.body?.username ?? '').trim());
  if (!user || !checkPassword(String(req.body?.password ?? ''), user.password_hash)) {
    return res.status(401).json({ error: 'Wrong username or password.' });
  }
  const token = randomBytes(24).toString('hex');
  db.prepare('INSERT INTO sessions (token, user_id) VALUES (?, ?)').run(token, user.id);
  res.json({ token });
});

app.post('/api/logout', requireAuth, (req, res) => {
  db.prepare('DELETE FROM sessions WHERE token = ?').run(req.token);
  res.sendStatus(204);
});

app.get('/api/me', requireAuth, (req, res) => res.json(req.user));

app.get('/api/messages', (req, res) => {
  res.json(db.prepare(`
    SELECT messages.id, messages.message, messages.created_at, users.username
    FROM messages JOIN users ON users.id = messages.user_id
    ORDER BY messages.id DESC LIMIT 20`).all());
});

app.post('/api/messages', requireAuth, (req, res) => {
  const message = String(req.body?.message ?? '').trim();
  if (message.length < 3 || message.length > 300) {
    return res.status(400).json({ error: 'Message: 3–300 characters.' });
  }
  const result = db.prepare('INSERT INTO messages (user_id, message) VALUES (?, ?)')
    .run(req.user.id, message);
  res.status(201).json({ id: Number(result.lastInsertRowid) });
});

app.delete('/api/messages/:id', requireAuth, (req, res) => {
  const id = Number(req.params.id);
  const row = db.prepare('SELECT user_id FROM messages WHERE id = ?').get(id);
  if (!row) return res.status(404).json({ error: 'Message not found.' });
  if (row.user_id !== req.user.id) {
    return res.status(403).json({ error: 'You can delete only your own messages.' });
  }
  db.prepare('DELETE FROM messages WHERE id = ?').run(id);
  res.sendStatus(204);
});

// Only these site files are public (api/ and .env stay private)
const site = path.join(here, '..');
const files = ['index.html', 'style.css', 'script.js', 'guestbook.js', 'api.js',
  'me.svg', 'hobby.svg', 'project1.svg', 'project2.svg', 'project3.svg'];
app.get('/', (req, res) => res.sendFile(path.join(site, 'index.html')));
for (const file of files) {
  app.get(`/${file}`, (req, res) => res.sendFile(path.join(site, file)));
}

// 1. no route matched → JSON instead of an HTML page
app.use('/api', (req, res) => {
  res.status(404).json({ error: `No route ${req.method} ${req.originalUrl}` });
});

// 2. error handler: Express recognises it by the 4 parameters
app.use((err, req, res, next) => {
  if (err.type === 'entity.parse.failed') {
    return res.status(400).json({ error: 'The request body is not valid JSON.' });
  }
  const errorId = randomUUID().slice(0, 8);
  console.error(`[${errorId}] ${req.method} ${req.originalUrl}`, err);
  res.status(500).json({ error: 'Something went wrong on the server.', errorId });
});

app.listen(3000, () => console.log('API on http://localhost:3000'));
EOF

cat > api.js <<'EOF'
// api.js: one place that talks to the server and turns every failure into a clear Error
export const API = location.port === '5500' ? 'http://localhost:3000/api' : '/api';

export class ApiError extends Error {
  constructor(message, status, errorId) {
    super(message);
    this.name = 'ApiError';
    this.status = status; // 0 = no answer at all
    this.errorId = errorId;
  }
}

export async function api(path, { method = 'GET', body, token } = {}) {
  const headers = {};
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  if (token) headers.Authorization = `Bearer ${token}`;

  let res;
  try {
    res = await fetch(`${API}/${path}`, {
      method,
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: AbortSignal.timeout(8000), // give up after 8 seconds
    });
  } catch (err) {
    // outcome 1: NO answer
    if (err.name === 'TimeoutError') throw new ApiError('The server is too slow. Try again.', 0);
    throw new ApiError('Cannot reach the server. Check your connection.', 0);
  }

  const isJson = res.headers.get('Content-Type')?.includes('application/json');
  const data = isJson ? await res.json() : null;
  if (!res.ok) {
    // outcome 2: an error answer
    throw new ApiError(data?.error ?? `Server error (${res.status}).`, res.status, data?.errorId);
  }
  return data; // outcome 3: success
}
EOF

cat > guestbook.js <<'EOF'
import { api } from './api.js';

const list = document.querySelector('#guestbook-list');
const form = document.querySelector('#guestbook-form');
const note = document.querySelector('#gb-note');
const sendButton = form.querySelector('button');
const authForm = document.querySelector('#auth-form');
const authNote = document.querySelector('#auth-note');
const userBox = document.querySelector('#user-box');
const userName = document.querySelector('#user-name');
const logoutButton = document.querySelector('#logout');

let token = localStorage.getItem('token');
let me = null;

function explain(err) {
  return err.status === 500 ? `Something went wrong (code ${err.errorId}).` : err.message;
}

function showState() {
  authForm.hidden = Boolean(me);
  userBox.hidden = !me;
  form.hidden = !me;
  userName.textContent = me ? `Logged in as ${me.username}` : '';
}

async function loadMe() {
  me = null;
  if (token) {
    try {
      me = await api('me', { token });
    } catch (err) {
      if (err.status === 401) { // the server says: this token is dead
        token = null;
        localStorage.removeItem('token');
      } else {
        console.warn('me:', err.message); // status 0: keep the token
      }
    }
  }
  showState();
}

async function loadMessages() {
  list.textContent = 'Loading...';
  try {
    const rows = await api('messages');
    if (rows.length === 0) {
      list.textContent = 'No messages yet.';
      return;
    }
    list.replaceChildren(...rows.map(renderMessage));
  } catch (err) {
    const text = document.createElement('p');
    text.textContent = explain(err);
    const retry = document.createElement('button');
    retry.textContent = 'Try again';
    retry.addEventListener('click', loadMessages);
    list.replaceChildren(text, retry);
  }
}

function renderMessage(m) {
  const item = document.createElement('article');
  const who = document.createElement('h3');
  const text = document.createElement('p');
  who.textContent = m.username;
  text.textContent = m.message;
  item.append(who, text);
  if (me && me.username === m.username) {
    const del = document.createElement('button');
    del.textContent = 'Delete';
    del.addEventListener('click', () => deleteMessage(m.id, del));
    item.append(del);
  }
  return item;
}

async function deleteMessage(id, button) {
  button.disabled = true;
  try {
    await api(`messages/${id}`, { method: 'DELETE', token });
    loadMessages();
  } catch (err) {
    note.textContent = explain(err);
    button.disabled = false;
  }
}

form.addEventListener('submit', async (event) => {
  event.preventDefault();
  sendButton.disabled = true; // no double clicks while waiting
  note.textContent = 'Sending...';
  try {
    await api('messages', { method: 'POST', token,
      body: { message: form.elements.message.value } });
    form.reset();
    note.textContent = 'Posted!';
    loadMessages();
  } catch (err) {
    note.textContent = err.status === 401 ? 'Please log in again.' : explain(err);
  } finally {
    sendButton.disabled = false;
  }
});

authForm.addEventListener('submit', async (event) => {
  event.preventDefault();
  const data = { username: authForm.elements.username.value,
                 password: authForm.elements.password.value };
  const button = event.submitter; // Log in or Register
  button.disabled = true;
  authNote.textContent = '';
  try {
    if (button.value === 'register') {
      await api('register', { method: 'POST', body: data });
    }
    const body = await api('login', { method: 'POST', body: data });
    token = body.token;
    localStorage.setItem('token', token);
    authForm.reset();
    await loadMe();
    loadMessages();
  } catch (err) {
    authNote.textContent = explain(err);
  } finally {
    button.disabled = false;
  }
});

logoutButton.addEventListener('click', async () => {
  logoutButton.disabled = true;
  try {
    await api('logout', { method: 'POST', token });
  } catch (err) {
    console.warn('logout:', err.message);
  } finally {
    logoutButton.disabled = false;
  }
  token = null;
  localStorage.removeItem('token');
  note.textContent = '';
  await loadMe();
  loadMessages();
});

await loadMe();
loadMessages();
EOF

python3 - <<'EOF'
import re
html = open('index.html', encoding='utf-8').read()
section = '''<section id="guestbook">
      <h2>Guestbook</h2>
      <form id="auth-form">
        <label for="username">Username</label>
        <input id="username" name="username" minlength="3" maxlength="30" required>
        <label for="password">Password</label>
        <input id="password" name="password" type="password" minlength="6" maxlength="100" required>
        <button type="submit" value="login">Log in</button>
        <button type="submit" value="register">Register</button>
        <p id="auth-note" aria-live="polite"></p>
      </form>
      <div id="user-box" hidden>
        <span id="user-name"></span>
        <button type="button" id="logout">Log out</button>
      </div>
      <form id="guestbook-form" hidden>
        <label for="gb-message">Message</label>
        <textarea id="gb-message" name="message" maxlength="300" required></textarea>
        <button type="submit">Sign the guestbook</button>
      </form>
      <p id="gb-note" aria-live="polite"></p>
      <div id="guestbook-list"></div>
    </section>'''
html, n = re.subn(r'<section id="guestbook">.*?</section>', lambda m: section, html, count=1, flags=re.S)
assert n == 1, 'guestbook section not found'
open('index.html', 'w', encoding='utf-8').write(html)
css = open('style.css', encoding='utf-8').read()
if '#auth-form' not in css:
    css += '\n[hidden] { display: none !important; }\n#auth-form { display: grid; gap: 8px; max-width: 560px; }\n'
    open('style.css', 'w', encoding='utf-8').write(css)
EOF

# restart the server with a fresh database (the table layout changed)
pkill -f "server.js" || true
sleep 1
cd api
rm -f guestbook.db
[ -d node_modules ] || npm install
[ -f .env ] || echo "ADMIN_KEY=meningUzunMaxfiyKalitim12345xyz" > .env
nohup npm run dev > /tmp/server.log 2>&1 &
sleep 4
cd ..

echo "== Checks =="
A=http://localhost:3000/api
J='Content-Type: application/json'
login() { curl -s -X POST $A/login -H "$J" -d "{\"username\":\"$1\",\"password\":\"secret1\"}" | node -pe "JSON.parse(require('fs').readFileSync(0,'utf8')).token"; }
for u in samira guest; do curl -s -o /dev/null -X POST $A/register -H "$J" -d "{\"username\":\"$u\",\"password\":\"secret1\"}"; done
T1=$(login samira); T2=$(login guest)
echo "Unknown route:";  curl -s $A/nope; echo
echo "Broken JSON:";    curl -s -X POST $A/login -H "$J" -d '{"username": hi}'; echo
echo "Short message:";  curl -s -X POST $A/messages -H "$J" -H "Authorization: Bearer $T1" -d '{"message":"hi"}'; echo
echo "Dead token:";     curl -s -X POST $A/messages -H "$J" -H "Authorization: Bearer wrong" -d '{"message":"hello"}'; echo
curl -s -o /dev/null -X POST $A/messages -H "$J" -H "Authorization: Bearer $T2" -d '{"message":"Hello from guest"}'
echo "Delete not mine:"; curl -s -X DELETE $A/messages/1 -H "Authorization: Bearer $T1"; echo

git add index.html style.css api.js guestbook.js api/server.js
git commit -m "Lesson 9: accounts and error handling"
git push
echo "== DONE =="
rm -f -- "$0"
