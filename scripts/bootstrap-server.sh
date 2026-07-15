#!/usr/bin/env bash
# First-time VPS/VM bootstrap for Docker-based Hermes deployment.
# Tested on Debian 12+ and Ubuntu 22.04+.
set -euo pipefail

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
  echo "Run as root: sudo ./scripts/bootstrap-server.sh" >&2
  exit 1
fi

DEPLOY_USER="${DEPLOY_USER:-hermes}"
DEPLOY_PATH="${DEPLOY_PATH:-/opt/hermes-agents}"
INSTALL_DOCKER="${INSTALL_DOCKER:-1}"
CONFIGURE_UFW="${CONFIGURE_UFW:-1}"

echo "==> creating deploy user: $DEPLOY_USER"
if ! id "$DEPLOY_USER" &>/dev/null; then
  useradd --create-home --shell /bin/bash "$DEPLOY_USER"
fi
usermod -aG docker "$DEPLOY_USER" 2>/dev/null || true

if [[ "$INSTALL_DOCKER" == "1" ]]; then
  if ! command -v docker >/dev/null 2>&1; then
    echo "==> installing Docker"
    apt-get update
    apt-get install -y ca-certificates curl gnupg
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/$(. /etc/os-release && echo "$ID")/gpg \
      | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    chmod a+r /etc/apt/keyrings/docker.gpg
    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/$(. /etc/os-release && echo "$ID") \
      $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
      > /etc/apt/sources.list.d/docker.list
    apt-get update
    apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin git
  else
    echo "==> docker already installed"
  fi
fi

if [[ "$CONFIGURE_UFW" == "1" ]] && command -v ufw >/dev/null 2>&1; then
  echo "==> configuring UFW (SSH + HTTP/S only)"
  ufw allow OpenSSH
  ufw allow 80/tcp
  ufw allow 443/tcp
  ufw --force enable
fi

mkdir -p "$DEPLOY_PATH"
chown -R "$DEPLOY_USER:$DEPLOY_USER" "$DEPLOY_PATH"

cat <<EOF

Bootstrap complete.

Next steps (as $DEPLOY_USER):
  1. Clone or rsync this repo to $DEPLOY_PATH
  2. cd $DEPLOY_PATH
  3. cp deploy/.env.production.example .env && edit secrets + DOMAIN
  4. Point DNS A records to this server:
       orchestrator.\$DOMAIN  developer.\$DOMAIN  analyst.\$DOMAIN
  5. ./scripts/deploy.sh --production --pull

Optional systemd auto-start:
  sudo cp deploy/systemd/hermes-agents.service /etc/systemd/system/
  sudo systemctl daemon-reload
  sudo systemctl enable --now hermes-agents

EOF
