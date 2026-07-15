#!/usr/bin/env bash
# Deploy git-managed agent definitions into the Hermes data volume (no extra deps).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DATA_DIR="${HERMES_DATA_DIR:-$ROOT/data}"
WORKSPACE_ROOT="${WORKSPACE_ROOT:-$ROOT/workspace}"
# AGENTS_DIR can point to any directory — local or a separately-versioned repo.
AGENTS_DIR="${AGENTS_DIR:-$ROOT/agents}"

read_env_file() {
  local file="$1"
  [[ -f "$file" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="${line// /}"
    [[ -n "$line" && "$line" == *=* ]] || continue
    printf '%s\n' "$line"
  done < "$file"
}

merge_env() {
  local dest="$1"
  shift
  local tmp
  tmp="$(mktemp)"
  declare -A values=()

  for file in "$@"; do
    while IFS= read -r pair; do
      local key="${pair%%=*}"
      local value="${pair#*=}"
      values["$key"]="$value"
    done < <(read_env_file "$file")
  done

  for key in "${!values[@]}"; do
    printf '%s=%s\n' "$key" "${values[$key]}"
  done | sort > "$tmp"

  mv "$tmp" "$dest"
}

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

api_port_for() {
  local agent_id="$1"
  awk -v id="$agent_id" '
    $0 ~ "^  " id ":$" { found=1; next }
    found && /^  [a-zA-Z0-9_-]+:/ { exit }
    found && /^    api_port:/ { print $2; exit }
  ' "$ROOT/registry.yaml"
}

mkdir -p "$DATA_DIR/profiles" "$WORKSPACE_ROOT"

if [[ -f "$ROOT/shared/hermes-root-config.yaml" ]]; then
  if [[ ! -f "$DATA_DIR/config.yaml" || "${FORCE_ROOT_CONFIG:-0}" == "1" ]]; then
    cp "$ROOT/shared/hermes-root-config.yaml" "$DATA_DIR/config.yaml"
  fi
fi

while IFS= read -r agent_id; do
  [[ -n "$agent_id" ]] || continue
  src="$AGENTS_DIR/$agent_id"
  dest="$DATA_DIR/profiles/$agent_id"

  for required in SOUL.md config.yaml .env.example; do
    if [[ ! -f "$src/$required" ]]; then
      echo "missing $src/$required" >&2
      exit 1
    fi
  done

  mkdir -p "$dest/memories" "$dest/skills" "$dest/sessions" "$dest/home" "$dest/logs"
  cp "$src/SOUL.md" "$dest/SOUL.md"
  cp "$src/config.yaml" "$dest/config.yaml"

  port="$(api_port_for "$agent_id")"
  env_scratch="$(mktemp)"
  {
    read_env_file "$ROOT/.env"
    read_env_file "$src/.env.example"
    [[ -f "$src/.env" ]] && read_env_file "$src/.env"
    if [[ -n "$port" ]]; then
      echo "API_SERVER_ENABLED=true"
      echo "API_SERVER_PORT=$port"
    fi
  } > "$env_scratch"
  merge_env "$dest/.env" "$env_scratch"
  rm -f "$env_scratch"

  echo "synced profile '$agent_id' -> $dest"
done < <(enabled_agents)

echo "done: synced into $DATA_DIR"
