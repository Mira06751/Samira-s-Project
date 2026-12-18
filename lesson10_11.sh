#!/usr/bin/env bash
# Lesson 10 (one server, settings, .gitignore) + Lesson 11 (alt, structure, meta, favicon, contrast)
set -e
cd /workspaces/Samira-s-Project
git pull -q || true

python3 - <<'EOF'
import re, json

# ---------- Lesson 10: server.js ----------
s = open('api/server.js', encoding='utf-8').read()
s = re.sub(r"// Only these site files are public.*?\n\n(?=// 1\. no route)", "", s, flags=re.S)
s = s.replace("// 2. error handler", "// The page: files come AFTER the /api routes\napp.use(express.static(SITE));\n\n// 2. error handler", 1)
s = s.replace("const here = path.dirname(fileURLToPath(import.meta.url));",
              "const here = path.dirname(fileURLToPath(import.meta.url));\nconst SITE = path.join(here, '..'); // the folder with index.html", 1)
s = re.sub(r"app\.listen\(3000.*", """const PORT = Number(process.env.PORT ?? 3000);
const HOST = process.env.HOST ?? '127.0.0.1';
app.listen(PORT, HOST, (err) => {
  if (err) throw err; // Express 5 passes listen errors here
  console.log(`Guestbook on http://${HOST}:${PORT}`);
});
""", s)
open('api/server.js', 'w', encoding='utf-8').write(s)

pkg = json.load(open('api/package.json'))
pkg['scripts']['start'] = 'node --env-file=.env server.js'
open('api/package.json', 'w').write(json.dumps(pkg, indent=2) + '\n')

gi = open('.gitignore').read() if __import__('os').path.exists('.gitignore') else ''
for line in ['node_modules/', 'api/.env', 'api/guestbook.db', 'photos/']:
    if line not in gi.split('\n'):
        gi += line + '\n'
open('.gitignore', 'w').write(gi)

# ---------- Lesson 11: index.html ----------
h = open('index.html', encoding='utf-8').read()
h = re.sub(r"<title>.*?</title>", """<title>Samira — hospitality and web development portfolio</title>
  <meta name="description" content="Samira is a university student of hospitality and tourism who builds websites. Projects, a guestbook on her own server, and contact.">
  <meta property="og:title" content="Samira — portfolio">
  <meta property="og:description" content="Projects, a guestbook and contact.">
  <meta property="og:image" content="https://mira06751.github.io/Samira-s-Project/og.jpg">
  <meta property="og:url" content="https://mira06751.github.io/Samira-s-Project/">
  <link rel="icon" href="favicon.svg" type="image/svg+xml">""", h, count=1, flags=re.S)
h = h.replace('<img src="me.svg" alt="Portrait of Samira">',
              '<img src="me.svg" width="160" height="160" alt="Illustrated portrait of Samira">', 1)
h = h.replace('<main>', '<main id="main">', 1)
open('index.html', 'w', encoding='utf-8').write(h)

# ---------- Lesson 11: script.js (cards) ----------
j = open('script.js', encoding='utf-8').read()
j = j.replace('<img src="${p.img}" alt="Illustration for ${p.title}">',
  '<img src="${p.img}" ${p.img.startsWith(\'hobby\') ? \'width="160" height="110"\' : \'width="240" height="140"\'} loading="lazy" alt="Illustration for ${p.title}">', 1)
open('script.js', 'w', encoding='utf-8').write(j)

# ---------- Lesson 11: style.css ----------
c = open('style.css', encoding='utf-8').read()
c = c.replace('.card img { width: 100%; border-radius: 8px; }', '.card img { width: 100%; height: auto; border-radius: 8px; }')
c = c.replace('footer { text-align: center; padding: 24px; opacity: 0.8; }', 'footer { text-align: center; padding: 24px; }')
open('style.css', 'w', encoding='utf-8').write(c)
EOF

cp me.svg favicon.svg

# preview picture for link cards (JPEG, 1200x630); skipped if sharp cannot be installed
mkdir -p /tmp/sh && (cd /tmp/sh && npm init -y >/dev/null && npm install sharp >/dev/null 2>&1 && \
  node -e "import('sharp').then(async ({default:s})=>{await s('/workspaces/Samira-s-Project/project1.svg',{density:300}).resize({width:1200,height:630,fit:'cover'}).jpeg({quality:80}).toFile('/workspaces/Samira-s-Project/og.jpg');console.log('og.jpg ready')})") \
  || echo "og.jpg skipped (optional)"

cat > README.md <<'EOF'
# Samira-s-Project

Personal site with a guestbook (Node.js, Express 5, SQLite).

## Run locally

```bash
cd api
npm install
printf "PORT=3000\nHOST=127.0.0.1\nADMIN_KEY=change-me\n" > .env
npm start
```

Open http://localhost:3000 (one server sends the page and the API).

## API routes

| Method | Route | Login |
|---|---|---|
| GET | /api/health | no |
| POST | /api/register, /api/login | no |
| POST | /api/logout | yes |
| GET | /api/me | yes |
| GET | /api/messages | no |
| POST | /api/messages | yes |
| DELETE | /api/messages/:id | yes, author only |

Unknown `/api` paths answer JSON 404; server errors answer JSON 500 with an `errorId`.
EOF

echo "== Checks =="
pkill -f "server.js" || true; sleep 1
cd api
[ -d node_modules ] || npm install >/dev/null
[ -f .env ] || printf "PORT=3000\nHOST=127.0.0.1\nADMIN_KEY=x\n" > .env
rm -f guestbook.db
nohup npm start > /tmp/server.log 2>&1 &
sleep 4; cat /tmp/server.log; cd ..
code() { curl -s -o /dev/null -w "%{http_code}" "$@"; }
echo "page /            (200): $(code localhost:3000/)"
echo "style.css         (200): $(code localhost:3000/style.css)"
echo "favicon.svg       (200): $(code localhost:3000/favicon.svg)"
echo "/api/health       (200): $(code localhost:3000/api/health)"
echo "/api/guestbook.db (404): $(code localhost:3000/api/guestbook.db)"
echo "/api/server.js    (404): $(code localhost:3000/api/server.js)"
echo "/api/.env         (404): $(code localhost:3000/api/.env)"
echo "tracked .env/.db files (must be empty):"; git ls-files | grep -E "\.env|\.db" || true
grep -c "<h1" index.html | sed 's/^/h1 count (1): /'

git add -A
git commit -m "Lessons 10 and 11: one server, settings, alt, meta, favicon" -q
git push -q
rm -f -- lesson10_11.sh
git commit -qam "Remove setup script" 2>/dev/null || true
git push -q 2>/dev/null || true
echo "== DONE =="
