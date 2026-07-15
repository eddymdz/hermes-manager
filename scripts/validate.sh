#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
# AGENTS_DIR can point to any directory — local or a separately-versioned repo.
AGENTS_DIR="${AGENTS_DIR:-$ROOT/agents}"

errors=0

check_file() {
  local path="$1"
  if [[ ! -f "$path" ]]; then
    echo "missing file: $path" >&2
    errors=$((errors + 1))
  fi
}

while IFS= read -r agent_id; do
  [[ -n "$agent_id" ]] || continue
  agent_dir="$AGENTS_DIR/$agent_id"
  if [[ ! -d "$agent_dir" ]]; then
    echo "missing agent directory: $agent_dir" >&2
    errors=$((errors + 1))
    continue
  fi
  for name in SOUL.md config.yaml .env.example; do
    check_file "$agent_dir/$name"
  done
  if ! awk -v id="$agent_id" '
    $0 ~ "^  " id ":$" { found=1; next }
    found && /^  [a-zA-Z0-9_-]+:/ { exit }
    found && /^    level:/ { has_level=1 }
    found && /^    role:/ { has_role=1 }
    END { exit !(found && has_level && has_role) }
  ' registry.yaml; then
    echo "registry entry '$agent_id' must define level and role" >&2
    errors=$((errors + 1))
  fi
done < <(awk '
  /^agents:/ { in_agents=1; next }
  in_agents && /^[^[:space:]]/ { exit }
  in_agents && /^  [a-zA-Z0-9_-]+:/ { gsub(/:/, "", $1); print $1 }
' registry.yaml)

check_file "shared/defaults.yaml"
check_file "docker-compose.yml"

if [[ $errors -gt 0 ]]; then
  echo "validation failed with $errors error(s)" >&2
  exit 1
fi

echo "validation passed"
