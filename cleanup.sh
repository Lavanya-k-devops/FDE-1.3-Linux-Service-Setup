#!/usr/bin/env bash
# Removes everything setup.sh created, so the demo can start clean again.
# Run:  sudo bash cleanup.sh
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Please run as root: sudo bash cleanup.sh"
  exit 1
fi

if [ -f /etc/systemd/system/pkgcheck.service ]; then
  systemctl disable --now --quiet pkgcheck.service pkgcheck-health.timer
  rm /etc/systemd/system/pkgcheck.service /etc/systemd/system/pkgcheck-health.*
  systemctl daemon-reload
fi

if id pkgcheck > /dev/null 2>&1; then
  pkill -u pkgcheck || true
  sleep 1
  userdel pkgcheck
fi

rm -rf /opt/pkgcheck /etc/pkgcheck /var/log/pkgcheck
echo "Removed the service, its user and its files."
