# VPS / VM deployment

Deploy the Hermes multi-agent stack to a Linux server with Docker, TLS, and repeatable updates.

## Architecture

```text
Internet
   │
   ▼
Caddy (:443) ── TLS + subdomain routing
   │
   ├── orchestrator.DOMAIN → hermes:8642
   ├── developer.DOMAIN    → hermes:8643
   ├── analyst.DOMAIN      → hermes:8644
   └── dashboard.DOMAIN    → hermes:9119 (optional)

Hermes container
   └── /opt/data  ←  ./data on host (profiles, SOUL, sessions, memory)
```

Agent APIs bind to **127.0.0.1** on the host in production. Only Caddy is exposed on 80/443.

## Prerequisites

| Requirement | Notes |
|-------------|-------|
| VPS / VM | Debian 12+, Ubuntu 22.04+, 4 GB RAM, 2 vCPU |
| Domain | e.g. `agents.example.com` with DNS control |
| SSH access | Use SSH keys; avoid browser VPS consoles for secrets |
| API keys | OpenRouter, Anthropic, or Nous Portal |

## 1. Bootstrap the server (once)

On a fresh VPS as root:

```bash
git clone <your-repo-url> /opt/hermes-agents
cd /opt/hermes-agents
sudo ./scripts/bootstrap-server.sh
```

This installs Docker, opens UFW ports 22/80/443, and creates user `hermes`.

## 2. Configure DNS

Create **A records** pointing to the VPS public IP:

| Hostname | Purpose |
|----------|---------|
| `orchestrator.agents.example.com` | L1 coordinator API |
| `developer.agents.example.com` | L2 engineer API |
| `analyst.agents.example.com` | L2 analyst API |
| `dashboard.agents.example.com` | Optional Profile Builder |

Set `DOMAIN=agents.example.com` in `.env` (the base domain, not the full hostname).

## 3. Configure secrets

As the deploy user:

```bash
cd /opt/hermes-agents
cp deploy/.env.production.example .env
nano .env
```

Fill in `DOMAIN`, `ACME_EMAIL`, and at least one LLM provider key.

## 4. Deploy

```bash
chmod +x scripts/*.sh
./scripts/deploy.sh --production --pull
```

What `deploy.sh` does:

1. Validates agent definitions
2. Syncs `agents/*` → `data/profiles/*`
3. Backs up `data/` to `backups/`
4. Starts Hermes + Caddy with the production compose overlay
5. Registers enabled profiles from `registry.yaml`

## 5. Auto-start on boot (optional)

```bash
sudo cp deploy/systemd/hermes-agents.service /etc/systemd/system/
# Edit User/Group/WorkingDirectory if not using defaults
sudo systemctl daemon-reload
sudo systemctl enable --now hermes-agents
```

## Updates (CI/CD or manual)

After pushing config changes to git on the server:

```bash
cd /opt/hermes-agents
git pull
./scripts/deploy.sh --production --pull
```

Config-only change (no image pull):

```bash
./scripts/sync-profiles.sh
docker compose -f docker-compose.yml -f deploy/docker-compose.prod.yml exec hermes \
  hermes -p developer gateway restart
```

## GitHub Actions SSH deploy

See `.github/workflows/deploy-vps.yml`. Add repository secrets:

| Secret | Value |
|--------|-------|
| `VPS_HOST` | Server IP or hostname |
| `VPS_USER` | e.g. `hermes` |
| `VPS_SSH_KEY` | Private key for deploy user |
| `VPS_DEPLOY_PATH` | e.g. `/opt/hermes-agents` |

Push to `main` or run the workflow manually.

## Security checklist

- [ ] Agent APIs are not publicly exposed except through Caddy/TLS
- [ ] Set `API_SERVER_KEY` in `.env` for authenticated API access
- [ ] Keep `.env` and `data/` out of git
- [ ] Enable dashboard only with `dashboard_auth/basic` configured
- [ ] Restrict SSH to key-based auth
- [ ] Review UFW: only 22, 80, 443 open

## Troubleshooting

```bash
# Logs
docker compose -f docker-compose.yml -f deploy/docker-compose.prod.yml logs -f hermes
docker compose -f docker-compose.yml -f deploy/docker-compose.prod.yml logs -f caddy

# Gateway status per profile
docker compose exec hermes hermes -p orchestrator gateway status

# Fix data directory ownership
docker run --rm -v "$PWD/data:/opt/data" alpine chown -R "$(id -u):$(id -g)" /opt/data

# Re-sync configs without restart
./scripts/deploy.sh --sync-only
```

## Alternative: no public domain

For a private VM (Tailscale, VPN, or SSH tunnel only):

```bash
# Skip Caddy — use base compose, bind APIs to localhost, tunnel in:
ssh -L 8642:127.0.0.1:8642 user@vps
./scripts/deploy.sh
```
