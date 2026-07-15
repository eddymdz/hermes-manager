# Slack integration

Each Hermes profile connects to Slack as its own **independent Slack App** with its own bot identity, tokens, and memory. Never reuse tokens across profiles — Hermes will refuse to start if two profiles share the same `SLACK_BOT_TOKEN`.

## Prerequisites

- A running Hermes container (`docker compose up -d`)
- The agent profile already created and synced
- Admin access to a Slack workspace (or permission to install apps)

## 1. Generate the Slack app manifest

Inside the container, generate a ready-made manifest for each agent:

```bash
docker compose exec hermes hermes -p <name> slack manifest --write
```

The manifest is written to `data/profiles/<name>/slack-manifest.json`.

## 2. Create the Slack App

1. Go to [api.slack.com/apps](https://api.slack.com/apps)
2. Click **Create New App → From an app manifest**
3. Select your workspace
4. Paste the contents of `data/profiles/<name>/slack-manifest.json`
5. Review and click **Create**

### If creating manually (without manifest)

| Setting | Value |
|---------|-------|
| OAuth scopes | `chat:write`, `app_mentions:read`, `channels:history`, `channels:read`, `groups:history`, `im:history`, `im:read`, `im:write`, `users:read`, `files:read`, `files:write` |
| Socket Mode | **ON** |
| App-level token scope | `connections:write` |
| Bot events | `message.im`, `message.channels`, `message.groups`, `app_mention` |
| App Home → Messages Tab | **ON** — "Allow users to send Slash commands and messages from the messages tab" |

## 3. Install the app and copy tokens

1. Go to **OAuth & Permissions** → **Install to Workspace**
2. Copy the **Bot User OAuth Token** (`xoxb-…`)
3. Go to **Basic Information → App-Level Tokens** → generate a token with scope `connections:write`
4. Copy the **App-Level Token** (`xapp-…`)

## 4. Find your Slack member ID

Click your name in Slack → ⋮ → **Copy member ID** (format: `U01ABC2DEF3`).

## 5. Add tokens to the agent's env

Edit `agents/<name>/.env` (gitignored):

```bash
SLACK_BOT_TOKEN=xoxb-...
SLACK_APP_TOKEN=xapp-...
SLACK_ALLOWED_USERS=U01ABC2DEF3       # comma-separated member IDs
```

Then resync:

```bash
./scripts/sync-profiles.sh
```

## 6. Start the gateway

```bash
docker compose exec hermes hermes -p <name> gateway restart
```

Verify:

```bash
docker compose exec hermes hermes -p <name> gateway status
```

## 7. Talk to the agent in Slack

| Where | How |
|-------|-----|
| **Direct message** | Open a DM with the bot — no @mention needed |
| **Public channel** | `/invite @BotName`, then `@BotName your message` |
| **Private channel** | `/invite @BotName`, then @mention |
| **Thread** | Reply in a thread after first @mention — no repeat mention needed |

## Optional config in `config.yaml`

```yaml
platforms:
  slack:
    dm_policy: allowlist            # default — only SLACK_ALLOWED_USERS can DM
    group_policy: allowlist
    reply_to_mode: first

slack:
  require_mention: true             # only respond to @mentions in channels
  strict_mention: false             # also respond to indirect mentions
  free_response_channels:           # channel IDs where bot responds without @mention
    - C01234567890

  # Restrict to specific channels and set channel-level context
  allowed_channels:
    - C01234567890
  channel_prompts:
    C01234567890: "You are the team assistant in #general. Be concise."
```

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| Works in DM, not in channel | Add `message.channels` event; reinstall the app; `/invite` the bot |
| "Sending messages to this app has been turned off" | Enable **Messages Tab** in App Home settings |
| Gateway won't start | Duplicate `SLACK_BOT_TOKEN` — each profile must have its own unique app |
| Bot ignores you | `SLACK_ALLOWED_USERS` must include your member ID |
| Wrong agent answers | You @mentioned the wrong bot — each app is a separate Slack identity |

## Production

Slack uses **Socket Mode** (outbound WebSocket) — no public URL or open ports needed. Works locally and behind NAT/firewalls. After deploying to VPS:

```bash
./scripts/deploy.sh --production --pull
docker compose exec hermes hermes -p <name> gateway restart
```
