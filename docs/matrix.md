# Matrix integration

Hermes has **native Matrix support** — no bridge script is needed. Connect an agent to any Matrix homeserver (matrix.org, a self-hosted Synapse/Dendrite, or Element Matrix Services) by setting a few env vars.

## 1. Create a Matrix bot account

Register a dedicated Matrix account for the agent on your homeserver.

### Get an access token

```bash
curl -X POST "https://matrix.example.org/_matrix/client/v3/login" \
  -H "Content-Type: application/json" \
  -d '{
    "type": "m.login.password",
    "user": "richard-bot",
    "password": "your-password",
    "initial_device_display_name": "Hermes Agent"
  }' | python3 -m json.tool
```

Copy the `access_token` and `device_id` from the response.

> Using an access token is preferred over password auth — it survives password changes and avoids re-authentication on restart.

## 2. Configure the agent env

Edit `agents/<name>/.env`:

```bash
MATRIX_HOMESERVER=https://matrix.example.org       # your homeserver URL
MATRIX_USER_ID=@richard-bot:example.org            # full Matrix user ID
MATRIX_ACCESS_TOKEN=syt_...                        # access token from step 1
MATRIX_DEVICE_ID=ABCDEFGHIJ                        # device ID from step 1 (for E2EE persistence)
MATRIX_ALLOWED_USERS=@you:example.org,@colleague:example.org  # who can trigger the agent
```

Resync:

```bash
./scripts/sync-profiles.sh
```

## 3. Start the gateway

```bash
docker compose exec hermes hermes -p <name> gateway restart
docker compose exec hermes hermes -p <name> gateway status
```

The bot will appear online in Matrix and join rooms when invited.

## 4. Invite the bot to a room

In your Matrix client, invite the bot account to a room:

```
/invite @richard-bot:example.org
```

Then send a message. By default the bot requires an @mention in rooms — DMs work without mention.

## Complete env var reference

| Variable | Default | Purpose |
|----------|---------|---------|
| `MATRIX_HOMESERVER` | — | Homeserver URL, e.g. `https://matrix.org` |
| `MATRIX_USER_ID` | — | Full bot user ID, e.g. `@bot:matrix.org` |
| `MATRIX_ACCESS_TOKEN` | — | Access token (preferred auth) |
| `MATRIX_PASSWORD` | — | Password (alternative to access token) |
| `MATRIX_DEVICE_ID` | — | Stable device ID — required for E2EE persistence across restarts |
| `MATRIX_ENCRYPTION` | `false` | `true` to enable end-to-end encryption |
| `MATRIX_E2EE_MODE` | — | `off`, `optional`, or `required` — overrides `MATRIX_ENCRYPTION` |
| `MATRIX_RECOVERY_KEY` | — | E2EE recovery key (export from Element: Security → Encryption) |
| `MATRIX_ALLOWED_USERS` | — | Comma-separated Matrix user IDs that can trigger turns |
| `MATRIX_ALLOW_ALL_USERS` | `false` | Skip allowlist — respond to anyone |
| `MATRIX_ALLOWED_ROOMS` | — | Comma-separated room IDs; bot ONLY responds in these rooms |
| `MATRIX_ALLOW_PUBLIC_ROOMS` | `false` | Allow the bot to respond in public rooms |
| `MATRIX_HOME_ROOM` | — | Room ID for cron/proactive message delivery |
| `MATRIX_REQUIRE_MENTION` | `true` | Require @mention in rooms (DMs always work) |
| `MATRIX_FREE_RESPONSE_ROOMS` | — | Comma-separated room IDs exempt from mention requirement |
| `MATRIX_REACTIONS` | `true` | Add 👀/✅/❌ reactions during processing |
| `MATRIX_PROXY` | — | HTTP(S) or SOCKS proxy URL for Matrix traffic |
| `MATRIX_PROCESS_NOTICES` | `false` | Process inbound `m.notice` events |
| `MATRIX_ALLOW_ROOM_MENTIONS` | `false` | Allow outbound @room notifications |
| `MATRIX_AUTO_THREAD` | `false` | Auto-create a thread for each conversation |
| `MATRIX_IGNORE_USER_PATTERNS` | — | Regex patterns for users (e.g. appservice bots) to ignore |

## Optional config in `config.yaml`

```yaml
matrix:
  require_mention: true           # only respond to @mentions in rooms
  free_response_rooms:            # room IDs where bot responds freely
    - "!abc123:example.org"
  allowed_rooms:                  # restrict bot to these rooms only
    - "!xyz456:example.org"
```

## End-to-end encryption (E2EE)

Enable E2EE for private rooms:

```bash
MATRIX_ENCRYPTION=true
MATRIX_DEVICE_ID=ABCDEFGHIJ      # keep this stable across restarts
MATRIX_RECOVERY_KEY=EsT... …     # export from Element: Security → Encryption → Export
```

> `MATRIX_DEVICE_ID` must stay consistent across container restarts — if it changes, the bot loses its E2EE identity and rooms may stop trusting it. Store it in `.env` and never regenerate it.

## Using matrix.org (free hosted)

You do not need to self-host a homeserver. You can register a bot account directly on `matrix.org`:

1. Go to [app.element.io](https://app.element.io) and register a new account
2. Get the access token: **Settings → Help & About → Access Token** (click to reveal)
3. Use `https://matrix.org` as `MATRIX_HOMESERVER`

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| Bot doesn't respond in room | Check `MATRIX_REQUIRE_MENTION=true` — send `@richard-bot your message` |
| Bot doesn't respond to anyone | Check `MATRIX_ALLOWED_USERS` includes your full Matrix ID |
| E2EE messages not decrypting | Ensure `MATRIX_DEVICE_ID` is stable across restarts; verify recovery key |
| "Forbidden" when joining rooms | Bot account must be invited first: `/invite @bot:server` |
| Gateway crashes on start | Verify `MATRIX_HOMESERVER` URL is reachable from the container |

## Production

No open ports or public URL needed — Hermes uses the Matrix client-server API over outbound HTTPS. Works behind NAT and firewalls.

```bash
./scripts/deploy.sh --production --pull
docker compose exec hermes hermes -p <name> gateway restart
```
