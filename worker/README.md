# Sync Bridge (Cloudflare Worker + KV)

Scheduled Cloudflare Worker (`$0/mo` free tier) that syncs recent Garmin Connect activities, patches `Stair Stepper` (`stair_climbing`) elevation gain in place, and serves `GET /v1/weekly-vert` to the Connect IQ watch app.

## Endpoints

| Method & Path | Auth | Purpose |
| --- | --- | --- |
| `GET /health` | None | Health check |
| `GET /v1/weekly-vert` | `Authorization: Bearer <API_TOKEN>` | Returns cached Mon–Sun + rolling 7-day weekly vertical JSON |
| `POST /v1/sync` | `Authorization: Bearer <API_TOKEN>` | Manually triggers one sync run and returns a summary |

## Local Verification

```bash
cd worker
npm install
npm run check   # tsc (src + tests) + eslint + vitest (including AST import guard)
```

## Self-Host Deployment (5 Minutes)

1. **Authenticate Wrangler** (free Cloudflare account):
   ```bash
   cd worker
   npx wrangler login
   ```
2. **Create a KV namespace** and paste its ID into `worker/wrangler.jsonc` (`kv_namespaces[0].id`):
   ```bash
   npx wrangler kv namespace create VERT_KV
   ```
3. **Set your timezone** in `worker/wrangler.jsonc` (`vars.USER_TIMEZONE`, e.g. `"America/New_York"`).
4. **Generate and upload Worker secrets** (never commit these):
   ```bash
   API_TOKEN=$(openssl rand -hex 24)
   TOKEN_ENCRYPTION_KEY=$(openssl rand -base64 32)
   printf '%s' "$API_TOKEN" | npx wrangler secret put API_TOKEN
   printf '%s' "$TOKEN_ENCRYPTION_KEY" | npx wrangler secret put TOKEN_ENCRYPTION_KEY
   ```
   Save `API_TOKEN` (you'll paste it into your Connect IQ watch app settings).
5. **Deploy the Worker:**
   ```bash
   npx wrangler deploy
   ```
6. **Seed encrypted Garmin tokens into KV** (from repo root):
   ```bash
   TOKEN_ENCRYPTION_KEY="$TOKEN_ENCRYPTION_KEY" uv run scripts/bootstrap_kv_tokens.py --fresh-login
   ```
7. **Run your first sync and verify:**
   ```bash
   curl -sS -X POST -H "Authorization: Bearer $API_TOKEN" https://<your-worker>.workers.dev/v1/sync
   curl -sS -H "Authorization: Bearer $API_TOKEN" https://<your-worker>.workers.dev/v1/weekly-vert
   ```
