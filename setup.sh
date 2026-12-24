#!/usr/bin/env bash
# Sets up the package check service on a clean Ubuntu server.
# Run:  sudo bash setup.sh      (safe to run again)
set -euo pipefail

APP_USER="pkgcheck"
APP_DIR="/opt/pkgcheck"
CONFIG_DIR="/etc/pkgcheck"
LOG_DIR="/var/log/pkgcheck"
ENV_FILE="$CONFIG_DIR/app.env"
LOG_FILE="$LOG_DIR/app.log"
SOURCE_DIR="$(cd "$(dirname "$0")" && pwd)"

log() {
  echo "$(date '+%F %T') $1"
}

# ---------- 0. Checks before changing anything ----------
if [ "$(id -u)" -ne 0 ]; then
  echo "Please run as root: sudo bash setup.sh"
  exit 1
fi

for tool in python3 curl pgrep; do
  if ! command -v "$tool" > /dev/null; then
    log "Installing missing tools"
    apt-get update -qq
    apt-get install -y -qq python3 curl procps ca-certificates > /dev/null
    break
  fi
done

# ---------- 1. Service user ----------
if id "$APP_USER" > /dev/null 2>&1; then
  log "1. User $APP_USER already exists"
else
  useradd --system --user-group --no-create-home --shell /usr/sbin/nologin "$APP_USER"
  log "1. Created service user $APP_USER"
fi

# ---------- 2. Folders, app file and permissions ----------
mkdir -p "$APP_DIR" "$CONFIG_DIR" "$LOG_DIR"
cp "$SOURCE_DIR/app/app.py" "$SOURCE_DIR/health_check.sh" "$APP_DIR/"
touch "$LOG_FILE"

chown -R "root:$APP_USER" "$APP_DIR" "$CONFIG_DIR"   # the app can read, not change
chown -R "$APP_USER:$APP_USER" "$LOG_DIR"            # the app can write logs
chmod 750 "$APP_DIR" "$CONFIG_DIR" "$LOG_DIR"
chmod 640 "$APP_DIR/app.py" "$APP_DIR/health_check.sh" "$LOG_FILE"
log "2. Folders and permissions are set"

# ---------- 3. Environment variables ----------
if [ -f "$ENV_FILE" ]; then
  log "3. Keeping the settings already in $ENV_FILE"
else
  umask 077   # the new file is private from its first moment
  cat > "$ENV_FILE" <<EOF
APP_ENV=production
APP_PORT=8000
API_TOKEN=$(python3 -c 'import secrets; print(secrets.token_hex(16))')
EOF
  umask 022
  log "3. Created $ENV_FILE with a new random token"
fi
chown "root:$APP_USER" "$ENV_FILE"
chmod 640 "$ENV_FILE"

# ---------- 4. Start the service ----------
if [ -d /run/systemd/system ]; then
  # A normal server: systemd starts the app at boot and after a crash,
  # and a timer runs the health check every 5 minutes.
  cp "$SOURCE_DIR"/systemd/pkgcheck* /etc/systemd/system/
  systemctl daemon-reload
  systemctl enable --quiet pkgcheck.service pkgcheck-health.timer
  systemctl restart pkgcheck.service pkgcheck-health.timer
  log "4. Started with systemd"
else
  # Google Colab and containers have no systemd: start it in the background.
  pkill -u "$APP_USER" -f "$APP_DIR/app.py" || true
  sleep 1
  set -a
  # shellcheck source=/dev/null
  source "$ENV_FILE"
  set +a
  nohup runuser -u "$APP_USER" -- python3 "$APP_DIR/app.py" >> "$LOG_FILE" 2>&1 < /dev/null &
  log "4. Started in the background (no systemd here)"
fi

# ---------- 5. Health check ----------
log "5. Running the health check"
bash "$SOURCE_DIR/health_check.sh"
