# Telegram integration

Each Hermes profile connects to Telegram as its own **independent bot** with its own identity and memory. Users talk to an agent by messaging its bot directly or by adding it to a group.

## Prerequisites

- A running Hermes container (`docker compose up -d`)
- The agent profile already created and synced

## 1. Create a Telegram bot

1. Open a chat with [@BotFather](https://t.me/BotFather) in Telegram
2. Send `/newbot` and follow the prompts — choose a name and username (username must end in `bot`)
3. Copy the **bot token** — format: `1234567890:ABCdefGHIjklMNOpqrSTUVwxyz`

Repeat for each agent that needs its own Telegram presence.

## 2. Find your Telegram user ID

1. Open a chat with [@userinfobot](https://t.me/userinfobot) and send any message
2. Copy your **user ID** (a number like `123456789`)

This goes in `TELEGRAM_ALLOWED_USERS` to restrict who can message the agent.

## 3. Add tokens to the agent's env

Edit `agents/<name>/.env` (gitignored):

```bash
TELEGRAM_BOT_TOKEN=1234567890:ABCdefGHIjklMNOpqrSTUVwxyz
TELEGRAM_ALLOWED_USERS=123456789          # comma-separated user IDs
```

Then resync:

```bash
./scripts/sync-profiles.sh
```

## 4. Run the interactive setup (first time)

```bash
docker compose exec -it hermes hermes -p <name> gateway setup
```

Select **Telegram** when prompted. The wizard validates the token and stores it in the profile env.

Or skip the wizard if the env vars are already set and just restart the gateway:

```bash
docker compose exec hermes hermes -p <name> gateway restart
```

## 5. Verify the connection

```bash
docker compose exec hermes hermes -p <name> gateway status
```

Then open Telegram, find the bot by its username, and send `/start`.

## Optional env vars

| Variable | Purpose |
|----------|---------|
| `TELEGRAM_HOME_CHANNEL` | Channel/group ID where the bot posts proactive updates |
| `TELEGRAM_PROXY` | SOCKS5 proxy URL if Telegram is blocked (`socks5://user:pass@host:port`) |
| `TELEGRAM_WEBHOOK_URL` | Use webhook instead of polling (requires public HTTPS URL) |
| `TELEGRAM_WEBHOOK_SECRET` | Secret token for webhook verification |

## Optional config in `config.yaml`

```yaml
platforms:
  telegram:
    dm_policy: allowlist          # default — only TELEGRAM_ALLOWED_USERS can DM
    group_policy: allowlist       # restrict group messages too
    reply_to_mode: first          # reply to the message that started the conversation

telegram:
  require_mention: true           # in groups, only respond when @mentioned
```

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| Bot doesn't respond | Check `TELEGRAM_ALLOWED_USERS` includes your user ID |
| "Unauthorized" in logs | Token is wrong — recreate via BotFather with `/revoke` then `/token` |
| Bot works locally, not on VPS | Ensure port 443/80 is open if using webhooks; polling needs no open ports |
| Two profiles share a token | Each profile must have its own unique bot and token |

## Production

No public URL is needed — Hermes uses **long polling** by default, so it works behind NAT and firewalls without any port forwarding. After deploying to VPS:

```bash
./scripts/deploy.sh --production --pull
docker compose exec hermes hermes -p <name> gateway restart
```
