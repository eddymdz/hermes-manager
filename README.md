# Hermes Agents

General-purpose infrastructure for running multiple [Hermes Agent](https://hermes-agent.nousresearch.com/) profiles with distinct **SOUL**, **MCP**, and **role/level** configuration. Slack and Telegram gateways can be added per profile; this repo focuses on deployment tooling and configuration management.

## Design

This repo is split into two concerns:

| Concern | Lives in | Versioning |
|---------|----------|------------|
| **Framework** — Docker, scripts, shared config, deploy tooling | This repo | Version-controlled here |
| **Your agents** — SOUL.md, config.yaml, per-agent secrets | `agents/` (gitignored) | Your own repo |

`agents/` is gitignored by default — only `agents/example/` is tracked here as a reference template. Your custom agents are yours to version independently.

## Layout

```text
hermes-agents/
├── registry.yaml              # Agent catalog: level, role, model, API ports
├── agents/
│   └── example/               # Reference template (tracked) — your agents live here too
│       ├── SOUL.md
│       ├── config.yaml
│       └── .env.example
├── shared/
│   ├── defaults.yaml          # Merged into every profile on sync
│   └── mcp/                   # Reusable MCP snippets
├── scripts/
│   ├── sync-profiles.sh       # Deploy repo configs → data/profiles/
│   ├── init-local.sh          # First-time local bootstrap
│   └── validate.sh
├── workspace/                 # Mounted at /workspace in the container
├── data/                      # Hermes runtime state (gitignored)
└── docker-compose.yml
```

## Managing your agents

### Two workflows

**Option A — agents live inside this repo (simplest)**

Your custom agents go into `agents/` alongside the example. Since `agents/*/` is gitignored (except `agents/example`), you manage them with your own git:

```bash
# Start your agents repo inside agents/
cd agents
git init
git remote add origin git@github.com:you/my-hermes-agents.git
# Copy the example as a starting point
cp -r example my-agent
# Edit SOUL.md, config.yaml, .env.example for my-agent
git add my-agent && git commit -m "add my-agent"
```

When you pull framework updates from this repo, your `agents/` directory is untouched.

**Option B — agents live in a separate directory**

Set `AGENTS_DIR` in your `.env` to point to any directory — a separate clone, a symlink, or a network path:

```bash
# In your .env:
AGENTS_DIR=/path/to/your-agents-repo
```

Scripts (`sync-profiles.sh`, `validate.sh`) and `docker-compose.yml` all respect `AGENTS_DIR`.

### Add a new agent

1. Create `agents/<name>/` (or `$AGENTS_DIR/<name>/`) with `SOUL.md`, `config.yaml`, `.env.example`
   — copy from `agents/example/` as a starting point
2. Register it in `registry.yaml` (`level`, `role`, `api_port`, `enabled: true`)
3. Expose its `api_port` in `docker-compose.yml`
4. Run `./scripts/sync-profiles.sh`
5. Register inside the container: `docker compose exec hermes hermes profile create <name>`

### Agent file structure

Each agent needs exactly three files:

| File | Purpose |
|------|---------|
| `SOUL.md` | Identity and behavior — slot #1 in the Hermes system prompt |
| `config.yaml` | Model, MCP servers, memory, guardrails |
| `.env.example` | Profile-specific secrets and `API_SERVER_PORT` |

See `agents/example/` for a documented template of each.

### Change SOUL or MCP

```bash
# Edit agents/<name>/SOUL.md or config.yaml, then:
./scripts/sync-profiles.sh
docker compose exec hermes hermes -p <name> gateway restart
```

## Quick start (local Docker)

**Prerequisites:** Docker and Docker Compose

```bash
cp .env.example .env
# Edit .env: add at least one provider key (OPENROUTER_API_KEY or ANTHROPIC_API_KEY)
# Add your agents to agents/ and register them in registry.yaml

chmod +x scripts/*.sh
./scripts/init-local.sh
```

Or step by step:

```bash
./scripts/sync-profiles.sh
docker compose up -d
docker compose exec hermes hermes profile create <agent-name>
```

## Testing agents locally

### Chat via the web dashboard

The dashboard runs on port `9119`. Set your credentials in `.env`:

```bash
DASHBOARD_USER=admin
DASHBOARD_PASSWORD=your-password     # must be ≥ 16 chars
```

Then open **http://127.0.0.1:9119** in your browser and select a profile to chat with.

### Chat via the Hermes CLI

Open an interactive terminal session directly with any profile:

```bash
docker compose exec -it hermes hermes -p <name> chat
```

Exit with `Ctrl+D` or type `/exit`.

### Chat via the HTTP API

Each agent exposes a REST API on its `api_port` (set in `registry.yaml` and exposed in `docker-compose.yml`):

```bash
# Single message
curl http://127.0.0.1:8642/v1/chat \
  -H "Content-Type: application/json" \
  -d '{"message": "Hello, who are you?"}'

# Stream the response token by token
curl http://127.0.0.1:8642/v1/chat \
  -H "Content-Type: application/json" \
  -d '{"message": "Summarise your role", "stream": true}'
```

### Common docker compose commands

```bash
# Start all services
docker compose up -d

# Tail live logs (all profiles mixed)
docker compose logs -f hermes

# Check container status
docker compose ps

# Resync config after editing agents/ or shared/
./scripts/sync-profiles.sh
docker compose exec hermes hermes -p <name> gateway restart

# Open a shell inside the container
docker compose exec hermes sh

# Stop everything
docker compose down
```

### Useful Hermes CLI commands (inside the container)

```bash
# List all registered profiles
docker compose exec hermes hermes profile list

# Show profile config
docker compose exec hermes hermes -p <name> profile show

# Check gateway status (messaging connections)
docker compose exec hermes hermes -p <name> gateway status

# Restart a single agent's gateway (picks up .env changes)
docker compose exec hermes hermes -p <name> gateway restart

# Wipe a profile's memory (use carefully)
docker compose exec hermes hermes -p <name> memory clear
```

## Configuration levels

Hermes supports a three-level hierarchy for multi-agent setups:

| Level | Typical role | Example |
|-------|-------------|---------|
| L1 | Coordinator — delegates and synthesises | orchestrator |
| L2 | Specialist — deep execution in one domain | developer, analyst |
| L3 | Lightweight operator — routine tasks | cron-responder |

Levels are metadata — they don't change runtime behavior directly, but help you reason about delegation chains.

## Hermes profile mapping

```
Source (git)                           Runtime (Docker volume)
─────────────────                      ─────────────────────────
agents/<name>/SOUL.md         →        data/profiles/<name>/SOUL.md
agents/<name>/config.yaml     →        data/profiles/<name>/config.yaml
.env + agents/<name>/.env.*   →        data/profiles/<name>/.env
```

Hermes reads `/opt/data/profiles/<name>/` inside the container. One Docker container hosts all profiles (recommended by Hermes s6 supervision).

## Messaging

Each agent can connect to one or more messaging platforms independently.

| Platform | Guide | Native? |
|----------|-------|---------|
| Slack | [docs/slack.md](docs/slack.md) | Yes — Socket Mode, no public URL needed |
| Telegram | [docs/telegram.md](docs/telegram.md) | Yes — long polling, no public URL needed |
| WhatsApp | [docs/whatsapp.md](docs/whatsapp.md) | Yes (QR pairing) — or via Evolution API bridge |
| Matrix | [docs/matrix.md](docs/matrix.md) | Yes — native, with optional E2EE |

Quick start for any platform — add tokens to `agents/<name>/.env`, resync, restart:

```bash
./scripts/sync-profiles.sh
docker compose exec hermes hermes -p <name> gateway restart
docker compose exec hermes hermes -p <name> gateway status
```

## Validation

```bash
./scripts/validate.sh
./scripts/sync-profiles.sh
```

## Deploy to VPS / VM

Production deployment uses Docker Compose + Caddy (TLS) on a Linux server.

```bash
# On the VPS (once, as root)
sudo ./scripts/bootstrap-server.sh

# As deploy user
cp deploy/.env.production.example .env   # set DOMAIN + API keys
./scripts/deploy.sh --production --pull
```

Full guide: [deploy/README.md](deploy/README.md)

Optional GitHub Actions deploy: configure secrets in `.github/workflows/deploy-vps.yml` and push to `main`.

## Notes

- Never commit real secrets; use `.env` locally and per-profile `.env` under `data/` (gitignored).
- `agents/` is gitignored except `agents/example/` — version your custom agents in your own repo.
- Do not run two containers against the same `data/` directory.
- Set `HERMES_UID` / `HERMES_GID` to your host user (init script does this) so `./data` stays writable from the host.
- After changing `shared/defaults.yaml`, update agent configs and re-sync.
