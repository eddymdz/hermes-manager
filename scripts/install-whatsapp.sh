#!/usr/bin/env bash
# Install the Baileys WhatsApp bridge dependencies for a profile, without enabling or pairing it.
# Usage: ./scripts/install-whatsapp.sh [profile]   (no argument = the default profile)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
read -ra COMPOSE <<< "${COMPOSE_ARGS:-docker compose -f docker-compose.yml}"

profile="${1:-}"
home="/opt/data${profile:+/profiles/$profile}"

"${COMPOSE[@]}" exec -T -u hermes hermes sh -s -- "$home" <<'REMOTE'
set -eu
home="$1"
[ -d "$home" ] || { echo "no such profile directory: $home (run sync first)" >&2; exit 1; }
# /opt/hermes is read-only, so Hermes runs the bridge from a copy under the profile home.
dir="$home/scripts/whatsapp-bridge"
mkdir -p "$dir"
cp -R /opt/hermes/scripts/whatsapp-bridge/. "$dir/"
cd "$dir"
npm ci --no-fund --no-audit --progress=false
# Same stamp Hermes checks before deciding to reinstall.
sha256sum package.json | cut -c1-16 | tr -d '\n' > node_modules/.hermes-pkg-hash
echo "WhatsApp bridge ready in $dir"
REMOTE
