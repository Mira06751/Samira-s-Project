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
