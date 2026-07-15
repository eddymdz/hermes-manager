#!/usr/bin/env bash
# Deploy or update the Hermes agent stack on a VPS/VM.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

PRODUCTION=0
PULL=0
SYNC_ONLY=0
SKIP_REGISTER=0

usage() {
  cat <<'EOF'
Usage: ./scripts/deploy.sh [options]

Options:
  --production      Use deploy/docker-compose.prod.yml overlay (localhost bind + Caddy)
  --pull            Pull latest Hermes image before starting
  --sync-only       Sync configs without restarting containers
  --skip-register   Skip Hermes profile registration step
  -h, --help        Show this help

Environment:
  HERMES_UID / HERMES_GID   Host user owning ./data (default: current user)
  COMPOSE_FILES             Extra compose files (auto-set with --production)

Examples:
  ./scripts/deploy.sh --production --pull
  ./scripts/deploy.sh --sync-only
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --production) PRODUCTION=1 ;;
    --pull) PULL=1 ;;
    --sync-only) SYNC_ONLY=1 ;;
    --skip-register) SKIP_REGISTER=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage; exit 1 ;;
  esac
  shift
done

if ! command -v docker >/dev/null 2>&1; then
  echo "docker is required. Run scripts/bootstrap-server.sh on a fresh VPS first." >&2
  exit 1
fi

export HERMES_UID="${HERMES_UID:-$(id -u)}"
export HERMES_GID="${HERMES_GID:-$(id -g)}"

COMPOSE=(docker compose -f docker-compose.yml)
if [[ "$PRODUCTION" -eq 1 ]]; then
  COMPOSE+=(-f deploy/docker-compose.prod.yml)
fi

if [[ ! -f .env ]]; then
  if [[ -f deploy/.env.production.example ]]; then
    cp deploy/.env.production.example .env
    echo "Created .env from deploy/.env.production.example — edit secrets before relying on this deploy."
  else
    cp .env.example .env
    echo "Created .env from .env.example — edit secrets before relying on this deploy."
  fi
fi

# shellcheck disable=SC1091
set -a
source .env
set +a

mkdir -p data workspace backups

echo "==> validating repo"
./scripts/validate.sh

echo "==> syncing agent profiles"
./scripts/sync-profiles.sh

if [[ "$SYNC_ONLY" -eq 1 ]]; then
  echo "sync complete (--sync-only)"
  exit 0
fi

if [[ "$PULL" -eq 1 ]]; then
  echo "==> pulling images"
  "${COMPOSE[@]}" pull
fi

if [[ -d data ]] && [[ "$(ls -A data 2>/dev/null)" ]]; then
  backup="backups/data-$(date -u +%Y%m%dT%H%M%SZ).tar.gz"
  echo "==> backing up data to $backup"
  tar -czf "$backup" data
fi

echo "==> starting stack"
HERMES_UID="$HERMES_UID" HERMES_GID="$HERMES_GID" "${COMPOSE[@]}" up -d

if [[ "$SKIP_REGISTER" -eq 0 ]]; then
  echo "==> registering profiles"
  COMPOSE_ARGS="${COMPOSE[*]}" ./scripts/register-profiles.sh
fi

echo "==> container status"
"${COMPOSE[@]}" ps

if [[ "$PRODUCTION" -eq 1 && -n "${DOMAIN:-}" ]]; then
  echo
  echo "Production URLs (after DNS + TLS propagate):"
  echo "  https://orchestrator.${DOMAIN}"
  echo "  https://developer.${DOMAIN}"
  echo "  https://analyst.${DOMAIN}"
  [[ -n "${ENABLE_DASHBOARD:-}" ]] && echo "  https://dashboard.${DOMAIN}"
else
  echo
  echo "Local/API URLs on this host:"
  echo "  http://127.0.0.1:8642  orchestrator"
  echo "  http://127.0.0.1:8643  developer"
  echo "  http://127.0.0.1:8644  analyst"
fi

echo
echo "deploy complete"
