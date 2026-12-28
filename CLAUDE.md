# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Deployment and configuration tooling for running several [Hermes Agent](https://hermes-agent.nousresearch.com/) profiles in one Docker container. There is no application code: only Bash, YAML, Markdown, Compose and Caddy config. Hermes itself is the upstream `nousresearch/hermes-agent` image, pinned to a release tag in `docker-compose.yml` (keep `defaults.image` in `registry.yaml` in step).

## Commands

```bash
make validate   # check registry entries and agent files; the only automated check (no tests, linter or build)
make sync       # registry.yaml + agents/ + .env -> data/profiles/
make up         # sync, then docker compose up -d
make restart    # sync, then restart the hermes container
make init       # first run: create .env, sync, up, register profiles
make logs       # also: make shell, make down

docker compose exec hermes hermes gateway restart             # reload all agents (there is one shared gateway)
docker compose exec hermes hermes -p <name> gateway status
docker compose exec -it hermes hermes -p <name> chat

./scripts/deploy.sh --production --pull   # on the server: validate, sync, back up data/, up, register
./scripts/deploy.sh --sync-only
```

## Architecture

**Source to runtime.** `scripts/sync-profiles.sh` turns each enabled agent into `data/profiles/<id>/`, which the container sees as `/opt/data/profiles/<id>/`:

- `SOUL.md` and `config.yaml` are copied verbatim, overwriting the runtime copies. Edit the sources, not `data/`.
- `.env` is regenerated from root `.env`, then `agents/<id>/.env.example`, then `agents/<id>/.env`, with later files winning, plus `API_SERVER_ENABLED` and `API_SERVER_PORT` from the registry. An empty `KEY=` in `.env.example` therefore blanks the root value.
- The env parser removes **all spaces** and everything after `#`, including inside values.
- `shared/hermes-root-config.yaml` is copied to `data/config.yaml` only if that file is missing (`FORCE_ROOT_CONFIG=1` overwrites).

`scripts/register-profiles.sh` then runs `hermes profile create` (errors ignored: sync has usually created the profile already) and restarts the gateway once.

**One gateway for all profiles.** Since Hermes v1.1, a single multiplexed gateway serves every agent's API at `:8642/p/<id>/v1`; per-profile `API_SERVER_PORT` values get no listener of their own. It listens on loopback inside the container unless configured otherwise, so published ports and Caddy do not reach it. The per-port setup described below and in the docs predates this.

**Agent repo split.** `agents/*` is gitignored except `agents/example/`; real agents are versioned separately. Each needs `SOUL.md`, `config.yaml` and `.env.example`.

**`registry.yaml`** is parsed with `awk`, not a YAML library, and the parser is duplicated in `sync-profiles.sh`, `register-profiles.sh` and `validate.sh`. Keep agent ids at 2-space and their keys at 4-space indentation, without trailing comments on id lines. An agent is enabled unless it says `enabled: false`. `validate.sh` checks disabled agents too.

**Adding an agent or changing a port** touches several hardcoded places: `registry.yaml`, the ports in `docker-compose.yml`, the `!override` port list in `deploy/docker-compose.prod.yml`, `deploy/Caddyfile` (one subdomain per port) and the URL summary at the end of `deploy.sh`.

## Where the docs and code disagree

Trust the scripts, and check these before relying on the README:

- `shared/defaults.yaml` is **not** merged into agent configs. `validate.sh` only checks that it exists, and the `sync-profiles.py` named in its header does not exist. Each agent's `config.yaml` must be complete.
- `shared/mcp/*.yaml` are copy-paste snippets. Nothing substitutes `${WORKSPACE_ROOT}` in them; use `/workspace`.
- `AGENTS_DIR` set in `.env` is read by Docker Compose and `deploy.sh`, but not by `validate.sh`, `sync-profiles.sh` or `init-local.sh`. For those, export it in the shell.
- `level`, `role`, `model`, and the registry's `defaults` block do not configure the runtime. The model comes from the agent's `config.yaml`.
- The `orchestrator` / `developer` / `analyst` names in `deploy/`, `deploy.sh` and `docs/` are examples, not necessarily registered agents.

## Deployment

`deploy/docker-compose.prod.yml` binds ports to localhost and adds Caddy for TLS. `.github/workflows/deploy-vps.yml` deploys over SSH on pushes to `main`, running `deploy.sh` on the server. Because agent directories are gitignored, enabled agents must already exist on the server (or in its `AGENTS_DIR`), or validation fails.

Messaging setup per platform is in `docs/`. Use a separate app and token per agent, kept in the per-agent `.env`, never the root `.env`.
