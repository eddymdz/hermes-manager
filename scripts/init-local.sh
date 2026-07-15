#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if ! command -v docker >/dev/null 2>&1; then
  echo "docker is required but not installed" >&2
  exit 1
fi

mkdir -p data workspace

export HERMES_UID="$(id -u)"
export HERMES_GID="$(id -g)"

if [[ ! -f .env ]]; then
  cp .env.example .env
  echo "Created .env from .env.example — add your API keys before chatting."
fi

./scripts/sync-profiles.sh

echo
echo "Starting Hermes container..."
HERMES_UID="$HERMES_UID" HERMES_GID="$HERMES_GID" docker compose up -d

echo
echo "Registering profiles inside the container (safe to re-run)..."
COMPOSE_ARGS="docker compose -f docker-compose.yml" ./scripts/register-profiles.sh

echo
echo "Local stack is up."
echo "  Agent APIs are available on the ports defined in registry.yaml."
echo
echo "Validate:  ./scripts/validate.sh"
echo "Resync:    ./scripts/sync-profiles.sh && docker compose restart hermes"
