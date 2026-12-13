# Local development

Run the application without touching AWS. This is also the fastest way to verify
the code before a demo.

Prerequisites: Node.js ≥ 20, npm, Docker (with Compose).

---

## Option A — everything in Docker (recommended for demos)

```bash
docker compose up --build -d
docker compose ps
```

| Service | URL |
|---|---|
| Frontend (nginx) | http://localhost:3000 |
| Backend API | http://localhost:8080 |
| PostgreSQL | `localhost:5432` (user/password/database: `matchpulse`) |

Smoke test:

```bash
curl -s localhost:8080/healthz
curl -s localhost:8080/readyz
curl -s localhost:3000/api/stats
```

Stop and delete the database volume:

```bash
docker compose down -v
```

---

## Option B — hot reload for development

Start only PostgreSQL:

```bash
docker compose up -d db
```

### Backend (terminal 1)

```bash
cd backend
cp .env.example .env
npm install
npm run dev        # tsx watch, http://localhost:8080
```

The backend creates the `pulses` table automatically on startup.

### Frontend (terminal 2)

```bash
cd frontend
npm install
npm run dev        # Vite, http://localhost:5173
```

Vite proxies `/api`, `/healthz`, and `/readyz` to `http://localhost:8080`
(see `frontend/vite.config.ts`), so there is no CORS configuration needed.

---

## API examples

```bash
# Liveness
curl -s localhost:8080/healthz

# Readiness (checks the database)
curl -s localhost:8080/readyz

# Create a pulse
curl -s -X POST localhost:8080/api/pulses \
  -H 'Content-Type: application/json' \
  -d '{"author":"Ada","message":"First pulse"}'

# List pulses
curl -s "localhost:8080/api/pulses?limit=10"

# Stats
curl -s localhost:8080/api/stats

# CPU-bound demo endpoint (used by the load test)
curl -s "localhost:8080/api/compute?iterations=50000"
```

Validation failures return `400` with a JSON `errors` array.

---

## Tests and builds

```bash
cd backend
npm run typecheck
npm test
npm run build

cd ../frontend
npm run build
```

Or from the repository root:

```bash
make test
make build
```

---

## Inspecting the database

```bash
docker compose exec db psql -U matchpulse -d matchpulse
```

Useful queries:

```sql
\d pulses
SELECT * FROM pulses ORDER BY created_at DESC LIMIT 10;
SELECT COUNT(*) FROM pulses;
```

---

## Building the container images locally

```bash
docker build -t matchpulse-backend:local backend
docker build -t matchpulse-frontend:local frontend
docker images | grep matchpulse
```

To run the built images without Compose, you need to supply the environment
variables and a reachable PostgreSQL instance.

---

## Ports

| Port | Used by |
|---|---|
| 3000 | Frontend container (host) |
| 8080 | Backend container / dev server |
| 5173 | Vite dev server |
| 5432 | PostgreSQL |

If a port is already in use, stop the conflicting process or change the host
side of the mapping in `docker-compose.yml`.

---

## Resetting everything

```bash
docker compose down -v          # removes the database volume
rm -rf backend/node_modules frontend/node_modules backend/dist frontend/dist
npm --prefix backend install
npm --prefix frontend install
```
