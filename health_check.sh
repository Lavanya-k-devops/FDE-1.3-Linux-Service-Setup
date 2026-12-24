#!/usr/bin/env bash
# Checks that the package check service is running, answering and secure.
# Run:  sudo bash health_check.sh
# Exit code: 0 = healthy, 1 = at least one check failed.
set -uo pipefail   # no -e here: one failed check must not stop the others

APP_USER="pkgcheck"
APP_DIR="/opt/pkgcheck"
ENV_FILE="/etc/pkgcheck/app.env"
DISK_LIMIT=90
failed=0

if [ "$(id -u)" -ne 0 ]; then
  echo "Please run as root: sudo bash health_check.sh"
  exit 1
fi

# check "name" command...   runs the command and prints PASS or FAIL
check() {
  local name="$1"
  shift
  if "$@" > /dev/null 2>&1; then
    echo "PASS  $name"
  else
    echo "FAIL  $name"
    failed=$((failed + 1))
  fi
}

process_running() { pgrep -u "$APP_USER" -f "$APP_DIR/app.py"; }

has_permission() { [ "$(stat -c '%a %U:%G' "$1")" = "$2" ]; }

others_cannot_read() { [ -f "$1" ] && ! runuser -u nobody -- cat "$1"; }

# The app may need a moment to start, so try for up to 10 seconds.
answers_200() {
  curl --silent --fail --max-time 5 --retry 10 --retry-delay 1 \
    --retry-max-time 10 --retry-connrefused "http://127.0.0.1:$APP_PORT/health"
}

token_required() {
  local code
  code=$(curl --silent --max-time 5 --output /dev/null --write-out '%{http_code}' \
    "http://127.0.0.1:$APP_PORT/check?package=flask&version=2.0.1")
  [ "$code" = "401" ]
}

disk_ok() {
  local used
  used=$(df --output=pcent / | tail -n 1 | tr -dc '0-9')
  [ "$used" -lt "$DISK_LIMIT" ]
}

if [ ! -f "$ENV_FILE" ]; then
  echo "FAIL  $ENV_FILE is missing. Run setup.sh first."
  exit 1
fi
# shellcheck source=/dev/null
source "$ENV_FILE"

echo "=== HEALTH CHECK $(date '+%F %T') ==="
check "Service user $APP_USER exists"             id "$APP_USER"
check "App answers 200 on port $APP_PORT"         answers_200
check "App runs as $APP_USER, not root"           process_running
check "App folder is 750, root:$APP_USER"         has_permission "$APP_DIR" "750 root:$APP_USER"
check "Settings file is 640, root:$APP_USER"      has_permission "$ENV_FILE" "640 root:$APP_USER"
check "Other users cannot read the token"         others_cannot_read "$ENV_FILE"
check "Requests without the token are refused"    token_required
check "Disk is below ${DISK_LIMIT}% full"         disk_ok

if [ "$failed" -eq 0 ]; then
  echo "RESULT: HEALTHY"
else
  echo "RESULT: UNHEALTHY, $failed check(s) failed"
  exit 1
fi
