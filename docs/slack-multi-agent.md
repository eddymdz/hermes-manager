# Slack: one bot per agent

Each Hermes profile (orchestrator, developer, analyst) connects to Slack as its **own Slack App** with its own bot identity. Users talk to each agent by DM or by @mentioning the right bot in a channel.

## Architecture

```text
Slack workspace
├── @Orchestrator  →  data/profiles/orchestrator/.env  →  orchestrator SOUL + memory
├── @Developer     →  data/profiles/developer/.env     →  developer SOUL + memory
└── @Analyst       →  data/profiles/analyst/.env       →  analyst SOUL + memory
```

Rules:

- **One Slack App per agent** (separate `xoxb-` bot token + `xapp-` app token each).
- **Never reuse tokens** across profiles — Hermes refuses to start if two profiles share the same Slack token.
- Put Slack secrets in **per-agent env**, not the repo root `.env` (root is only for shared LLM keys).

## 1. Create a Slack App for each agent

Repeat for **Orchestrator**, **Developer**, and **Analyst** (different app names).

### Option A — Hermes manifest (recommended)

Inside the running container, once per profile:

```bash
docker compose exec hermes hermes -p orchestrator slack manifest --write
docker compose exec hermes hermes -p developer slack manifest --write
docker compose exec hermes hermes -p analyst slack manifest --write
```

Manifests land under each profile’s Hermes home, e.g. `data/profiles/orchestrator/slack-manifest.json`.

Then at [api.slack.com/apps](https://api.slack.com/apps):

1. **Create New App → From an app manifest**
2. Paste the JSON for that agent
3. **Install to Workspace**
4. Copy **Bot Token** (`xoxb-…`) and **App-Level Token** (`xapp-…`, Socket Mode, scope `connections:write`)

### Option B — Manual checklist

For each app, verify:

| Step | Setting |
|------|---------|
| OAuth scopes | `chat:write`, `app_mentions:read`, `channels:history`, `channels:read`, `groups:history`, `im:history`, `im:read`, `im:write`, `users:read`, `files:read`, `files:write` |
| Socket Mode | ON + app token with `connections:write` |
| Bot events | `message.im`, `message.channels`, `message.groups`, `app_mention` |
| App Home | Messages Tab ON, “Allow users to send … messages” checked |
| Install | Workspace install → copy `xoxb-` token |

Full reference: [Hermes Slack docs](https://hermes-agent.nousresearch.com/docs/user-guide/messaging/slack)

## 2. Store tokens per agent (this repo)

Create gitignored secret files (or edit synced profile env after sync):

```bash
# Example: agents/orchestrator/.env (gitignored — add to .gitignore if you use this pattern)
SLACK_BOT_TOKEN=xoxb-orchestrator-token
SLACK_APP_TOKEN=xapp-orchestrator-token
SLACK_ALLOWED_USERS=U01ABC2DEF3,U02XYZ3GHI4
```

Or put tokens directly in runtime env (after sync):

```bash
nano data/profiles/orchestrator/.env
nano data/profiles/developer/.env
nano data/profiles/analyst/.env
```

Required per profile:

```bash
SLACK_BOT_TOKEN=xoxb-...
SLACK_APP_TOKEN=xapp-...
SLACK_ALLOWED_USERS=U01ABC2DEF3    # your Slack member ID(s)
```

Find your member ID: Slack profile → ⋮ → **Copy member ID**.

Then re-sync if you used `agents/<name>/.env`:

```bash
./scripts/sync-profiles.sh
```

## 3. Enable Slack on each profile gateway

Interactive (once per profile):

```bash
docker compose exec -it hermes hermes -p orchestrator gateway setup
docker compose exec -it hermes hermes -p developer gateway setup
docker compose exec -it hermes hermes -p analyst gateway setup
```

Select **Slack** when prompted.

Or ensure tokens are present and restart gateways:

```bash
docker compose exec hermes hermes -p orchestrator gateway restart
docker compose exec hermes hermes -p developer gateway restart
docker compose exec hermes hermes -p analyst gateway restart
```

Check status:

```bash
docker compose exec hermes hermes -p orchestrator gateway status
```

## 4. How to talk to each agent in Slack

| Where | How |
|-------|-----|
| **Private DM** | Open DM with `@Orchestrator`, `@Developer`, or `@Analyst` — no @mention needed |
| **Public channel** | Invite the bot, then `@Orchestrator summarize the plan` (each bot only answers its own @mention) |
| **Private channel** | `/invite @Developer`, then @mention that bot |
| **Thread** | After first @mention, reply in the thread without mentioning again |

Invite bots to channels:

```text
/invite @Orchestrator
/invite @Developer
/invite @Analyst
```

### Optional: dedicated channels per agent

Create `#orchestrator`, `#developer`, `#analyst` and invite only the matching bot to each channel. Add channel hints in each agent’s `config.yaml`:

```yaml
slack:
  allowed_channels:
    - C01234567890   # restrict orchestrator to #orchestrator only
  channel_prompts:
    C01234567890: "You are the team coordinator in this channel. Delegate technical work to @Developer and research to @Analyst."
```

## 5. Optional config per agent

Add to `agents/<name>/config.yaml`:

```yaml
platforms:
  slack:
    reply_to_mode: first
    extra:
      reply_in_thread: true

slack:
  require_mention: true
  strict_mention: false
```

- **`group_sessions_per_user: true`** (default) — each person gets their own memory in shared channels.
- **`slack.free_response_channels`** — channel IDs where the bot replies without @mention (use sparingly).

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| Works in DM, not in channel | Add `message.channels` event; reinstall app; `/invite` the bot |
| “Sending messages to this app has been turned off” | Enable Messages Tab in App Home |
| Wrong agent answers | You @mentioned the wrong bot — each app is a separate identity |
| Gateway won’t start | Duplicate `SLACK_BOT_TOKEN` on two profiles — use unique apps |
| Bot ignores you | Check `SLACK_ALLOWED_USERS` includes your member ID |

## Production (VPS)

No public URL needed — Slack uses **Socket Mode** (outbound WebSocket from your server). After deploy:

```bash
./scripts/deploy.sh --production --pull
# configure data/profiles/*/.env with Slack tokens
docker compose exec hermes hermes -p orchestrator gateway restart
```

Docs: [deploy/README.md](../deploy/README.md)
