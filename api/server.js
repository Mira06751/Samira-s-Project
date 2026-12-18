import express from 'express';
import helmet from 'helmet';
import { rateLimit } from 'express-rate-limit';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';
import { randomBytes, randomUUID, scryptSync, timingSafeEqual } from 'node:crypto';

const here = path.dirname(fileURLToPath(import.meta.url));
const SITE = path.join(here, '..'); // the folder with index.html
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
app.set('trust proxy', 'loopback'); // behind Nginx every visitor must keep their own IP
app.use(helmet({
  contentSecurityPolicy: {
    directives: {
      upgradeInsecureRequests: null,               // site also works on plain http
      connectSrc: ["'self'", 'https://formspree.io'], // contact form uses fetch
      formAction: ["'self'", 'https://formspree.io'],
    },
  },
}));
app.use(express.json({ limit: '10kb' }));

const postLimit = rateLimit({ windowMs: 60_000, limit: 5,
  message: { error: 'Too many messages. Try again in a minute.' } });
const loginLimit = rateLimit({ windowMs: 15 * 60_000, limit: 10,
  message: { error: 'Too many attempts. Wait 15 minutes.' } });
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

app.post('/api/register', loginLimit, (req, res) => {
  if (typeof req.body?.username !== 'string' || typeof req.body?.password !== 'string') {
    return res.status(400).json({ error: 'Username and password must be text.' });
  }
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

app.post('/api/login', loginLimit, (req, res) => {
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

app.post('/api/messages', postLimit, requireAuth, (req, res) => {
  if (typeof req.body?.message !== 'string') {
    return res.status(400).json({ error: 'Message must be text.' });
  }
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

// 1. no route matched → JSON instead of an HTML page
app.use('/api', (req, res) => {
  res.status(404).json({ error: `No route ${req.method} ${req.originalUrl}` });
});

// The page: files come AFTER the /api routes
app.use(express.static(SITE));

// 2. error handler: Express recognises it by the 4 parameters
app.use((err, req, res, next) => {
  if (err.type === 'entity.parse.failed') {
    return res.status(400).json({ error: 'The request body is not valid JSON.' });
  }
  if (err.status === 413) {
    return res.status(413).json({ error: 'The request is too big.' });
  }
  const errorId = randomUUID().slice(0, 8);
  console.error(`[${errorId}] ${req.method} ${req.originalUrl}`, err);
  res.status(500).json({ error: 'Something went wrong on the server.', errorId });
});

const PORT = Number(process.env.PORT ?? 3000);
const HOST = process.env.HOST ?? '127.0.0.1';
app.listen(PORT, HOST, (err) => {
  if (err) throw err; // Express 5 passes listen errors here
  console.log(`Guestbook on http://${HOST}:${PORT}`);
});

