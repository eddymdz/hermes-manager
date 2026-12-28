#!/usr/bin/env bash
# Register enabled Hermes profiles inside the running container.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
read -ra COMPOSE <<< "${COMPOSE_ARGS:-docker compose -f docker-compose.yml}"

enabled_agents() {
  awk '
    /^agents:/ { in_agents=1; next }
    in_agents && /^[^[:space:]]/ { exit }
    in_agents && /^  [a-zA-Z0-9_-]+:/ {
      if (current != "" && enabled) print current
      current=$1
      sub(/:/, "", current)
      enabled=1
      next
    }
    in_agents && current != "" && /^    enabled: false/ { enabled=0 }
    END { if (current != "" && enabled) print current }
  ' "$ROOT/registry.yaml"
}

cd "$ROOT"

while IFS= read -r profile; do
  [[ -n "$profile" ]] || continue
  echo "registering profile: $profile"
  "${COMPOSE[@]}" exec -T hermes hermes profile create "$profile" 2>/dev/null || true
done < <(enabled_agents)

# One host gateway serves every profile, so restart it once to load the synced files.
echo "restarting gateway"
"${COMPOSE[@]}" exec -T hermes hermes gateway restart

echo "profiles registered"
