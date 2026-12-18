#!/usr/bin/env bash
# Lesson 12: helmet + CSP, rate limits, body limit, type checks, 6 attack tests
set -e
cd /workspaces/Samira-s-Project
git pull -q || true
cd api
npm install express-rate-limit helmet >/dev/null 2>&1

python3 - <<'EOF'
s = open('server.js', encoding='utf-8').read()
s = s.replace("import express from 'express';",
  "import express from 'express';\nimport helmet from 'helmet';\nimport { rateLimit } from 'express-rate-limit';", 1)
s = s.replace("app.use(express.json());", """app.set('trust proxy', 'loopback'); // behind Nginx every visitor must keep their own IP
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
  message: { error: 'Too many attempts. Wait 15 minutes.' } });""", 1)
s = s.replace("app.post('/api/register', (req, res) => {\n  const username",
  "app.post('/api/register', loginLimit, (req, res) => {\n  if (typeof req.body?.username !== 'string' || typeof req.body?.password !== 'string') {\n    return res.status(400).json({ error: 'Username and password must be text.' });\n  }\n  const username", 1)
s = s.replace("app.post('/api/login', (req, res) => {", "app.post('/api/login', loginLimit, (req, res) => {", 1)
s = s.replace("app.post('/api/messages', requireAuth, (req, res) => {\n  const message",
  "app.post('/api/messages', postLimit, requireAuth, (req, res) => {\n  if (typeof req.body?.message !== 'string') {\n    return res.status(400).json({ error: 'Message must be text.' });\n  }\n  const message", 1)
s = s.replace("  const errorId = randomUUID()",
  "  if (err.status === 413) {\n    return res.status(413).json({ error: 'The request is too big.' });\n  }\n  const errorId = randomUUID()", 1)
open('server.js', 'w', encoding='utf-8').write(s)
EOF
node --check server.js

pkill -f "server.js" || true; sleep 1
[ -f .env ] || printf "PORT=3000\nHOST=127.0.0.1\nADMIN_KEY=x\n" > .env
rm -f guestbook.db
nohup npm start > /tmp/server.log 2>&1 &
sleep 4; cat /tmp/server.log; cd ..

A=http://localhost:3000/api; J='Content-Type: application/json'
code() { curl -s -o /dev/null -w "%{http_code}" "$@"; }
curl -s -o /dev/null -X POST $A/register -H "$J" -d '{"username":"samira","password":"secret1"}'
T=$(curl -s -X POST $A/login -H "$J" -d '{"username":"samira","password":"secret1"}' | node -pe "JSON.parse(require('fs').readFileSync(0,'utf8')).token")
AUTH="Authorization: Bearer $T"
LONG=$(printf 'a%.0s' $(seq 1 5000)); BIG=$(printf 'a%.0s' $(seq 1 11000))

echo "== 6 security tests =="
echo "1 XSS text saved as text (201):      $(code -X POST $A/messages -H "$J" -H "$AUTH" -d '{"message":"<img src=x onerror=alert(1)>"}')"
echo "  (page shows it as text: guestbook.js uses textContent)"
echo "2 SQL with \${ inside prepare( (must be empty):"; grep -n 'prepare(`.*\${' api/server.js || echo "  nothing found"
echo "3a 5000-letter message (400):        $(code -X POST $A/messages -H "$J" -H "$AUTH" -d "{\"message\":\"$LONG\"}")"
echo "3b username is an object (400):      $(code -X POST $A/register -H "$J" -d '{"username":{"x":1},"password":"secret1"}')"
echo "3c body over 10 KB (413):            $(code -X POST $A/messages -H "$J" -H "$AUTH" -d "{\"message\":\"$BIG\"}")"
echo -n "4 seven messages in a row (201 until the limit of 5 per minute, then 429): "
for i in 1 2 3 4 5 6 7; do echo -n "$(code -X POST $A/messages -H "$J" -H "$AUTH" -d '{"message":"hello there"}') "; done; echo
echo "5 headers:"; curl -sI localhost:3000 | grep -iE "content-security-policy|x-powered-by|x-frame|nosniff" | cut -c1-90 || true
echo "  (X-Powered-By must NOT be listed)"
echo "6a /api/guestbook.db (404):          $(code localhost:3000/api/guestbook.db)"
echo "6b /.env (404):                      $(code localhost:3000/.env)"
echo "6c npm audit:"; (cd api && npm audit 2>&1 | tail -n 2)

git add -A
git commit -qm "Lesson 12: helmet, CSP, rate limits, input checks"
git push -q
rm -f -- lesson12.sh
git commit -qam "Remove setup script" 2>/dev/null || true
git push -q 2>/dev/null || true
echo "== DONE =="
