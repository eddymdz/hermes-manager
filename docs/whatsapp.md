# WhatsApp integration

There are two ways to connect Hermes agents to WhatsApp:

| Approach | Best for |
|----------|---------|
| **A — Native Hermes WhatsApp** (built-in) | Single agent, quick setup, QR pairing |
| **B — Evolution API bridge** | Existing Evolution API deployment, multi-agent routing, shared WhatsApp number |

---

## Approach A — Native Hermes WhatsApp (built-in)

### How it works

Hermes ships a built-in Node.js bridge (`bridge.js`) that connects to WhatsApp using [Baileys](https://github.com/WhiskeySockets/Baileys) — a JavaScript implementation of the **WhatsApp Web multi-device protocol** (the same protocol used by WA Web in your browser). Hermes's own dashboard links to [whatsmeow](https://github.com/tulir/whatsmeow) as the protocol reference; whatsmeow is the Go implementation of the same protocol by the same author as mautrix.

```text
Hermes Python gateway
    │  spawns
    ▼
Node.js bridge (bridge.js + @whiskeysockets/baileys)
    │  WhatsApp Web multi-device protocol (WebSocket)
    ▼
WhatsApp servers
    │
    ▼
Your WhatsApp account
```

Session credentials are stored in `data/profiles/<name>/whatsapp/session/` and persist across restarts.

**Requirements:** Node.js must be available inside the container (Hermes bundles it, so no extra steps are needed).

### 0. Install the bridge dependencies (optional)

Pairing installs them on first use. To do it ahead of time, without enabling WhatsApp:

```bash
./scripts/install-whatsapp.sh <name>   # omit <name> for the default profile
```

Keep the `WHATSAPP_*` settings in `agents/<name>/.env`: the next sync overwrites anything the pairing wizard writes to the profile's `.env`.

### 1. Configure the agent env

Edit `agents/<name>/.env`:

```bash
WHATSAPP_ENABLED=true
WHATSAPP_MODE=bot             # 'bot' = act as a bot, reply to incoming messages
                              # 'self-chat' = use your Saved Messages as the chat UI (default)
WHATSAPP_ALLOWED_USERS=1234567890,0987654321   # international numbers, no +
                                               # leave blank to use pairing flow
```

Resync:

```bash
./scripts/sync-profiles.sh
```

### 2. Pair via QR code

```bash
docker compose exec -it hermes hermes -p <name> whatsapp
```

A QR code appears in the terminal. Scan it with WhatsApp on your phone:
**WhatsApp → Settings → Linked Devices → Link a Device**

Once paired, `creds.json` is written to `data/profiles/<name>/whatsapp/session/`.

### 3. Start the gateway

```bash
docker compose exec hermes hermes gateway restart
docker compose exec hermes hermes -p <name> gateway status
```

### Complete env var reference

| Variable | Default | Purpose |
|----------|---------|---------|
| `WHATSAPP_ENABLED` | `false` | Enable the WhatsApp platform |
| `WHATSAPP_MODE` | `self-chat` | `bot` (reply to others) or `self-chat` (Saved Messages as UI) |
| `WHATSAPP_ALLOWED_USERS` | — | Comma-separated phone numbers allowed to chat (no `+`) |
| `WHATSAPP_ALLOW_ALL_USERS` | `false` | `true` to skip the allowlist entirely |
| `WHATSAPP_DM_POLICY` | `pairing` | `open`, `allowlist`, `pairing`, or `disabled` |
| `WHATSAPP_GROUP_POLICY` | `pairing` | `open`, `allowlist`, `pairing`, or `disabled` |
| `WHATSAPP_HOME_CHANNEL` | — | Chat JID for proactive/cron message delivery |
| `WHATSAPP_REQUIRE_MENTION` | `false` | Only respond in groups when @mentioned |
| `WHATSAPP_REPLY_PREFIX` | built-in | Prefix prepended to every reply (`""` to disable) |
| `WHATSAPP_FORWARD_OWNER_MESSAGES` | `false` | Forward messages typed by the account owner to the agent |
| `WHATSAPP_NPM_INSTALL_TIMEOUT` | `300` | Seconds to wait for `npm install` on first run |
| `WHATSAPP_DEBUG` | `false` | Enable verbose Baileys bridge logging |

### Optional config in `config.yaml`

```yaml
whatsapp:
  dm_policy: allowlist          # override WHATSAPP_DM_POLICY
  group_policy: pairing
  require_mention: true
  free_response_chats:          # chat JIDs where bot replies freely (no allowlist)
    - "1234567890@s.whatsapp.net"
  reply_prefix: "🤖 *MyBot*\n──────\n"   # set "" to disable the header
```

### Session management

| Task | Command |
|------|---------|
| Re-pair (QR scan) | `docker compose exec -it hermes hermes -p <name> whatsapp` |
| Check session status | `docker compose exec hermes hermes -p <name> gateway status` |
| Wipe session and re-pair | Delete `data/profiles/<name>/whatsapp/session/creds.json`, then re-pair |

### Troubleshooting

| Symptom | Fix |
|---------|-----|
| "WhatsApp is enabled but not paired" | Run the QR pairing step |
| QR code expired | Run `hermes -p <name> whatsapp` again — QR codes expire after ~60 seconds |
| Bridge crashes on startup | Ensure Node.js is available: `docker compose exec hermes node --version` |
| Bot doesn't reply | Check `WHATSAPP_ALLOWED_USERS` includes the sender's number; check `WHATSAPP_MODE=bot` |
| Two accounts on the same container | Each profile must use its own WhatsApp account — one number per profile |

---

## Approach B — Evolution API bridge

[Evolution API](https://github.com/EvolutionAPI/evolution-api) is a self-hosted REST server that also uses the Baileys protocol. Use this when:

- You already run Evolution API
- You want one WhatsApp number routing to multiple Hermes agents based on content
- You need advanced group management, media handling, or multi-number management

### Architecture

```text
WhatsApp ──► Evolution API ──► webhook ──► bridge script ──► Hermes /v1/chat
                                                                    │
WhatsApp ◄── Evolution API ◄── POST /sendText ◄──────── response ◄─┘
```

### 1. Start Evolution API

```bash
docker run -d \
  --name evolution-api \
  -p 8080:8080 \
  -e AUTHENTICATION_API_KEY=your-api-key \
  -e WEBHOOK_GLOBAL_ENABLED=true \
  atendai/evolution-api:latest
```

Full setup: [Evolution API docs](https://doc.evolution-api.com)

### 2. Create a WhatsApp instance and pair

```bash
# Create instance
curl -X POST http://localhost:8080/instance/create \
  -H "apikey: your-api-key" \
  -H "Content-Type: application/json" \
  -d '{"instanceName": "richard", "token": "richard-token", "qrcode": true}'

# Confirm connection
curl http://localhost:8080/instance/connectionState/richard \
  -H "apikey: your-api-key"
```

### 3. Create the bridge script

Save as `workspace/evolution-bridge.py`:

```python
#!/usr/bin/env python3
"""Evolution API → Hermes bridge."""
import os
import httpx
from fastapi import FastAPI, Request

EVOLUTION_API_URL  = os.getenv("EVOLUTION_API_URL", "http://localhost:8080")
EVOLUTION_API_KEY  = os.getenv("EVOLUTION_API_KEY", "your-api-key")
EVOLUTION_INSTANCE = os.getenv("EVOLUTION_INSTANCE", "richard")
HERMES_URL         = os.getenv("HERMES_URL", "http://localhost:8642")
ALLOWED_NUMBERS    = set(filter(None, os.getenv("WHATSAPP_ALLOWED_NUMBERS", "").split(",")))

sessions: dict[str, str] = {}   # jid → hermes session_id

app = FastAPI()

@app.post("/webhook")
async def webhook(request: Request):
    payload = await request.json()
    if payload.get("event") != "messages.upsert":
        return {"ok": True}

    data = payload.get("data", {})
    key  = data.get("key", {})
    if key.get("fromMe"):
        return {"ok": True}

    remote_jid    = key.get("remoteJid", "")
    sender_number = remote_jid.split("@")[0]
    message = (
        data.get("message", {}).get("conversation")
        or data.get("message", {}).get("extendedTextMessage", {}).get("text")
        or ""
    ).strip()

    if not message:
        return {"ok": True}
    if ALLOWED_NUMBERS and sender_number not in ALLOWED_NUMBERS:
        return {"ok": True}

    body: dict = {"message": message}
    if remote_jid in sessions:
        body["session_id"] = sessions[remote_jid]

    async with httpx.AsyncClient(timeout=120) as client:
        r = await client.post(f"{HERMES_URL}/v1/chat", json=body)
        r.raise_for_status()
        result = r.json()

    if sid := result.get("session_id"):
        sessions[remote_jid] = sid

    reply = result.get("response", "")
    if not reply:
        return {"ok": True}

    async with httpx.AsyncClient(timeout=30) as client:
        await client.post(
            f"{EVOLUTION_API_URL}/message/sendText/{EVOLUTION_INSTANCE}",
            headers={"apikey": EVOLUTION_API_KEY},
            json={
                "number": remote_jid,
                "options": {"delay": 500, "presence": "composing"},
                "textMessage": {"text": reply},
            },
        )
    return {"ok": True}

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=9000)
```

### 4. Run as a Docker sidecar

Add to `docker-compose.yml`:

```yaml
  evolution-bridge:
    image: python:3.12-slim
    restart: unless-stopped
    working_dir: /app
    volumes:
      - ./workspace/evolution-bridge.py:/app/bridge.py:ro
    environment:
      EVOLUTION_API_URL: http://evolution-api:8080
      EVOLUTION_API_KEY: ${EVOLUTION_API_KEY}
      EVOLUTION_INSTANCE: richard
      HERMES_URL: http://hermes:8642
      WHATSAPP_ALLOWED_NUMBERS: ${WHATSAPP_ALLOWED_NUMBERS}
    command: >
      sh -c "pip install fastapi uvicorn httpx --quiet && uvicorn bridge:app --host 0.0.0.0 --port 9000"
    ports:
      - "9000:9000"
    depends_on:
      - hermes
```

Add to `.env`:

```bash
EVOLUTION_API_KEY=your-api-key
WHATSAPP_ALLOWED_NUMBERS=5521999999999,5511888888888
```

### 5. Register the webhook

```bash
curl -X POST http://localhost:8080/webhook/set/richard \
  -H "apikey: your-api-key" \
  -H "Content-Type: application/json" \
  -d '{
    "webhook": {
      "enabled": true,
      "url": "http://your-server:9000/webhook",
      "events": ["MESSAGES_UPSERT"]
    }
  }'
```

### Route to multiple agents

Run one bridge per agent, each pointing to a different Hermes port:

```yaml
  bridge-richard:
    environment:
      EVOLUTION_INSTANCE: richard
      HERMES_URL: http://hermes:8642
    ports: ["9001:9000"]

  bridge-analyst:
    environment:
      EVOLUTION_INSTANCE: analyst
      HERMES_URL: http://hermes:8643
    ports: ["9002:9000"]
```
